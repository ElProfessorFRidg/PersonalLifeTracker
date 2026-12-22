import Foundation
import AppIntents
import SwiftData

/// Conteneur SwiftData partagé entre l'app et les raccourcis : un seul par processus, ouvert à la demande.
/// Un raccourci lancé à froid n'a aucune vue : il passe par ici, comme l'app (AppModelContainer.make()).
@MainActor
enum IntentStore {
    private static var cached: ModelContainer? = nil

    static func sharedContainer() throws -> ModelContainer {
        if let container = cached { return container }
        let container: ModelContainer = try AppModelContainer.make()
        cached = container
        return container
    }
}

/// Choix d'activité proposé dans Raccourcis.
enum StartActivityOption: String, AppEnum {
    case work
    case education

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "Activité")

    static let caseDisplayRepresentations: [StartActivityOption: DisplayRepresentation] = [
        StartActivityOption.work: DisplayRepresentation(title: "Taf"),
        StartActivityOption.education: DisplayRepresentation(title: "Cours")
    ]

    var activity: ActivityType {
        switch self {
        case .work: return .work
        case .education: return .education
        }
    }
}

/// Logique des raccourcis : renvoie le texte à dire. Ne jette jamais d'erreur (refus poli).
@MainActor
enum IntentActions {
    static func startWork(option: StartActivityOption?) -> String {
        let container: ModelContainer
        do {
            container = try IntentStore.sharedContainer()
        } catch {
            return IntentDialogs.storeUnavailable
        }
        let context: ModelContext = container.mainContext
        let service: SessionService = SessionService(context: context)
        let store: LastStartStore = LastStartStore()

        let lastActivity: ActivityType? = store.activity
        let activity: ActivityType = option?.activity ?? lastActivity ?? ActivityType.work

        var place: Place? = nil
        if activity == lastActivity, let uid = store.placeUID {
            let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            place = places.first(where: { (p: Place) -> Bool in p.uid == uid })
        }

        do {
            _ = try service.start(activity: activity, place: place, now: Date())
            store.remember(activity: activity, placeUID: place?.uid)
            return IntentDialogs.started(activity: activity, placeName: place?.name)
        } catch SessionServiceError.alreadyRunning {
            if let running = try? service.runningSession() {
                return IntentDialogs.alreadyRunning(activity: running.activity, since: running.startDate,
                                                    calendar: running.calendar)
            }
            return "Une session tourne déjà. Arrête-la d'abord."
        } catch {
            return IntentDialogs.failure
        }
    }

    /// Arrivée ou départ envoyé par une automatisation Raccourcis (Wi-Fi, CarPlay, chargeur, tag NFC). La session créée reste
    /// à confirmer : un signal est un indice, pas une preuve.
    static func signalArrival(option: StartActivityOption?, signal: String?) -> String {
        let container: ModelContainer
        do {
            container = try IntentStore.sharedContainer()
        } catch {
            return IntentDialogs.storeUnavailable
        }
        let context: ModelContext = container.mainContext
        let service: SessionService = SessionService(context: context)
        do {
            if let running = try service.runningSession() {
                return IntentDialogs.arrivalIgnored(activity: running.activity, since: running.startDate, calendar: running.calendar)
            }
        } catch {
            return IntentDialogs.failure
        }
        let store: LastStartStore = LastStartStore()
        let activity: ActivityType = option?.activity ?? store.activity ?? ActivityType.work
        var place: Place? = nil
        if activity == store.activity, let uid = store.placeUID {
            let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            place = places.first(where: { (p: Place) -> Bool in p.uid == uid })
        }
        do {
            let session: WorkSession = try service.start(activity: activity, place: place, now: Date())
            session.isConfirmed = false
            session.note = SignalRules.note(signal: signal)
            context.insert(DetectionEvent(kind: .sessionStarted, placeName: place?.name, placeUID: place?.uid,
                                          detail: SignalRules.note(signal: signal)))
            try context.save()
            return IntentDialogs.started(activity: activity, placeName: place?.name)
        } catch {
            return IntentDialogs.failure
        }
    }

    static func signalDeparture(signal: String?) -> String {
        let container: ModelContainer
        do {
            container = try IntentStore.sharedContainer()
        } catch {
            return IntentDialogs.storeUnavailable
        }
        let context: ModelContext = container.mainContext
        let service: SessionService = SessionService(context: context)
        let now: Date = Date()
        do {
            guard let running = try service.runningSession() else { return IntentDialogs.nothingRunning }
            if !SignalRules.acceptsDeparture(start: running.startDate, now: now) { return IntentDialogs.departureTooEarly }
            let stopped: WorkSession = try service.stop(running, now: now)
            context.insert(DetectionEvent(kind: .sessionStopped, placeName: stopped.place?.name, placeUID: stopped.place?.uid,
                                          detail: SignalRules.note(signal: signal)))
            try context.save()
            return IntentDialogs.stopped(activity: stopped.activity, seconds: stopped.exactSeconds(now: now))
        } catch {
            return IntentDialogs.failure
        }
    }

    /// Un seul tag pour les deux sens : arrivée si rien ne tourne, départ sinon.
    static func signalToggle(option: StartActivityOption?, signal: String?) -> String {
        do {
            let container: ModelContainer = try IntentStore.sharedContainer()
            let running: WorkSession? = try SessionService(context: container.mainContext).runningSession()
            return running == nil ? signalArrival(option: option, signal: signal) : signalDeparture(signal: signal)
        } catch {
            return IntentDialogs.storeUnavailable
        }
    }

    static func stopSession() -> String {
        let container: ModelContainer
        do {
            container = try IntentStore.sharedContainer()
        } catch {
            return IntentDialogs.storeUnavailable
        }
        let service: SessionService = SessionService(context: container.mainContext)
        do {
            guard let running = try service.runningSession() else { return IntentDialogs.nothingRunning }
            let stopped: WorkSession = try service.stop(running, now: Date())
            return IntentDialogs.stopped(activity: stopped.activity, seconds: stopped.exactSeconds(now: Date()))
        } catch {
            return IntentDialogs.failure
        }
    }

    static func todayHours() -> String {
        let container: ModelContainer
        do {
            container = try IntentStore.sharedContainer()
        } catch {
            return IntentDialogs.storeUnavailable
        }
        let context: ModelContext = container.mainContext
        let sessions: [WorkSession]
        do {
            sessions = try context.fetch(FetchDescriptor<WorkSession>())
        } catch {
            return IntentDialogs.failure
        }
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let base: CalculationBase = AppSettings().calculationBase
        let unpaid: [UUID: [BreakInterval]] = UnpaidBreaks.bySession()
        var inputs: [DaySessionInput] = []
        for s in sessions {
            inputs.append(DaySessionInput(id: s.uid, start: s.startDate, end: s.endDate, activity: s.activity,
                                          chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, unpaid: unpaid[s.uid] ?? []))
        }
        let work: ActivityDayTotal = DaySummary.total(activity: .work, day: now, inputs: inputs, base: base, now: now, calendar: calendar)
        let study: ActivityDayTotal = DaySummary.total(activity: .education, day: now, inputs: inputs, base: base, now: now, calendar: calendar)
        let running: Bool = sessions.contains(where: { (s: WorkSession) -> Bool in s.endDate == nil })
        return IntentDialogs.today(workSeconds: work.seconds, studySeconds: study.seconds, isRunning: running)
    }
}

struct StartWorkIntent: AppIntent {
    static var title: LocalizedStringResource = "Démarrer le taf"
    static var description: IntentDescription = IntentDescription("Démarre une session. Sans choix, je reprends la dernière activité et le dernier lieu.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Activité")
    var activity: StartActivityOption?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.startWork(option: activity)
        return .result(dialog: "\(text)")
    }
}

struct StopSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "Arrêter ma session"
    static var description: IntentDescription = IntentDescription("Arrête la session en cours.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.stopSession()
        return .result(dialog: "\(text)")
    }
}

struct TodayHoursIntent: AppIntent {
    static var title: LocalizedStringResource = "Mes heures aujourd'hui"
    static var description: IntentDescription = IntentDescription("Dit tes heures de taf et de cours d'aujourd'hui.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.todayHours()
        return .result(dialog: "\(text)")
    }
}

struct SignalArrivalIntent: AppIntent {
    static var title: LocalizedStringResource = "Signal d'arrivée"
    static var description: IntentDescription = IntentDescription("Pour une automatisation (Wi-Fi, CarPlay, chargeur) : note ton arrivée, à confirmer. Ne fait rien si une session tourne déjà.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Activité")
    var activity: StartActivityOption?

    @Parameter(title: "Nom du signal")
    var signal: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.signalArrival(option: activity, signal: signal)
        return .result(dialog: "\(text)")
    }
}

struct SignalDepartureIntent: AppIntent {
    static var title: LocalizedStringResource = "Signal de départ"
    static var description: IntentDescription = IntentDescription("Pour une automatisation : note ton départ. Ignoré pendant les 5 minutes qui suivent l'arrivée.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Nom du signal")
    var signal: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.signalDeparture(signal: signal)
        return .result(dialog: "\(text)")
    }
}

struct TogglePointageIntent: AppIntent {
    static var title: LocalizedStringResource = "Pointer (arrivée ou départ)"
    static var description: IntentDescription = IntentDescription("Pour un tag NFC : le premier passage note ton arrivée, le suivant ton départ.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Activité")
    var activity: StartActivityOption?

    @Parameter(title: "Nom du signal")
    var signal: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.signalToggle(option: activity, signal: signal)
        return .result(dialog: "\(text)")
    }
}

struct LifeTrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartWorkIntent(),
                    phrases: ["Démarre mon taf avec \(.applicationName)",
                              "Lance mon taf avec \(.applicationName)"],
                    shortTitle: "Démarrer le taf",
                    systemImageName: "play.fill")
        AppShortcut(intent: StopSessionIntent(),
                    phrases: ["Arrête ma session avec \(.applicationName)",
                              "Stoppe mon taf avec \(.applicationName)"],
                    shortTitle: "Arrêter ma session",
                    systemImageName: "stop.fill")
        AppShortcut(intent: TodayHoursIntent(),
                    phrases: ["Mes heures aujourd'hui avec \(.applicationName)",
                              "Combien j'ai fait aujourd'hui avec \(.applicationName)"],
                    shortTitle: "Mes heures aujourd'hui",
                    systemImageName: "clock")
    }
}
