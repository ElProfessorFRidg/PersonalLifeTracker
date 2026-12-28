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

    /// Même réponse que « Demande-moi ». Une question pas comprise le dit, ou `unread` à la place.
    static func ask(_ question: String, unread: String? = nil) -> String {
        let container: ModelContainer
        do {
            container = try IntentStore.sharedContainer()
        } catch {
            return IntentDialogs.storeUnavailable
        }
        do {
            let settings: AppSettings = AppSettings()
            let facts: AppFacts = try FactsBuilder.load(context: container.mainContext, base: settings.calculationBase)
            let answer: AskAnswer = AskSource.answer(question, facts: facts, settings: settings)
            return answer.understood ? answer.text : (unread ?? answer.text)
        } catch {
            return IntentDialogs.failure
        }
    }

    /// Chercher un trou demande aussi les heures de cours.
    private static func known(_ line: String, facts: AppFacts) -> AppFacts {
        let calendar: Calendar = Calendar.current
        guard let time = TimeWish.read(line, jobs: facts.jobNames, now: Date(), calendar: calendar), let first = time.days.first else { return facts }
        return facts.withClassDays(from: first, days: time.days.count, calendar: calendar).withOwnTimes()
    }

    /// Ce que la phrase note, avec tes données pour la relire.
    static func read(_ line: String) -> (note: SaidNote, facts: AppFacts)? {
        guard let context = try? IntentStore.sharedContainer().mainContext,
              let facts = try? FactsBuilder.load(context: context, base: AppSettings().calculationBase),
              let note = SaidNote.read(line, facts: known(line, facts: facts), categories: ArgentExpensesData.load().categories, subjects: NotedActions.gradeSubjects(), noted: NotedActions.things(for: line), now: Date(), calendar: Calendar.current) else { return nil }
        return (note, facts)
    }

    /// Écrit ce qui vient d'être relu, et dit que c'est fait.
    static func write(_ note: SaidNote, line: String, facts: AppFacts) async -> String {
        let now: Date = Date()
        switch note {
        case .slots(let slots): return addShifts(slots)
        case .groceries: return addGroceries(line)
        case .homework(let said): return await addHomework(said)
        case .start: return startWork(option: nil)
        case .stop: return stopSession()
        case .pause(let isOver):
            guard let context = try? IntentStore.sharedContainer().mainContext else { return IntentDialogs.storeUnavailable }
            return NotedActions.pause(isOver: isOver, context: context, undo: nil) ?? (isOver ? "Pause finie." : "Bonne pause.")
        case .unsure(let text): return "\(text) Redis-le en le précisant."
        case .change(let change):
            guard let context = try? IntentStore.sharedContainer().mainContext else { return IntentDialogs.storeUnavailable }
            let result: VoiceApply.Outcome = VoiceApply.run(change, context: context, undo: nil)
            return result.failed ? result.text : result.text + "."
        case .leave(let leave):
            guard let context = try? IntentStore.sharedContainer().mainContext else { return IntentDialogs.storeUnavailable }
            PlanningActions.addLeave(from: leave.first, to: leave.last, kind: leave.kind.rawValue, message: "", context: context, undo: nil)
            return IntentDialogs.noted
        case .expense(let cents, let category, let day):
            NotedActions.expense(cents, category: category, now: day ?? now)
            guard let plan = NotedActions.untilPayday(facts: facts, now: Date()) else { return IntentDialogs.noted }
            return "C'est noté. \(UntilPayday.title(plan) { JobPerks.euros($0) }) jusqu'à la paie."
        case .tip(let cents, let day):
            let spot: Date = Tips.spot(day, now: now, calendar: Calendar.current)
            let session: SessionFact? = Tips.session(for: spot, facts: facts, now: now, calendar: Calendar.current)
            var data: TipsData = TipsData.load()
            data.tips.append(Tip(date: session?.end ?? spot, cents: cents, sessionID: session?.id))
            data.save()
            return IntentDialogs.noted
        case .bigDay(let name, let date):
            var data: BigDaysData = BigDaysData.load()
            data.days.append(BigDay(name: name, date: date))
            data.save()
            ModuleStore.turnOn("big_day")
            await ModuleReminderSync.bigDay(facts: facts)
            return IntentDialogs.noted
        case .moment(let moment):
            guard let context = try? IntentStore.sharedContainer().mainContext else { return IntentDialogs.storeUnavailable }
            PlanningActions.add(moment.shifts, message: "", context: context, undo: nil)
            ModuleStore.turnOn(Appointments.moduleID)
            if let fresh = try? FactsBuilder.load(context: context, base: AppSettings().calculationBase) { await ModuleReminderSync.appointments(facts: fresh) }
            return IntentDialogs.noted
        case .plan(let change):
            guard let context = try? IntentStore.sharedContainer().mainContext else { return IntentDialogs.storeUnavailable }
            return PlanningActions.apply(change, context: context, undo: nil) ? IntentDialogs.noted : "Je ne retrouve plus ce créneau."
        case .todo(let todo):
            var data: TodosData = TodosData.load()
            data.items.append(todo)
            data.save()
            ModuleStore.turnOn(Todos.moduleID)
            await TodoReminder.changed(facts: facts)
            return IntentDialogs.noted
        case .grades(let grades):
            NotedActions.add(grades)
            ModuleStore.turnOn(Grades.moduleID)
            guard grades.count == 1, let grade = grades.first else { return IntentDialogs.noted }
            let own: [Grade] = Grades.current(GradesData.load()).filter { $0.subject == grade.subject }
            return Grades.average(own).map { "C'est noté. \(Grades.text($0)) de moyenne en \(grade.subject)." } ?? IntentDialogs.noted
        case .saving(let cents, let name):
            guard let goal = QuickWish.goal(name, in: ArgentSavingsData.load()) else { return "Il me faut d'abord un objectif d'épargne." }
            NotedActions.save(cents, in: goal)
            ModuleStore.turnOn("savings")
            return "C'est noté pour \(goal.name)."
        case .paid(let cents):
            NotedActions.paid(cents, facts: facts)
            ModuleStore.turnOn("pay_date")
            return IntentDialogs.noted
        case .memo(let text):
            guard NotedActions.keep(text, facts: facts) != nil else { return "Il me faut d'abord ton lieu de taf." }
            ModuleStore.turnOn("place_memos")
            return IntentDialogs.noted
        case .debt(let debt):
            NotedActions.run(debt)
            ModuleStore.turnOn(Debts.moduleID)
            return IntentDialogs.noted
        case .balance(let cents):
            NotedActions.balance(cents)
            ModuleStore.turnOn(UntilPayday.moduleID)
            let calendar: Calendar = Calendar.current
            guard let plan = NotedActions.untilPayday(facts: facts, now: now, calendar: calendar) else { return IntentDialogs.noted }
            return "C'est noté. \(UntilPayday.title(plan) { JobPerks.euros($0) }) jusqu'à la paie."
        case .subscription(let own):
            NotedActions.run(own)
            ModuleStore.turnOn(Subscriptions.moduleID)
            await ModuleReminderSync.subscriptions()
            return IntentDialogs.noted
        case .noted(let change):
            guard let context = try? IntentStore.sharedContainer().mainContext else { return IntentDialogs.storeUnavailable }
            await NotedActions.run(change, facts: facts, context: context)
            return "\(change.doneText) : \(change.title(calendar: Calendar.current))."
        case .driving(let lesson):
            var data: DrivingData = DrivingData.load()
            data.lessons.append(lesson)
            data.save()
            ModuleStore.turnOn(Driving.moduleID)
            await ModuleReminderSync.driving(facts: facts)
            return IntentDialogs.noted
        case .flashcard(let front, let back):
            var data: FlashcardData = FlashcardData.load()
            data.cards += Flashcards.added([Flashcards.Pair(front: front, back: back)], subject: data.cards.last?.subject ?? "", to: data.cards, now: now, calendar: Calendar.current)
            data.save()
            return IntentDialogs.noted
        }
    }

    /// Même lieu et même employeur que ton dernier créneau de taf. Deux jobs : celui de ces heures-là d'habitude.
    static func addShifts(_ slots: [DateInterval]) -> String {
        do {
            let context: ModelContext = try IntentStore.sharedContainer().mainContext
            let known: [PlannedShift] = try context.fetch(FetchDescriptor<PlannedShift>(sortBy: [SortDescriptor(\PlannedShift.start, order: .reverse)])).filter { $0.activity == .work }
            let last: PlannedShift? = known.first { $0.placeUID != nil }
            // Jamais de planning rentré : le lieu de ta dernière session de taf.
            let facts: AppFacts? = last != nil ? nil : try? FactsBuilder.load(context: context, base: AppSettings().calculationBase)
            let place: UUID? = last?.placeUID ?? facts?.sessions.last(where: { $0.activity == .work && $0.placeID != nil })?.placeID
            let employer: UUID? = last?.employerUID ?? facts?.contract(on: Date(), placeID: place, calendar: Calendar.current)?.employerID
            let missing: [DateInterval] = slots.filter { (slot: DateInterval) -> Bool in !known.contains { $0.start == slot.start && $0.end == slot.end } }
            let created: [PlannedShift] = missing.map { PlannedShift(start: $0.start, end: $0.end, activity: .work, placeUID: place, employerUID: employer) }
            PlanningJobs.assign(created, context: context)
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
        // « Ajoute du lait » dit ici se note aussi.
        let text: String = try await noted(question) ?? IntentActions.ask(question)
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

/// « Note un truc » : un créneau, un congé, tes vraies heures, un devoir ou des courses. Relu avant d'écrire.
struct AddShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Noter un truc"
    static var description: IntentDescription = IntentDescription("Une phrase suffit : « samedi de 14 h à 18 h », « j'ai fini à 21 h », « malade demain », « ajoute du lait ».")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    // Le nom du paramètre reste : les raccourcis déjà créés l'utilisent.
    @Parameter(title: "Phrase", requestValueDialog: IntentDialog("Je note quoi ?"))
    var line: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String = try await noted(line) ?? IntentActions.ask(line, unread: IntentDialogs.nothingToNote)
        return .result(dialog: "\(text)")
    }
}

extension AppIntent {
    /// Relit, attend ton oui, écrit. Nil : la phrase ne note rien.
    @MainActor
    func noted(_ line: String) async throws -> String? {
        guard let read = IntentActions.read(line) else { return nil }
        let calendar: Calendar = Calendar.current
        if read.note.isKnown(facts: read.facts, calendar: calendar) { return IntentDialogs.alreadyKnown }
        if let question = read.note.question(facts: read.facts, calendar: calendar) {
            try await requestConfirmation(result: .result(dialog: "\(question)"))
        }
        return await IntentActions.write(read.note, line: line, facts: read.facts)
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
                    phrases: ["Note un truc dans \(.applicationName)",
                              "Note dans \(.applicationName)",
                              "Ajoute un créneau dans \(.applicationName)",
                              "Note un créneau dans \(.applicationName)"],
                    shortTitle: "Noter un truc",
                    systemImageName: "square.and.pencil")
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
