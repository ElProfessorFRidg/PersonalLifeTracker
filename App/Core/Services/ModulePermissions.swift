import Foundation
import UserNotifications

/// Allumer une fonction qui sonne ouvre tout de suite la fenêtre d'iOS, au lieu de laisser chercher pourquoi rien ne sonne.
@MainActor
enum ModulePermissions {
    static let reminderIDs: Set<String> = ["morning_brief", "end_of_day_countdown", "departure_checklist", "missing_hours", "badge_reminder",
                                           "vacation_prep", "travel_departure", "short_night", "weekend_preview", "recaps", "holiday_outlook", "parcoursup", "job_hunt", "big_day", "homework", "driving_licence", "appointments", "todos", "subscriptions"]

    /// Y noter une chose, c'est s'en servir : la fonction s'allume, sinon son rappel ne sonnerait jamais.
    static func use(_ id: String) {
        if let live = ModuleStore.live, live.isActive(id) { return }
        ModuleStore.turnOn(id)
        ask(for: id)
    }

    static func ask(for id: String) {
        Task { @MainActor in
            if id == WakeAlarmService.moduleID {
                if await WakeAlarmService.access() == .notAsked { _ = await WakeAlarmService.requestAccess() }
            } else if reminderIDs.contains(id), await NotificationGate.status() == .notDetermined {
                _ = await NotificationGate.repair()
            }
        }
    }
}
