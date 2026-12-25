import Foundation
import AppIntents
import SwiftData
import UniformTypeIdentifiers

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
    /// Le lieu du dernier démarrage de cette activité, sinon le seul lieu possible. nil s'il y en a plusieurs : on ne devine pas.
    static func usualPlace(for activity: ActivityType, store: LastStartStore, context: ModelContext) -> Place? {
        // Démarré sans lieu la dernière fois, exprès : on ne rajoute rien.
        if activity == store.activity && store.placeUID == nil { return nil }
        let places: [Place] = ((try? context.fetch(FetchDescriptor<Place>())) ?? []).filter { (p: Place) -> Bool in
            StartRules.accepts(type: p.type, alsoWorksHere: p.alsoWorksHere, activity: activity)
        }
        let uid: UUID? = StartRules.place(last: activity == store.activity ? store.placeUID : nil, candidates: places.map { $0.uid })
        return places.first(where: { (p: Place) -> Bool in p.uid == uid })
    }

    /// Temps compté d'une session qui vient de s'arrêter, pauses non payées retirées. Les secondes exactes, sans arrondi.
    private static func workedSeconds(_ session: WorkSession, now: Date) -> Int {
        return session.worked(base: .exact, now: now).seconds
    }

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

        let place: Place? = usualPlace(for: activity, store: store, context: context)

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
        let place: Place? = usualPlace(for: activity, store: store, context: context)
        do {
            let session: WorkSession = try service.start(activity: activity, place: place, now: Date())
            session.isConfirmed = false
            session.note = SignalRules.note(signal: signal)
            context.insert(DetectionEvent(kind: .sessionStarted, placeName: place?.name, placeUID: place?.uid,
                                          detail: SignalRules.note(signal: signal)))
            try context.save()
            LiveActivityService.sessionDidChange()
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
            SessionBreaks.close(sessionUID: stopped.uid, at: stopped.endDate ?? now)
            return IntentDialogs.stopped(activity: stopped.activity, seconds: workedSeconds(stopped, now: now))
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
            let now: Date = Date()
            let stopped: WorkSession = try service.stop(running, now: now)
            SessionBreaks.close(sessionUID: stopped.uid, at: stopped.endDate ?? now)
            return IntentDialogs.stopped(activity: stopped.activity, seconds: workedSeconds(stopped, now: now))
        } catch {
            return IntentDialogs.failure
        }
    }

    /// Même réponse que « Demande-moi ». Une question pas comprise le dit.
    static func ask(_ question: String) -> String {
        let container: ModelContainer
        do {
            container = try IntentStore.sharedContainer()
        } catch {
            return IntentDialogs.storeUnavailable
        }
        do {
            let settings: AppSettings = AppSettings()
            let facts: AppFacts = try FactsBuilder.load(context: container.mainContext, base: settings.calculationBase)
            return AskSource.answer(question, facts: facts, settings: settings).text
        } catch {
            return IntentDialogs.failure
        }
    }

    struct ReadShifts {
        let slots: [DateInterval]
        let question: String
    }

    struct Refusal: Error {
        let text: String
    }

    static func readShifts(_ line: String) -> Result<ReadShifts, Refusal> {
        let calendar: Calendar = Calendar.current
        guard let slots = QuickWish.hours(line, now: Date(), calendar: calendar), !slots.isEmpty else { return .failure(Refusal(text: IntentDialogs.noHours)) }
        do {
            let facts: AppFacts = try FactsBuilder.load(context: try IntentStore.sharedContainer().mainContext, base: AppSettings().calculationBase)
            if QuickWish.isPlanned(slots, shifts: facts.shifts) { return .failure(Refusal(text: IntentDialogs.alreadyPlanned)) }
            let clash: ShiftFact? = facts.shifts.first { (shift: ShiftFact) -> Bool in slots.contains { $0.start < shift.end && shift.start < $0.end } }
            return .success(ReadShifts(slots: slots, question: IntentDialogs.askShifts(slots, clash: clash, calendar: calendar)))
        } catch {
            return .failure(Refusal(text: IntentDialogs.storeUnavailable))
        }
    }

    /// Même lieu et même employeur que ton dernier créneau de taf.
    static func addShifts(_ slots: [DateInterval]) -> String {
        do {
            let context: ModelContext = try IntentStore.sharedContainer().mainContext
            let known: [PlannedShift] = try context.fetch(FetchDescriptor<PlannedShift>(sortBy: [SortDescriptor(\PlannedShift.start, order: .reverse)])).filter { $0.activity == .work }
            let last: PlannedShift? = known.first { $0.placeUID != nil }
            let missing: [DateInterval] = slots.filter { (slot: DateInterval) -> Bool in !known.contains { $0.start == slot.start && $0.end == slot.end } }
            let created: [PlannedShift] = missing.map { PlannedShift(start: $0.start, end: $0.end, activity: .work, placeUID: last?.placeUID, employerUID: last?.employerUID) }
            PlanningActions.add(created, message: "", context: context, undo: nil)
            return IntentDialogs.shiftsAdded(created.count)
        } catch {
            return IntentDialogs.storeUnavailable
        }
    }

    static func addGroceries(_ line: String) -> String {
        let items: [GroceryItem] = Groceries.read(line)
        if items.isEmpty { return IntentDialogs.noGroceries }
        var data: GroceryData = GroceryData.load()
        data.items = Groceries.added(items, to: data.items)
        data.save()
        return IntentDialogs.groceriesAdded(items, left: Groceries.left(data).count)
    }

    static func addHomework(_ line: String) async -> String {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let facts: AppFacts
        do {
            facts = try FactsBuilder.load(context: try IntentStore.sharedContainer().mainContext, base: AppSettings().calculationBase)
        } catch {
            return IntentDialogs.storeUnavailable
        }
        var data: HomeworkData = HomeworkData.load()
        let classes: [ClassSlot] = ClassDayReader.classes(facts: facts, from: calendar.startOfDay(for: now), days: Homeworks.horizonDays, calendar: calendar)
        guard let item = Homeworks.make(line, classes: classes, items: data.items, extra: QuickWish.usualSubjects, now: now, calendar: calendar) else {
            return IntentDialogs.noHomework
        }
        data.items.append(item)
        data.save()
        await ModuleReminderSync.homework(facts: facts)
        return IntentDialogs.homeworkAdded(item, now: now, calendar: calendar)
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
        // Mêmes totaux que l'Accueil : une session à confirmer ne compte pas encore.
        for s in sessions where s.isConfirmed {
            inputs.append(DaySessionInput(id: s.uid, start: s.startDate, end: s.endDate, activity: s.activity,
                                          chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, unpaid: unpaid[s.uid] ?? []))
        }
        let work: ActivityDayTotal = DaySummary.total(activity: .work, day: now, inputs: inputs, base: base, now: now, calendar: calendar)
        let study: ActivityDayTotal = DaySummary.total(activity: .education, day: now, inputs: inputs, base: base, now: now, calendar: calendar)
        let running: Bool = sessions.contains(where: { (s: WorkSession) -> Bool in s.endDate == nil })
        let waiting: Int = sessions.filter { (s: WorkSession) -> Bool in
            !s.isConfirmed && s.endDate != nil && DaySummary.overlapsDay(start: s.startDate, end: s.endDate, day: now, now: now, calendar: calendar)
        }.count
        return IntentDialogs.today(workSeconds: work.seconds, studySeconds: study.seconds, isRunning: running, waiting: waiting)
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

/// « Demande à Life Tracker » : Siri demande la question, l'app répond avec tes données.
struct AskIntent: AppIntent {
    static var title: LocalizedStringResource = "Poser une question"
    static var description: IntentDescription = IntentDescription("Répond sur tes heures, ton planning, ton contrat ou ta paie.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Question", requestValueDialog: IntentDialog("Tu veux savoir quoi ?"))
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.ask(question)
        return .result(dialog: "\(text)")
    }
}

/// « Note un devoir » : une phrase dite en sortant de cours, la matière et le jour se devinent.
struct AddHomeworkIntent: AppIntent {
    static var title: LocalizedStringResource = "Noter un devoir"
    static var description: IntentDescription = IntentDescription("Une phrase suffit : « maths exercice 12 pour jeudi ».")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Devoir", requestValueDialog: IntentDialog("C'est quoi, et pour quand ?"))
    var line: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = await IntentActions.addHomework(line)
        return .result(dialog: "\(text)")
    }
}

/// « Ajoute aux courses » : le frigo ouvert, les mains prises.
struct AddGroceriesIntent: AppIntent {
    static var title: LocalizedStringResource = "Ajouter aux courses"
    static var description: IntentDescription = IntentDescription("Une phrase suffit : « du lait et deux baguettes ».")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Articles", requestValueDialog: IntentDialog("Il manque quoi ?"))
    var line: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.addGroceries(line)
        return .result(dialog: "\(text)")
    }
}

/// « Ajoute un créneau » : le responsable t'appelle, tu le dis à voix haute, l'app relit avant d'ajouter.
struct AddShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Ajouter un créneau de taf"
    static var description: IntentDescription = IntentDescription("Une phrase suffit : « samedi de 14 h à 18 h ».")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Horaires", requestValueDialog: IntentDialog("Quel jour, de quelle heure à quelle heure ?"))
    var line: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch IntentActions.readShifts(line) {
        case .failure(let refusal):
            return .result(dialog: "\(refusal.text)")
        case .success(let read):
            try await requestConfirmation(result: .result(dialog: "\(read.question)"))
            let text: String = IntentActions.addShifts(read.slots)
            return .result(dialog: "\(text)")
        }
    }
}

enum WallpaperSceneIntent: String, AppEnum {
    case auto, dawn, day, dusk, night

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Ciel"
    static var caseDisplayRepresentations: [WallpaperSceneIntent: DisplayRepresentation] = [
        .auto: "Selon l'heure", .dawn: "Aube", .day: "Jour", .dusk: "Soir", .night: "Nuit"
    ]
}

/// L'image de la semaine, à donner à « Définir le fond d'écran » dans une automatisation. Dès le dimanche, c'est la semaine qui vient.
struct WeekWallpaperIntent: AppIntent {
    static var title: LocalizedStringResource = "Fond d'écran de ma semaine"
    static var description: IntentDescription = IntentDescription("Ta semaine dessinée en paysage. À donner à « Définir le fond d'écran ».")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Ciel", default: .auto)
    var sky: WallpaperSceneIntent

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let now: Date = Date()
        let calendar: Calendar = PlanningSupport.calendar
        let facts: AppFacts = try FactsBuilder.load(context: try IntentStore.sharedContainer().mainContext, base: AppSettings().calculationBase)
        let relief: WeekRelief = WeekRelief(poster: WeekPoster.current(facts: facts, now: now, calendar: calendar))
        let scene: WallpaperScene = WallpaperScene(rawValue: sky.rawValue) ?? WeekRelief.scene(hour: calendar.component(.hour, from: now))
        let data: Data = WeekWallpaperView.render(relief, scene: scene)?.pngData() ?? Data()
        return .result(value: IntentFile(data: data, filename: "Ma semaine.png", type: .png))
    }
}

/// Questions prêtes, dites en une phrase à Siri.
enum QuickQuestion: String, AppEnum {
    case nextShift
    case weekHours
    case weekPlan
    case monthPay

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "Question")

    static let caseDisplayRepresentations: [QuickQuestion: DisplayRepresentation] = [
        QuickQuestion.nextShift: DisplayRepresentation(title: "Mon prochain créneau"),
        QuickQuestion.weekHours: DisplayRepresentation(title: "Mes heures de la semaine"),
        QuickQuestion.weekPlan: DisplayRepresentation(title: "Mon planning de la semaine"),
        QuickQuestion.monthPay: DisplayRepresentation(title: "Ma paie du mois")
    ]

    /// Phrase comprise par `AskRules`.
    var question: String {
        switch self {
        case .nextShift: return "Je bosse quand ?"
        case .weekHours: return "Combien j'ai bossé cette semaine ?"
        case .weekPlan: return "Mon planning de la semaine"
        case .monthPay: return "Combien je vais gagner ce mois-ci ?"
        }
    }
}

struct QuickQuestionIntent: AppIntent {
    static var title: LocalizedStringResource = "Question rapide"
    static var description: IntentDescription = IntentDescription("Ton prochain créneau, tes heures, ton planning ou ta paie du mois.")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Question", default: .nextShift)
    var topic: QuickQuestion

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = IntentActions.ask(topic.question)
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
        AppShortcut(intent: QuickQuestionIntent(),
                    phrases: ["\(\.$topic) avec \(.applicationName)",
                              "Je bosse quand avec \(.applicationName)"],
                    shortTitle: "Mon prochain créneau",
                    systemImageName: "calendar")
        AppShortcut(intent: OpenToolIntent(),
                    phrases: ["Ouvre \(\.$tool) dans \(.applicationName)",
                              "Ouvre mes \(\.$tool) dans \(.applicationName)",
                              "Montre \(\.$tool) dans \(.applicationName)"],
                    shortTitle: "Ouvrir une fonction",
                    systemImageName: "square.grid.2x2")
        AppShortcut(intent: AddHomeworkIntent(),
                    phrases: ["Note un devoir dans \(.applicationName)",
                              "Ajoute un devoir dans \(.applicationName)"],
                    shortTitle: "Noter un devoir",
                    systemImageName: "book.closed")
        AppShortcut(intent: AddGroceriesIntent(),
                    phrases: ["Ajoute aux courses dans \(.applicationName)",
                              "Il manque un truc dans \(.applicationName)"],
                    shortTitle: "Ajouter aux courses",
                    systemImageName: "cart")
        AppShortcut(intent: AddShiftIntent(),
                    phrases: ["Ajoute un créneau dans \(.applicationName)",
                              "Note un créneau dans \(.applicationName)"],
                    shortTitle: "Ajouter un créneau",
                    systemImageName: "calendar.badge.plus")
        AppShortcut(intent: TellWorkIntent(),
                    phrases: ["Je suis \(\.$message) avec \(.applicationName)",
                              "Préviens mon taf avec \(.applicationName)"],
                    shortTitle: "Prévenir le taf",
                    systemImageName: "bubble.right")
        AppShortcut(intent: AskIntent(),
                    phrases: ["Demande à \(.applicationName)",
                              "Question pour \(.applicationName)"],
                    shortTitle: "Poser une question",
                    systemImageName: "text.bubble")
    }
}
