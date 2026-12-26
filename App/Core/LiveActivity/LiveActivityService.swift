import Foundation
import ActivityKit
import Observation
import SwiftData
import UIKit
import WidgetKit
import OSLog

/// Pourquoi la Live Activity n'est pas affichée alors qu'une session tourne.
enum LiveActivityProblem: Equatable {
    /// iOS refuse un démarrage en arrière-plan : elle partira à la prochaine ouverture de l'app.
    case needsForeground
    case refused
    case tooMany
    case other
}

/// Service unique : relit la base, écrit l'instantané des widgets, et aligne la Live Activity dessus.
/// Jamais source de vérité : si tout échoue ici, le suivi des sessions continue pareil.
@MainActor
@Observable
final class LiveActivityService {
    typealias SessionActivity = Activity<SessionActivityAttributes>

    static let moduleID: String = "live_activity_widgets"
    private(set) static var shared: LiveActivityService?

    private(set) var problem: LiveActivityProblem?
    private(set) var hasRunningSession: Bool = false
    private(set) var isShown: Bool = false
    /// nil tant qu'aucune écriture n'a été tentée.
    private(set) var lastWriteSucceeded: Bool?

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var published: WidgetSnapshot?
    @ObservationIgnored private var stoppedByButton: UUID?
    @ObservationIgnored private let logger: Logger = Logger(subsystem: "io.github.elprofessorfridg.personallifetracker", category: "LiveActivity")
    private static let recordKey: String = "plt.live_activity_widgets.record"

    private enum Job {
        case update(SessionActivity, SessionActivityAttributes.ContentState, Date)
        case end(SessionActivity, SessionActivityAttributes.ContentState?, Date?)
        case reminder(Date?)
    }

    private init(container: ModelContainer, defaults: UserDefaults) {
        self.container = container
        self.defaults = defaults
    }

    // MARK: Branchement

    /// Appelé une fois au lancement, y compris quand iOS relance l'app en arrière-plan.
    static func start(container: ModelContainer) {
        if shared != nil { return }
        let service: LiveActivityService = LiveActivityService(container: container, defaults: UserDefaults.standard)
        shared = service
        service.observe()
        // Pas de synchro immédiate : UIApplication n'est pas prête pendant App.init.
        service.scheduleSync()
    }

    /// Appelé juste après tout changement d'une session ou d'une pause. Synchrone sur le fil principal : dans un raccourci,
    /// la demande doit partir pendant perform().
    nonisolated static func sessionDidChange() {
        if Thread.isMainThread {
            MainActor.assumeIsolated { _ = shared?.sync() }
        } else {
            Task { @MainActor in _ = shared?.sync() }
        }
    }

    private func observe() {
        // didSave couvre corrections, suppressions, annulations et planning. Il n'est pas fiable sur iOS 17 :
        // l'appel direct de SessionService et les passages au premier et à l'arrière-plan servent de filet.
        let names: [Notification.Name] = [ModelContext.didSave,
                                          UIApplication.didBecomeActiveNotification,
                                          UIApplication.didEnterBackgroundNotification]
        for name in names {
            let token: NSObjectProtocol = NotificationCenter.default.addObserver(forName: name, object: nil,
                                                                                 queue: OperationQueue.main) { [weak self] _ in
                Task { @MainActor in
                    self?.received(name)
                }
            }
            observers.append(token)
        }
    }

    private func received(_ name: Notification.Name) {
        if name == ModelContext.didSave {
            scheduleSync()
        } else {
            sync()
        }
    }

    /// Regroupe les sauvegardes rapprochées en une seule relecture.
    private func scheduleSync() {
        if debounce != nil { return }
        debounce = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            self?.debounce = nil
            self?.sync()
        }
    }

    // MARK: Boutons (exécutés dans l'app par LiveActivityIntent)

    static func endSession(id: String) async {
        guard let container = try? IntentStore.sharedContainer() else { return }
        let service: SessionService = SessionService(context: container.mainContext)
        let running: WorkSession? = (try? service.runningSession()) ?? nil
        if let session = running, session.uid.uuidString == id {
            let end: Date = Date()
            shared?.stoppedByButton = session.uid
            _ = try? service.stop(session, now: end)
            SessionBreaks.close(sessionUID: session.uid, at: end)
        }
        await shared?.sync()?.value
    }

    /// Bouton du Centre de contrôle : il ne connaît pas l'identifiant, il éteint ce qui tourne.
    static func endRunningSession() async {
        guard let container = try? IntentStore.sharedContainer(),
              let session = (try? SessionService(context: container.mainContext).runningSession()) ?? nil else { return }
        await endSession(id: session.uid.uuidString)
    }

    static func togglePause(id: String) async {
        guard ModuleFlag.isEnabled("breaks"), let container = try? IntentStore.sharedContainer() else { return }
        let running: WorkSession? = (try? SessionService(context: container.mainContext).runningSession()) ?? nil
        if let session = running, session.uid.uuidString == id {
            if BreakStore.shared.runningBreak(for: session.uid) == nil {
                _ = SessionBreaks.start(session, undo: nil)
            } else {
                _ = SessionBreaks.stop(session, undo: nil)
            }
        }
        await shared?.sync()?.value
    }

    static func startSession() async {
        _ = IntentActions.startWork(option: nil)
        await shared?.sync()?.value
    }

    /// Depuis l'écran du module : relance même si l'utilisateur l'avait balayée.
    func relaunch() {
        saveRecord(nil)
        sync()
    }

    // MARK: Synchronisation

    /// Idempotent. La demande de démarrage part tout de suite, mises à jour et fins sont faites dans l'ordre par la tâche renvoyée.
    @discardableResult
    func sync() -> Task<Void, Never>? {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        // Base illisible : on ne touche à rien plutôt que de fermer une Live Activity valable.
        guard let facts = readFacts(now: now, calendar: calendar) else { return tail }
        SessionBreaks.closeFinished(facts.sessions)
        SessionBreaks.syncReminder(running: facts.running)
        let moduleOn: Bool = ModuleStore.isActive(LiveActivityService.moduleID, in: defaults)
        let showPlace: Bool = LiveActivitySettings.showsPlace(defaults)
        let picks: [WidgetPickMoment] = moduleOn ? savedPicks() : []
        let jar: WidgetSnapshot.Jar? = ModuleStore.isActive("savings", in: defaults)
            ? WidgetSnapshotBuilder.jar(ArgentSavingsData.load().goals, symbol: AppSettings(defaults: defaults).currency.symbol) : nil
        let exam: WidgetSnapshot.Exam? = ModuleStore.isActive("exam_mode", in: defaults)
            ? WidgetSnapshotBuilder.exam(ExamModeStore().period(), facts: facts, school: EcoleSnapshotLoader.load(), now: now, calendar: calendar) : nil
        let bigDays: [WidgetSnapshot.BigDay]? = ModuleStore.isActive("big_day", in: defaults)
            ? WidgetSnapshotBuilder.bigDays(BigDaysData.load(), now: now, calendar: calendar) : nil
        let tasks: [WidgetSnapshot.TodoLine]? = ModuleStore.isActive(Todos.moduleID, in: defaults)
            ? WidgetSnapshotBuilder.tasks(TodosData.load(), now: now, calendar: calendar) : nil
        let payday: WidgetSnapshot.Payday? = ModuleStore.isActive(UntilPayday.moduleID, in: defaults) || ModuleStore.isActive("pay_date", in: defaults)
            ? WidgetSnapshotBuilder.payday(rule: NotedActions.paydayRule(facts: facts, now: now, calendar: calendar), plan: NotedActions.untilPayday(facts: facts, now: now, calendar: calendar), now: now, calendar: calendar) : nil
        let city: WidgetSnapshot.City? = moduleOn && ModuleStore.isActive("heatmap", in: defaults) ? WidgetSnapshotBuilder.city(facts, now: now, calendar: calendar) : nil
        let classes: [ClassSlot] = moduleOn ? EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: SmartPicksReader.active(defaults), from: now,
                                                                 days: WidgetSnapshotBuilder.planDays, calendar: calendar) : []
        publish(WidgetSnapshotBuilder.build(facts: facts, moduleEnabled: moduleOn, showPlace: showPlace, picks: picks, jar: jar, exam: exam, bigDays: bigDays,
                                            city: city, classes: classes, tasks: tasks, payday: payday, now: now, calendar: calendar))

        let wanted: Bool = moduleOn && LiveActivitySettings.isEnabled(defaults)
        let running: SessionFact? = facts.running
        hasRunningSession = running != nil
        var jobs: [Job] = []
        var current: SessionActivity? = nil
        for activity in SessionActivity.activities where activity.activityState == .active || activity.activityState == .stale {
            if wanted, current == nil, let r = running, activity.attributes.sessionID == r.id {
                current = activity
                continue
            }
            let ended: SessionFact? = facts.sessions.first(where: { $0.id == activity.attributes.sessionID && $0.end != nil })
            if wanted, let s = ended {
                let state: SessionActivityAttributes.ContentState = LiveActivityRules.state(
                    for: s, plannedEnd: nil, showPlace: showPlace, stoppedByButton: stoppedByButton == s.id)
                let stays: TimeInterval = state.phase == .toConfirm ? LiveActivityRules.toConfirmStays : LiveActivityRules.endedStays
                jobs.append(.end(activity, state, now.addingTimeInterval(stays)))
            } else {
                jobs.append(.end(activity, nil, nil))
            }
        }

        if wanted, let r = running {
            jobs += align(r, current: current, facts: facts, showPlace: showPlace, now: now)
        } else {
            problem = nil
            isShown = false
            if loadRecord() != nil {
                saveRecord(nil)
                jobs.append(.reminder(nil))
            }
        }
        return enqueue(jobs)
    }

    private func align(_ session: SessionFact, current: SessionActivity?, facts: AppFacts, showPlace: Bool, now: Date) -> [Job] {
        let planned: Date? = WidgetSnapshotBuilder.plannedEnd(for: session, shifts: facts.shifts, now: now)
        let canPause: Bool = ModuleFlag.isEnabled("breaks")
        let state: SessionActivityAttributes.ContentState = LiveActivityRules.state(
            for: session, plannedEnd: planned, showPlace: showPlace, stoppedByButton: false,
            pausedAt: canPause ? BreakStore.shared.runningBreak(for: session.id)?.start : nil, canPause: canPause)
        let changed: Bool = current.map { $0.content.state != state } ?? false
        let record: LiveActivityRecord? = loadRecord()
        let action: LiveActivityAction = LiveActivityRules.action(sessionID: session.id, isShown: current != nil, contentChanged: changed,
                                                                  record: record, now: now)
        isShown = current != nil
        let staleDate: Date = (record?.requestedAt ?? now).addingTimeInterval(LiveActivityRules.systemLimit)
        switch action {
        case .none:
            if current != nil { problem = nil }
            return []
        case .update:
            problem = nil
            guard let activity = current else { return [] }
            return [.update(activity, state, staleDate)]
        case .start, .renew:
            if request(sessionID: session.id, state: state, now: now) {
                var jobs: [Job] = [.reminder(now.addingTimeInterval(LiveActivityRules.reminderAfter))]
                if let old = current { jobs.append(.end(old, nil, nil)) }
                return jobs
            }
            // Relance refusée (arrière-plan) : l'ancienne reste, à jour.
            if let activity = current, changed { return [.update(activity, state, staleDate)] }
            return []
        }
    }

    private func request(sessionID: UUID, state: SessionActivityAttributes.ContentState, now: Date) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            problem = .refused
            return false
        }
        do {
            let content: ActivityContent<SessionActivityAttributes.ContentState> = ActivityContent(
                state: state, staleDate: now.addingTimeInterval(LiveActivityRules.systemLimit), relevanceScore: 100)
            _ = try SessionActivity.request(attributes: SessionActivityAttributes(sessionID: sessionID), content: content, pushType: nil)
            saveRecord(LiveActivityRecord(sessionID: sessionID, requestedAt: now))
            problem = nil
            isShown = true
            return true
        } catch let error as ActivityAuthorizationError {
            switch error {
            case .visibility: problem = .needsForeground
            case .denied: problem = .refused
            case .globalMaximumExceeded, .targetMaximumExceeded: problem = .tooMany
            default: problem = .other
            }
            logger.notice("Live Activity non démarrée : \(String(describing: error), privacy: .public)")
            return false
        } catch {
            problem = .other
            logger.error("Live Activity en erreur : \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: Exécution en file

    private func enqueue(_ jobs: [Job]) -> Task<Void, Never>? {
        if jobs.isEmpty { return tail }
        let previous: Task<Void, Never>? = tail
        // Laisse le temps de finir quand l'app est réveillée quelques secondes par une zone ou un bouton.
        let token: BackgroundToken = BackgroundToken()
        token.begin()
        let task: Task<Void, Never> = Task { @MainActor in
            await previous?.value
            for job in jobs { await LiveActivityService.run(job) }
            token.finish()
        }
        tail = task
        return task
    }

    private static func run(_ job: Job) async {
        switch job {
        case .update(let activity, let state, let staleDate):
            await activity.update(ActivityContent(state: state, staleDate: staleDate, relevanceScore: 100))
        case .end(let activity, let state, let until):
            var content: ActivityContent<SessionActivityAttributes.ContentState>? = nil
            if let state = state { content = ActivityContent(state: state, staleDate: nil) }
            let policy: ActivityUIDismissalPolicy = until.map { ActivityUIDismissalPolicy.after($0) } ?? ActivityUIDismissalPolicy.immediate
            await activity.end(content, dismissalPolicy: policy)
        case .reminder(let date):
            var reminders: [ModuleReminder] = []
            if let date = date {
                reminders.append(ModuleReminder(key: "relaunch", date: date, title: "Relancer l'affichage ?",
                                                body: "iOS coupe l'affichage en direct au bout de 8 h. Ouvre l'app pour le relancer, ta session continue."))
            }
            await ModuleReminderScheduler.replace(moduleID: moduleID, with: reminders)
        }
    }

    // MARK: Données

    private func readFacts(now: Date, calendar: Calendar) -> AppFacts? {
        let context: ModelContext = container.mainContext
        let from: Date = FactPeriods.week(now, calendar: calendar).start.addingTimeInterval(-2 * 86_400)
        let sessionQuery: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(
            predicate: #Predicate<WorkSession> { $0.startDate >= from || $0.endDate == nil },
            sortBy: [SortDescriptor(\WorkSession.startDate)])
        let shiftQuery: FetchDescriptor<PlannedShift> = FetchDescriptor<PlannedShift>(
            predicate: #Predicate<PlannedShift> { $0.end > from },
            sortBy: [SortDescriptor(\PlannedShift.start)])
        guard let sessions = try? context.fetch(sessionQuery), let shifts = try? context.fetch(shiftQuery) else { return nil }
        var facts: AppFacts = AppFacts()
        facts.base = AppSettings(defaults: defaults).calculationBase
        let unpaid: [UUID: [BreakInterval]] = UnpaidBreaks.bySession()
        facts.sessions = sessions.map { (s: WorkSession) -> SessionFact in
            return SessionFact(id: s.uid, activity: s.activity, start: s.startDate, end: s.endDate,
                               chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, source: s.source,
                               isConfirmed: s.isConfirmed, placeID: s.place?.uid, placeName: s.place?.name,
                               unpaid: unpaid[s.uid] ?? [])
        }
        facts.shifts = shifts.map { (s: PlannedShift) -> ShiftFact in
            return ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID, note: s.note)
        }
        let today: Date = calendar.startOfDay(for: now)
        let running: Date? = facts.running?.start
        facts.shifts = ClassDayReader.planned(facts: facts, from: min(today, running ?? today), days: 8, calendar: calendar)
        return facts
    }

    // MARK: « Pour toi » dans le widget

    private static let picksKey: String = "plt.live_activity_widgets.picks"
    private static let picksDays: Int = 3

    private func savedPicks() -> [WidgetPickMoment] {
        guard let data = defaults.data(forKey: LiveActivityService.picksKey) else { return [] }
        return (try? JSONDecoder().decode([WidgetPickMoment].self, from: data)) ?? []
    }

    /// Prépare les propositions des prochains jours quand l'app se ferme : le widget reste juste sans l'ouvrir.
    func preparePicks(base: CalculationBase) {
        guard ModuleStore.isActive(LiveActivityService.moduleID, in: defaults),
              let facts = try? FactsBuilder.load(context: container.mainContext, base: base) else { return }
        // Plus tard, la session en cours sera finie : on ne propose rien à partir d'elle.
        var later: AppFacts = facts
        later.sessions = facts.sessions.filter { !$0.isRunning }
        let calendar: Calendar = Calendar.current
        let active: Set<String> = SmartPicksReader.active(defaults)
        let now: Date = Date()
        let moments: [WidgetPickMoment] = WidgetPickMoment.moments(now: now, days: LiveActivityService.picksDays, calendar: calendar)
            .enumerated().map { (index: Int, date: Date) -> WidgetPickMoment in
                let found: [SmartPick] = SmartPicksReader.picks(spot: .home, facts: index == 0 ? facts : later, active: active,
                                                                now: max(date, now), calendar: calendar, defaults: defaults)
                return WidgetPickMoment(from: date, picks: found.prefix(WidgetSnapshotBuilder.maximumPicks).map {
                    WidgetSnapshotBuilder.pick($0, symbol: ModuleIcons.symbol(for: $0.moduleID))
                })
            }
        guard let data = try? JSONEncoder().encode(moments) else { return }
        defaults.set(data, forKey: LiveActivityService.picksKey)
        sync()
    }

    private func publish(_ snapshot: WidgetSnapshot) {
        if let old = published, old.hasSameContent(as: snapshot) { return }
        // Une écriture par lancement au moins : une nouvelle signature peut avoir changé le passage vers les widgets.
        let before: [WidgetSnapshot] = readable()
        let written: Bool = WidgetSnapshotFile.write(snapshot)
        lastWriteSucceeded = written
        if written {
            published = snapshot
            let isKnown: Bool = !before.isEmpty && before.allSatisfy { $0.hasSameContent(as: snapshot) } && readable().count == before.count
            if isKnown { return }
            WidgetCenter.shared.reloadAllTimelines()
            if #available(iOS 18.0, *) { ControlCenter.shared.reloadAllControls() }
        }
    }

    private func readable() -> [WidgetSnapshot] {
        return WidgetChannel.read(.snapshot).compactMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
    }

    private func loadRecord() -> LiveActivityRecord? {
        guard let data = defaults.data(forKey: LiveActivityService.recordKey) else { return nil }
        return try? JSONDecoder().decode(LiveActivityRecord.self, from: data)
    }

    private func saveRecord(_ record: LiveActivityRecord?) {
        if let record = record, let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: LiveActivityService.recordKey)
        } else {
            defaults.removeObject(forKey: LiveActivityService.recordKey)
        }
    }
}

/// Temps d'arrière-plan demandé à iOS, rendu une seule fois.
@MainActor
private final class BackgroundToken {
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    func begin() {
        identifier = UIApplication.shared.beginBackgroundTask(withName: "plt.liveActivity") { [weak self] in
            MainActor.assumeIsolated { self?.finish() }
        }
    }

    func finish() {
        if identifier == .invalid { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
