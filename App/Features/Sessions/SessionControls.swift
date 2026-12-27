import SwiftUI
import SwiftData

/// Démarrer, arrêter, répondre : les mêmes gestes sur l'Accueil et dans le détail d'une session.
/// Chaque action est annulable. `report` reçoit une erreur courte, ou nil quand tout va bien.
@MainActor
enum SessionControls {
    /// Au-delà, annuler un arrêt compterait le temps passé depuis : il vaut mieux corriger l'heure.
    static let resumeWindow: TimeInterval = 3600

    static func find(_ uid: UUID, in context: ModelContext) -> WorkSession? {
        let all: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == uid }))) ?? []
        return all.first
    }

    private static var gate: TapGate = TapGate()

    /// Faux si un autre bouton vient de changer sous le doigt. Le même garde partout : un double toucher sur Démarrer
    /// ne met pas en pause, un double toucher sur Pause n'arrête rien.
    static func acceptsTap() -> Bool {
        return gate.accepts(now: Date())
    }

    /// Même garde pour ouvrir une feuille : rien n'est changé, le bouton de la feuille répond donc tout de suite.
    static var isSettled: Bool {
        return gate.isOpen(now: Date())
    }

    // MARK: Démarrer, arrêter

    static func start(activity: ActivityType, place: Place?, at date: Date, context: ModelContext, undo: UndoCenter?,
                      report: @escaping (String?) -> Void) {
        do {
            let session: WorkSession = try SessionService(context: context).start(activity: activity, place: place, now: date)
            LastStartStore().remember(activity: activity, placeUID: place?.uid)
            report(nil)
            let uid: UUID = session.uid
            undo?.register(message: "\(activity.title) démarré") {
                // Une session déjà finie contient de vraies heures : elle se supprime depuis son détail.
                guard let started = find(uid, in: context), started.endDate == nil else { return }
                BreakStore.shared.deleteAll(sessionUID: uid)
                context.delete(started)
                context.saveOrReport()
                LiveActivityService.sessionDidChange()
            }
        } catch SessionServiceError.alreadyRunning {
            report("Une session tourne déjà. Arrête-la avant d'en démarrer une autre.")
        } catch {
            report("Impossible de démarrer la session. Réessaie.")
        }
    }

    /// Arrête la session, et la pause en cours avec elle. `date` : un départ oublié, déjà passé.
    static func stop(_ session: WorkSession, at date: Date? = nil, context: ModelContext, undo: UndoCenter?,
                     report: @escaping (String?) -> Void) {
        let now: Date = Date()
        let end: Date = min(date ?? now, now)
        let uid: UUID = session.uid
        // Lue avant : l'arrêt ferme la pause.
        let pause: BreakRecord? = BreakStore.shared.runningBreak(for: uid)
        do {
            try SessionService(context: context).stop(session, now: end)
        } catch {
            report("Impossible d'arrêter la session. Réessaie.")
            return
        }
        report(nil)
        SessionBreaks.close(sessionUID: uid, at: session.endDate ?? end)
        let done: String = session.activity == .shopping ? "Courses arrêtées" : "\(session.activity.title) arrêté"
        let message: String = date == nil ? done : "\(done) à \(Formatting.clock(end, calendar: session.calendar))"
        undo?.register(message: message) {
            guard let stopped = find(uid, in: context), stopped.endDate != nil else { return }
            if Date().timeIntervalSince(now) > resumeWindow {
                report("Arrêté depuis plus d'une heure. Corrige le départ dans la session.")
                return
            }
            if let before = pause { BreakStore.shared.restore(before) }
            if reopen(stopped, context: context) {
                report(nil)
            } else {
                SessionBreaks.close(sessionUID: uid, at: stopped.endDate ?? end)
                report("Une autre session tourne, celle-ci reste arrêtée.")
            }
        }
    }

    /// Reprend une session arrêtée par erreur, comme si elle ne s'était jamais arrêtée.
    static func resume(_ session: WorkSession, context: ModelContext, undo: UndoCenter?, report: @escaping (String?) -> Void) {
        guard let end = session.endDate else { return }
        let chosenEnd: Date? = session.chosenEnd
        guard reopen(session, context: context) else {
            report("Une autre session tourne, celle-ci reste arrêtée.")
            return
        }
        report(nil)
        let uid: UUID = session.uid
        undo?.register(message: "\(session.activity.title) repris") {
            guard let running = find(uid, in: context), running.endDate == nil else { return }
            SessionBreaks.close(sessionUID: uid, at: end)
            running.endDate = end
            running.chosenEnd = chosenEnd
            context.saveOrReport()
            LiveActivityService.sessionDidChange()
        }
    }

    /// L'heure de fin choisie allait avec l'ancienne fin : elle ne vaut plus rien.
    private static func reopen(_ session: WorkSession, context: ModelContext) -> Bool {
        let chosenEnd: Date? = session.chosenEnd
        session.chosenEnd = nil
        if (try? SessionService(context: context).resume(session)) == true { return true }
        session.chosenEnd = chosenEnd
        return false
    }

    // MARK: Supprimer

    /// Supprime la session et ses pauses. « Annuler » remet tout.
    static func delete(_ session: WorkSession, message: String = "Session supprimée", context: ModelContext, undo: UndoCenter?,
                       onUndo: @escaping () -> Void = { }) {
        let copy: ExportedSession = UndoSnapshots.exportedSession(session)
        let uid: UUID = session.uid
        let pauses: [BreakRecord] = BreakStore.shared.breaks(for: uid)
        // Le créneau a eu sa réponse : l'app ne remet pas ces heures toute seule.
        if session.activity == .work, let slot = session.plannedSlot(in: context) { SeenShifts.markHandled([slot.id]) }
        context.delete(session)
        context.saveOrReport()
        if !pauses.isEmpty { BreakStore.shared.deleteAll(sessionUID: uid) }
        NotificationCoordinator.sessionAnswered(uid)
        NowPostponeStore().clear(uid)
        LiveActivityService.sessionDidChange()
        undo?.register(message: message) {
            var restored: ExportedSession = copy
            // Une autre session tourne depuis : jamais deux en même temps, celle-ci s'arrête où l'autre commence.
            let running: WorkSession? = (try? SessionService(context: context).runningSession()) ?? nil
            if restored.end == nil, let other = running { restored.end = max(other.startDate, restored.start) }
            try? UndoSnapshots.restoreSession(restored, context: context)
            for pause in pauses { BreakStore.shared.restore(pause) }
            onUndo()
            LiveActivityService.sessionDidChange()
        }
    }

    /// « Juste passé » : la session s'en va, et l'app retient qu'ici un passage aussi court n'est pas du taf.
    static func passedBy(_ session: WorkSession, context: ModelContext, undo: UndoCenter?) {
        guard let end = session.endDate else { return }
        let event: DetectionEvent = DetectionEvent(kind: .passedBy, date: session.startDate, placeName: session.place?.name, placeUID: session.place?.uid,
                                                   detail: PassedByRules.detail(seconds: end.timeIntervalSince(session.startDate), sessionID: session.uid))
        let eventUID: UUID = event.uid
        context.insert(event)
        delete(session, message: "Retiré de tes heures", context: context, undo: undo) {
            let query = FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.uid == eventUID })
            for old in (try? context.fetch(query)) ?? [] { context.delete(old) }
            context.saveOrReport()
        }
    }

    // MARK: Répondre

    /// Enregistre la durée choisie et confirme la session.
    /// `isRealChoice` : faux quand une seule réponse existait, elle n'apprend alors rien pour la suite.
    static func answer(_ choice: SessionChoice, isRealChoice: Bool, for session: WorkSession, base: CalculationBase,
                       context: ModelContext, undo: UndoCenter?, report: @escaping (String?) -> Void) {
        // En base exacte rien n'est choisi : ne rien figer, pour que les heures pleines restent possibles plus tard.
        if base == .exact && !session.hasUnresolvedDoubt && !session.isConfirmed {
            confirm(session, context: context, undo: undo, report: report)
            return
        }
        if isRealChoice { SessionAnswerMemory().remember(choice.answer.kind) }
        let confirmation: SessionConfirmation = SessionConfirmation(id: session.uid, chosenStart: choice.answer.chosenStart,
                                                                    chosenEnd: choice.answer.chosenEnd, seconds: choice.countedSeconds)
        write([confirmation], to: [session], message: "C'est noté : \(choice.durationText)", context: context, undo: undo, report: report)
    }

    /// Confirme une session sans toucher à ses heures (arrivée détectée, ou heures déjà choisies).
    static func confirm(_ session: WorkSession, context: ModelContext, undo: UndoCenter?, report: @escaping (String?) -> Void) {
        let kept: SessionConfirmation = SessionConfirmation(id: session.uid, chosenStart: session.chosenStart, chosenEnd: session.chosenEnd, seconds: 0)
        let clock: String = Formatting.clock(session.startDate, calendar: session.calendar)
        write([kept], to: [session], message: session.endDate == nil ? "C'est noté : arrivée à \(clock)" : "C'est noté",
              context: context, undo: undo, report: report)
    }

    /// « Tout confirmer » : toutes les réponses en une fois, et un seul « Annuler ».
    static func confirmAll(_ batch: SessionConfirmBatch, sessions: [WorkSession], isRealChoice: Bool, context: ModelContext, undo: UndoCenter?,
                           report: @escaping (String?) -> Void) {
        if isRealChoice { SessionAnswerMemory().remember(batch.kind) }
        let count: String = DonneesText.plural(batch.confirmations.count, "session confirmée", "sessions confirmées")
        write(batch.confirmations, to: sessions, message: count, context: context, undo: undo, report: report)
    }

    /// Choisit le type d'une session. Section 11 : cette réponse apprend à l'app.
    static func setActivity(_ activity: ActivityType, of session: WorkSession, context: ModelContext, undo: UndoCenter?,
                            report: @escaping (String?) -> Void) {
        let old: String = session.activityRaw
        guard old != activity.rawValue else { return }
        session.activity = activity
        saveChange(of: session, message: "Type changé : \(activity.title)", context: context, undo: undo, report: report) { (s: WorkSession) in
            s.activityRaw = old
        }
    }

    /// Change le lieu. Le type suit s'il allait avec l'ancien lieu.
    static func setPlace(_ place: Place?, of session: WorkSession, context: ModelContext, undo: UndoCenter?,
                         report: @escaping (String?) -> Void) {
        let oldPlace: UUID? = session.place?.uid
        guard oldPlace != place?.uid else { return }
        let oldActivity: String = session.activityRaw
        let followed: Bool = session.activity == .unknown || session.place.map { $0.type.defaultActivity == session.activity } ?? false
        session.place = place
        if followed, let type = place?.type.defaultActivity { session.activity = type }
        saveChange(of: session, message: "Lieu changé : \(place?.name ?? "aucun")", context: context, undo: undo, report: report) { (s: WorkSession) in
            let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            s.place = places.first(where: { $0.uid == oldPlace })
            s.activityRaw = oldActivity
        }
    }

    private static func saveChange(of session: WorkSession, message: String, context: ModelContext, undo: UndoCenter?,
                                   report: @escaping (String?) -> Void, revert: @escaping (WorkSession) -> Void) {
        do {
            try context.save()
        } catch {
            revert(session)
            report("Impossible d'enregistrer. Réessaie.")
            return
        }
        report(nil)
        let taught: LearnedState = LearnedState()
        HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
        LiveActivityService.sessionDidChange()
        let uid: UUID = session.uid
        undo?.register(message: message) {
            taught.putBack()
            guard let changed = find(uid, in: context) else { return }
            revert(changed)
            context.saveOrReport()
            LiveActivityService.sessionDidChange()
        }
    }

    private struct Before {
        let uid: UUID
        let isConfirmed: Bool
        let chosenStart: Date?
        let chosenEnd: Date?
    }

    /// Une seule sauvegarde : tout passe ou rien ne change.
    private static func write(_ confirmations: [SessionConfirmation], to sessions: [WorkSession], message: String, context: ModelContext,
                              undo: UndoCenter?, report: @escaping (String?) -> Void) {
        var changed: [WorkSession] = []
        var before: [Before] = []
        var events: [DetectionEvent] = []
        for confirmation in confirmations {
            guard let session = sessions.first(where: { $0.uid == confirmation.id }) else { continue }
            before.append(Before(uid: session.uid, isConfirmed: session.isConfirmed, chosenStart: session.chosenStart, chosenEnd: session.chosenEnd))
            if !session.isConfirmed {
                let event: DetectionEvent = confirmationEvent(of: session)
                context.insert(event)
                events.append(event)
            }
            session.chosenStart = confirmation.chosenStart
            session.chosenEnd = confirmation.chosenEnd
            session.isConfirmed = true
            changed.append(session)
        }
        do {
            try context.save()
        } catch {
            restore(before, in: context)
            for event in events { context.delete(event) }
            report("Impossible d'enregistrer ta réponse. Réessaie.")
            return
        }
        report(nil)
        let taught: LearnedState = LearnedState()
        for session in changed { didAnswer(session) }
        LiveActivityService.sessionDidChange()
        undo?.register(message: message) {
            taught.putBack()
            restore(before, in: context)
            context.saveOrReport()
            LiveActivityService.sessionDidChange()
        }
    }

    private static func restore(_ before: [Before], in context: ModelContext) {
        for old in before {
            guard let session = find(old.uid, in: context) else { continue }
            session.isConfirmed = old.isConfirmed
            session.chosenStart = old.chosenStart
            session.chosenEnd = old.chosenEnd
        }
    }

    private static func confirmationEvent(of session: WorkSession) -> DetectionEvent {
        return DetectionEvent(kind: .arrivalConfirmed, placeName: session.place?.name, placeUID: session.place?.uid,
                              detail: "Confirmé dans l'app (session \(session.uid.uuidString))")
    }

    /// Section 11 : une réponse apprend à l'app, et la question ne revient plus.
    private static func didAnswer(_ session: WorkSession) {
        PlannedConfirmation().noteAnswer(session.uid, isRunning: session.endDate == nil)
        HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
        NotificationCoordinator.sessionAnswered(session.uid)
        NowPostponeStore().clear(session.uid)
    }
}

/// Chrono en direct. Lui seul bat la seconde : le reste de l'écran n'est jamais redessiné avec lui.
struct SessionChrono: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var heroTone
    @ScaledMetric private var points: CGFloat
    private let label: String
    private let seconds: (Date) -> Int

    /// `size` : taille des heures et minutes au réglage de texte normal.
    init(label: String, size: CGFloat, seconds: @escaping (Date) -> Int) {
        self._points = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
        self.label = label
        self.seconds = seconds
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { timeline in
            figure(max(0, seconds(timeline.date)))
        }
    }

    private func figure(_ total: Int) -> some View {
        let size: CGFloat = min(points, 110)
        let quiet: Color = heroTone.map { PLTHeroColors(tone: $0, palette: palette).secondary } ?? palette.textSecondary
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(String(format: "%d:%02d", total / 3600, (total % 3600) / 60))
                .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.heroOn)
            Text(String(format: ":%02d", total % 60))
                .font(.system(size: size * 0.4, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(quiet)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Formatting.duration(seconds: total))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Deux boutons côte à côte, le principal toujours à gauche. L'un sous l'autre en très grand texte.
struct SessionButtonPair<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout { content }
    }
}

extension WorkSession {
    /// Réponses possibles à « combien je compte ? ». Vide tant qu'elle tourne.
    @MainActor
    func answerChoices(base: CalculationBase) -> [SessionChoice] {
        guard let end = endDate else { return [] }
        let planned: ShiftFact? = modelContext.flatMap { plannedSlot(in: $0) }
        let isDoubtful: Bool = SessionDurations.hasUnresolvedDoubt(start: startDate, end: end, chosenStart: nil, chosenEnd: nil, calendar: calendar)
        let usual: ShiftFact? = planned == nil && isDoubtful ? UsualHours.slot(start: startDate, end: end, history: pastHours(), calendar: calendar) : nil
        return SessionChoiceRules.choices(start: startDate, end: end, base: base, unpaid: UnpaidBreaks.intervals(for: uid),
                                          planned: planned, usual: usual, calendar: calendar)
    }

    /// Tes réponses des deux derniers mois au même endroit, pour la même activité.
    @MainActor
    private func pastHours() -> [PastHours] {
        guard let context = modelContext, let place = place?.uid else { return [] }
        let to: Date = startDate
        let from: Date = to.addingTimeInterval(-62 * 24 * 3600)
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.isConfirmed && $0.startDate > from && $0.startDate < to })
        return ((try? context.fetch(query)) ?? []).compactMap { (s: WorkSession) -> PastHours? in
            guard s.source == .gps, let end = s.endDate, s.place?.uid == place, s.activity == activity else { return nil }
            return PastHours(start: s.startDate, end: end, chosenStart: s.chosenStart, chosenEnd: s.chosenEnd)
        }
    }
}

/// Les réponses en un toucher d'une session à confirmer : son type s'il manque, puis combien compter.
struct SessionAnswerButtons: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let session: WorkSession
    let base: CalculationBase
    let report: (String?) -> Void

    var body: some View {
        // La réponse « Juste passé » enlève la session pendant que sa carte s'en va.
        if session.isDeleted || session.modelContext == nil {
            EmptyView()
        } else if PassedByRules.isShort(start: session.startDate, end: session.endDate) {
            VStack(spacing: 12) {
                answers
                SessionPassedButton(session: session)
            }
        } else {
            answers
        }
    }

    @ViewBuilder
    private var answers: some View {
        if session.activity == .unknown {
            VStack(spacing: 12) {
                SessionButtonPair {
                    typeButton(.work)
                    typeButton(.education)
                }
                SessionButtonPair {
                    typeButton(.shopping)
                    typeButton(.personal)
                }
            }
        } else if session.endDate == nil {
            Button("Oui, c'est bon") {
                guard SessionControls.acceptsTap() else { return }
                SessionControls.confirm(session, context: context, undo: undoCenter, report: report)
            }
            .buttonStyle(.pltPrimary)
        } else {
            let choices: [SessionChoice] = session.answerChoices(base: base)
            SessionButtonPair {
                ForEach(choices) { (choice: SessionChoice) in
                    PLTChoiceButton(title: choices.count == 1 ? "Confirmer \(choice.durationText)" : choice.durationText,
                                    detail: choice.answer.title, isProminent: false) {
                        guard SessionControls.acceptsTap() else { return }
                        SessionControls.answer(choice, isRealChoice: choices.count > 1, for: session, base: base, context: context,
                                               undo: undoCenter, report: report)
                    }
                }
            }
        }
    }

    private func typeButton(_ activity: ActivityType) -> some View {
        Button(activity.title) {
            guard SessionControls.acceptsTap() else { return }
            SessionControls.setActivity(activity, of: session, context: context, undo: undoCenter, report: report)
        }
        .buttonStyle(.pltSecondary)
    }
}

/// « Juste passé » : la session détectée sort des heures, « Annuler » la remet. Sans « Annuler », une question d'abord.
struct SessionPassedButton: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var asks: Bool = false
    let session: WorkSession

    var body: some View {
        if !session.isDeleted, session.modelContext != nil,
           let title = PassedByRules.title(activity: session.activity, source: session.source, start: session.startDate, end: session.endDate) {
            Button(title) {
                guard SessionControls.acceptsTap() else { return }
                if undoCenter?.isEnabled == true { remove() } else { asks = true }
            }
            .buttonStyle(.pltSecondary)
            .confirmationDialog("Supprimer cette session ?", isPresented: $asks, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { remove() }
                Button("Annuler", role: .cancel) { }
            }
        }
    }

    private func remove() {
        SessionControls.passedBy(session, context: context, undo: undoCenter)
    }
}

/// Les deux boutons d'une session en cours : Arrêter puis Pause, ou Reprendre puis Arrêter. Même ordre partout.
/// Fin prévue dépassée : un troisième bouton arrête à l'heure prévue, sans rien corriger après.
struct SessionRunningButtons<Correct: View>: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let session: WorkSession
    /// Fin du créneau quand elle est passée, nil sinon.
    var overdueEnd: Date? = nil
    /// nil : maintenant. Sinon l'heure de fin prévue.
    let onStop: (Date?) -> Void
    let report: (String?) -> Void
    /// À la place de Pause quand le module Pauses est coupé.
    @ViewBuilder let correct: () -> Correct

    var body: some View {
        VStack(spacing: 12) {
            if let end = overdueEnd {
                Button("Fini à \(Formatting.clock(end, calendar: session.calendar))") { onStop(end) }
                    .buttonStyle(PLTHeroButtonStyle(tone: session.activity.tone, isPrimary: true))
            }
            pair
        }
    }

    private var pair: some View {
        let tone: PLTTone = session.activity.tone
        let hasBreaks: Bool = modules.isActive("breaks")
        let isPaused: Bool = hasBreaks && BreakStore.shared.runningBreak(for: session.uid) != nil
        return SessionButtonPair {
            if isPaused {
                Button {
                    guard SessionControls.acceptsTap() else { return }
                    report(SessionBreaks.stop(session, undo: undoCenter))
                } label: {
                    Label("Reprendre", systemImage: "play.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: tone, isPrimary: overdueEnd == nil))
                Button {
                    onStop(nil)
                } label: {
                    Label("Arrêter", systemImage: "stop.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: tone))
            } else {
                Button {
                    onStop(nil)
                } label: {
                    Label("Arrêter", systemImage: "stop.fill")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: tone, isPrimary: overdueEnd == nil))
                if hasBreaks {
                    Button {
                        guard SessionControls.acceptsTap() else { return }
                        report(SessionBreaks.start(session, undo: undoCenter))
                    } label: {
                        Label("Pause", systemImage: "pause.fill")
                    }
                    .buttonStyle(PLTHeroButtonStyle(tone: tone))
                } else {
                    correct()
                        .buttonStyle(PLTHeroButtonStyle(tone: tone))
                }
            }
        }
    }
}
