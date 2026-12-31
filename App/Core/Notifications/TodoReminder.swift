import Foundation
import UserNotifications

/// Les réponses du rappel « À faire », sans ouvrir l'app.
@MainActor
enum TodoReminder {
    nonisolated static let key: String = "todoID"

    nonisolated static var notificationCategory: UNNotificationCategory {
        let done = UNNotificationAction(identifier: Todos.doneActionID, title: "C'est fait", options: [])
        let hour = UNNotificationAction(identifier: Todos.hourActionID, title: "Dans 1 h", options: [])
        let later = UNNotificationAction(identifier: Todos.laterActionID, title: "Demain", options: [])
        return UNNotificationCategory(identifier: Todos.category, actions: [done, hour, later], intentIdentifiers: [], options: [])
    }

    static func answer(actionID: String, id: String, facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        let before: TodosData = TodosData.load()
        let after: TodosData = Todos.answered(actionID, id: id, in: before, now: now, calendar: calendar)
        if after == before { return }
        after.save()
        await changed(facts: facts, now: now, calendar: calendar)
    }

    /// La coche du widget.
    static func check(id: String) async {
        guard let container = try? IntentStore.sharedContainer(), let facts = try? FactsBuilder.load(context: container.mainContext, base: AppSettings().calculationBase) else { return }
        await answer(actionID: Todos.doneActionID, id: id, facts: facts)
    }

    /// La liste a changé : rappels et widget suivent.
    static func changed(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        LiveActivityService.shared?.sync()
        await ModuleReminderSync.todos(facts: facts, now: now, calendar: calendar)
    }
}
