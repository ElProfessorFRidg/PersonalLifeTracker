import Foundation

/// Ce qui était noté quand la phrase a été tapée : la carte reste là après le toucher, avec sa coche.
@MainActor
final class NotedHold {
    private var query: String? = nil
    private var kept: NotedThings = NotedThings()

    func things(for query: String) -> NotedThings {
        if self.query != query {
            self.query = query
            kept = NotedActions.things()
        }
        return kept
    }
}

/// Coche ou enlève ce qu'une phrase a retrouvé. Le même chemin pour la recherche, « Demande-moi » et Siri.
@MainActor
enum NotedActions {
    static func things() -> NotedThings {
        return NotedThings(todos: TodosData.load().items, homework: HomeworkData.load().items, bigDays: BigDaysData.load().days, lessons: DrivingData.load().lessons, debts: DebtsData.load())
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

    /// Négatif : on le reprend.
    static func save(_ cents: Int, in goal: ArgentGoal) {
        var data: ArgentSavingsData = ArgentSavingsData.load()
        guard let index = data.goals.firstIndex(where: { $0.id == goal.id }) else { return }
        data.goals[index].savedCents = max(0, data.goals[index].savedCents + cents)
        let file: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
        file.save(data)
    }

    static func gradeSubjects() -> [String] { return Grades.subjects(GradesData.load().items).map { $0.name } }

    /// Rend de quoi revenir en arrière.
    @discardableResult
    static func run(_ change: NotedChange, facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async -> (() -> Void) {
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
