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
        await ModuleReminderSync.todos(facts: facts, now: now, calendar: calendar)
    }
}
