import Foundation
import UserNotifications

/// Rappel de module en attente, vu par les règles.
struct PendingReminder: Equatable {
    let id: String
    let date: Date

    /// Identifiant du module, lu dans "plt.module.<id>.<clé>". nil pour une notification qui n'est pas un rappel de module.
    var type: String? {
        let start: String = "plt.module."
        guard id.hasPrefix(start) else { return nil }
        let rest: Substring = id.dropFirst(start.count)
        guard let dot = rest.firstIndex(of: "."), dot != rest.startIndex else { return nil }
        return String(rest[rest.startIndex..<dot])
    }

    /// Fonction à ouvrir quand on touche le rappel. « Tu y es ? » se répond sur l'Accueil.
    static func screen(for identifier: String) -> String? {
        let type: String? = PendingReminder(id: identifier, date: Date()).type
        return type == "missing_hours" ? nil : type
    }
}

/// Coordinateur (section 123) : passe après les modules et retire les rappels que l'utilisateur ne veut pas.
enum NotificationCoordinator {
    /// Lancés exprès par l'utilisateur, ou annonce de la reprise : jamais retirés.
    static let untouchable: Set<String> = ["focus", "vacation_mode", "wake_alarm"]

    /// Pur : identifiants à retirer (type coupé, heure silencieuse ou vacances).
    static func toRemove(_ pending: [PendingReminder], preferences: NotificationPreferences, pause: VacationPause?,
                         calendar: Calendar) -> [String] {
        return pending.sorted(by: { $0.date < $1.date }).filter { (r: PendingReminder) -> Bool in
            guard let type = r.type, !untouchable.contains(type) else { return false }
            return !preferences.allows(type)
                || (pause?.contains(r.date) ?? false)
                || DetectionNotificationRules.isQuietHour(r.date, calendar: calendar, preferences: preferences)
        }.map { $0.id }
    }

    /// Rappels datés (déclencheur calendrier). Les minuteurs n'y sont pas : iOS ne redonne pas leur vraie date.
    private static func pendingReminders(_ center: UNUserNotificationCenter) async -> [PendingReminder] {
        let requests: [UNNotificationRequest] = await center.pendingNotificationRequests()
        var found: [PendingReminder] = []
        for r in requests {
            var date: Date? = nil
            if let t = r.trigger as? UNCalendarNotificationTrigger { date = t.nextTriggerDate() }
            if let date = date { found.append(PendingReminder(id: r.identifier, date: date)) }
        }
        return found
    }

    /// À appeler après la reprogrammation des modules : à l'Accueil, au passage en arrière-plan et après un réglage.
    static func sweep(calendar: Calendar = Calendar.current, defaults: UserDefaults = UserDefaults.standard) async {
        let center: UNUserNotificationCenter = UNUserNotificationCenter.current()
        let removed: [String] = toRemove(await pendingReminders(center), preferences: NotificationPreferencesStore(defaults: defaults).effective(),
                                         pause: VacationPauseStore(defaults: defaults).activePause(), calendar: calendar)
        center.removePendingNotificationRequests(withIdentifiers: removed)
    }

    /// L'utilisateur a répondu dans l'app : la notification de cette session n'a plus de raison d'être affichée.
    static func sessionAnswered(_ uid: UUID, defaults: UserDefaults = UserDefaults.standard) {
        let ids: [String] = ["plt.arrival.\(uid.uuidString)", "plt.departure.\(uid.uuidString)"]
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Rappel qui passe outre les heures silencieuses de `ModuleReminderScheduler` (minuteur lancé exprès, reprise après les vacances).
    static func scheduleExact(moduleID: String, key: String, at date: Date, title: String, body: String) async {
        let center: UNUserNotificationCenter = UNUserNotificationCenter.current()
        let id: String = ModuleReminderScheduler.prefix(moduleID) + key
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let delay: TimeInterval = date.timeIntervalSinceNow
        guard delay > 1 else { return }
        let content: UNMutableNotificationContent = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = UNNotificationSound.default
        let trigger: UNTimeIntervalNotificationTrigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel(moduleID: String, key: String) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [ModuleReminderScheduler.prefix(moduleID) + key])
    }
}
