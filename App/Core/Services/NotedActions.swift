import Foundation
import SwiftData

/// Ce qui était noté quand la phrase a été tapée : la carte reste là après le toucher, avec sa coche.
@MainActor
final class NotedHold {
    private var query: String? = nil
    private var kept: NotedThings = NotedThings()

    func things(for query: String) -> NotedThings {
        if self.query != query {
            self.query = query
            kept = NotedActions.things(for: query)
        }
        return kept
    }
}

/// Coche ou enlève ce qu'une phrase a retrouvé. Le même chemin pour la recherche, « Demande-moi » et Siri.
@MainActor
enum NotedActions {
    /// `line` : les cours ne sont lus que si la phrase peut en annuler un.
    static func things(for line: String) -> NotedThings {
        let said: String = ModuleCatalog.normalize(line)
        let mayCancel: Bool = PlanChange.isCancel(line) || ["pas", "absent", "malade"].contains { said.contains($0) }
        return NotedThings(todos: TodosData.load().items, homework: HomeworkData.load().items, bigDays: BigDaysData.load().days, lessons: DrivingData.load().lessons, debts: DebtsData.load(), subscriptions: SubscriptionsData.load(), classes: mayCancel ? comingClasses() : [], resolutions: ResolutionsData.load().items, groceries: said.contains("achete") || said.contains("pris") || said.contains("trouve") || said.contains("courses") ? GroceryData.load().items : [])
    }

    /// Les cours des deux semaines à venir, vacances et fériés retirés.
    private static func comingClasses(now: Date = Date(), calendar: Calendar = Calendar.current) -> [CourseOccurrence] {
        let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
        let timetable: SchoolTimetable = SchoolTimetableStore.shared.timetable
        guard active.contains("school_timetable"), !timetable.courses.isEmpty else { return [] }
        return SchoolTimetableRules.occurrences(timetable, from: now, days: 14, isOff: EcoleClasses.offTest(snapshot: EcoleSnapshotLoader.load(), active: active, calendar: calendar), calendar: calendar)
            .filter { !$0.isCancelled }
    }

    /// La pause de la session en cours. Rend la raison d'un refus, nil si c'est fait.
    static func pause(isOver: Bool, context: ModelContext, undo: UndoCenter?) -> String? {
        guard let running = (try? SessionService(context: context).runningSession()) ?? nil else { return "Aucune session en cours." }
        if isOver { return SessionBreaks.stop(running, undo: undo) }
        ModuleStore.turnOn("breaks")
        return SessionBreaks.start(running, undo: undo)
    }

    /// Ces cours n'ont pas lieu : l'emploi du temps le retient, et leurs créneaux déjà au planning partent. Rend de quoi revenir en arrière.
    private static func skip(_ classes: [CourseOccurrence], context: ModelContext, calendar: Calendar) -> (() -> Void) {
        let keys: [String] = classes.map { SchoolTimetableRules.cancelKey(courseID: $0.courseID, day: $0.start, calendar: calendar) }
        let store: SchoolTimetableStore = SchoolTimetableStore.shared
        store.update { (t: inout SchoolTimetable) in t.cancelled.append(contentsOf: keys.filter { !t.cancelled.contains($0) }) }
        let planned: [PlannedShift] = ((try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []).filter { $0.sourceRaw == "timetable" }
        var removed: [CourseOccurrence] = []
        for one in classes {
            for shift in planned where shift.start == one.start && shift.end == one.end && shift.note == one.subject {
                context.delete(shift)
                removed.append(one)
            }
        }
        if !removed.isEmpty { context.saveOrReport() }
        return {
            store.update { (t: inout SchoolTimetable) in t.cancelled.removeAll { keys.contains($0) } }
            for one in removed {
                context.insert(PlannedShift(start: one.start, end: one.end, activity: .education, placeUID: one.placeUID, source: "timetable", note: one.subject))
            }
            if !removed.isEmpty { context.saveOrReport() }
        }
    }

    /// Une note de plus, ou plusieurs, dans le trimestre en cours.
    static func add(_ grades: [Grade]) {
        var data: GradesData = GradesData.load()
        for grade in grades {
            var next: Grade = grade
            next.term = data.term
            data.items.append(next)
        }
        data.save()
    }

    /// Rend de quoi revenir en arrière.
    @discardableResult
    static func run(_ wish: DebtWish) -> (() -> Void) {
        let before: DebtsData = DebtsData.load()
        Debts.applied(wish, to: before, now: Date()).save()
        return { before.save() }
    }

    /// Rend de quoi revenir en arrière.
    @discardableResult
    static func run(_ wish: SubscriptionWish) -> (() -> Void) {
        let before: SubscriptionsData = SubscriptionsData.load()
        Subscriptions.applied(wish, to: before, now: Date()).save()
        return { before.save() }
    }

    /// Ton solde du moment. Rend de quoi revenir en arrière.
    @discardableResult
    static func balance(_ cents: Int, now: Date = Date()) -> (() -> Void) {
        let before: UntilPaydayData = UntilPaydayData.load()
        var next: UntilPaydayData = before
        next.cents = cents
        next.at = now
        next.save()
        return { before.save() }
    }

    /// Un frais. Rend de quoi l'enlever.
    @discardableResult
    static func expense(_ cents: Int, category: String, now: Date = Date()) -> (() -> Void) {
        let store: JSONFileStore<ArgentExpensesData> = ArgentStore.file("expenses")
        let one: ArgentExpense = ArgentExpense(date: now, cents: cents, category: category)
        var data: ArgentExpensesData = ArgentExpensesData.load()
        data.expenses.append(one)
        // « Loyer 420 € » : la catégorie arrive avec son premier frais.
        if !data.categories.contains(category) { data.categories.append(category) }
        store.save(data)
        return {
            var after: ArgentExpensesData = ArgentExpensesData.load()
            after.expenses.removeAll { $0.id == one.id }
            store.save(after)
        }
    }

    /// Le jour de paie de l'employeur du moment.
    nonisolated static func paydayRule(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) -> ArgentPayDayRule? {
        let rules: [String: ArgentPayDayRule] = ArgentPayDateData.load().rules
        return rules.isEmpty ? nil : rules[ArgentJob.from(facts: facts, now: now, calendar: calendar).employerKey]
    }

    /// Nil sans solde, ou sans jour de paie.
    nonisolated static func untilPayday(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) -> UntilPayday.Plan? {
        let data: UntilPaydayData = UntilPaydayData.load()
        guard data.cents != nil, let rule = paydayRule(facts: facts, now: now, calendar: calendar) else { return nil }
        return UntilPayday.plan(data, rule: rule, subscriptions: SubscriptionsData.load(), expenses: ArgentExpensesData.load().expenses, now: now, calendar: calendar)
    }

    /// Négatif : on le reprend.
    static func save(_ cents: Int, in goal: ArgentGoal) {
        var data: ArgentSavingsData = ArgentSavingsData.load()
        guard let index = data.goals.firstIndex(where: { $0.id == goal.id }) else { return }
        data.goals[index].savedCents = max(0, data.goals[index].savedCents + cents)
        let file: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
        file.save(data)
    }

    /// La paie reçue, sur le mois qu'elle règle. Rend de quoi revenir en arrière.
    @discardableResult
    static func paid(_ cents: Int, facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) -> (() -> Void) {
        let file: JSONFileStore<ArgentPayDateData> = ArgentStore.file("pay_date")
        let employer: String = ArgentJob.from(facts: facts, now: now, calendar: calendar).employerKey
        var data: ArgentPayDateData = ArgentPayDateData.load()
        let key: String = employer + "|" + ArgentPeriod.key(JobSaying.paidMonth(rule: data.rules[employer], now: now, calendar: calendar), calendar: calendar)
        let before: Int? = data.received[key]
        data.received[key] = cents
        file.save(data)
        return {
            var fresh: ArgentPayDateData = ArgentPayDateData.load()
            fresh.received[key] = before
            file.save(fresh)
        }
    }

    /// Un mémo au lieu de taf. Nil : aucun lieu de taf.
    static func keep(_ text: String, facts: AppFacts) -> (() -> Void)? {
        guard let place = JobSaying.memoPlace(facts) else { return nil }
        let memo: BLMemo = BLMemo(placeID: place, text: text)
        BLMemosView.store.save(BLMemosView.store.load(defaultValue: []) + [memo])
        return { BLMemosView.store.save(BLMemosView.store.load(defaultValue: []).filter { $0.id != memo.id }) }
    }

    static func gradeSubjects() -> [String] { return Grades.subjects(GradesData.load().items).map { $0.name } }

    /// Rend de quoi revenir en arrière.
    @discardableResult
    static func run(_ change: NotedChange, facts: AppFacts, context: ModelContext, now: Date = Date(), calendar: Calendar = Calendar.current) async -> (() -> Void) {
        switch change {
        case .done(let todo):
            let before: TodosData = TodosData.load()
            return await todos(Todos.finish(todo.id, in: before, now: now, calendar: calendar), before: before, facts: facts)
        case .dropTodo(let todo):
            let before: TodosData = TodosData.load()
            var data: TodosData = before
            data.items.removeAll { $0.id == todo.id }
            return await todos(data, before: before, facts: facts)
        case .doneHomework(let homework):
            let before: HomeworkData = HomeworkData.load()
            var data: HomeworkData = before
            for index in data.items.indices where data.items[index].id == homework.id { data.items[index].doneAt = now }
            data.save()
            await ModuleReminderSync.homework(facts: facts)
            return {
                before.save()
                Task { await ModuleReminderSync.homework(facts: facts) }
            }
        case .moveHomework(let homework, let day):
            let before: HomeworkData = HomeworkData.load()
            var data: HomeworkData = before
            for index in data.items.indices where data.items[index].id == homework.id { data.items[index].due = day }
            data.save()
            await ModuleReminderSync.homework(facts: facts)
            return {
                before.save()
                Task { await ModuleReminderSync.homework(facts: facts) }
            }
        case .took(let items):
            let before: GroceryData = GroceryData.load()
            var data: GroceryData = before
            let ids: Set<String> = Set(items.map { $0.id })
            for index in data.items.indices where ids.contains(data.items[index].id) { data.items[index].isTaken = true }
            data.save()
            return { before.save() }
        case .dropBigDay(let day):
            let before: BigDaysData = BigDaysData.load()
            var data: BigDaysData = before
            data.days.removeAll { $0.id == day.id }
            data.save()
            LiveActivityService.shared?.sync()
            await ModuleReminderSync.bigDay(facts: facts)
            return {
                before.save()
                LiveActivityService.shared?.sync()
                Task { await ModuleReminderSync.bigDay(facts: facts) }
            }
        case .code(let code):
            let before: TillCodesData = TillCodesData.load()
            TillCodes.added([code], to: before).save()
            ModuleStore.turnOn(TillCodes.moduleID)
            return { before.save() }
        case .resolution(let one):
            let before: ResolutionsData = ResolutionsData.load()
            Resolutions.added(one, to: before).save()
            ModuleStore.turnOn(Resolutions.moduleID)
            return { before.save() }
        case .tick(let one):
            let before: ResolutionsData = ResolutionsData.load()
            Resolutions.marked(one.id, now: Date(), in: before).save()
            return { before.save() }
        case .skipClasses(let classes):
            return skip(classes, context: context, calendar: calendar)
        case .dropLesson(let lesson):
            let before: DrivingData = DrivingData.load()
            var data: DrivingData = before
            data.lessons.removeAll { $0.id == lesson.id }
            data.save()
            await ModuleReminderSync.driving(facts: facts)
            return {
                before.save()
                Task { await ModuleReminderSync.driving(facts: facts) }
            }
        }
    }

    private static func todos(_ data: TodosData, before: TodosData, facts: AppFacts) async -> (() -> Void) {
        data.save()
        await TodoReminder.changed(facts: facts)
        return {
            before.save()
            Task { await TodoReminder.changed(facts: facts) }
        }
    }
}
