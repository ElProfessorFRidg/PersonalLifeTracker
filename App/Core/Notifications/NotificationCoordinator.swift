import Foundation
import UserNotifications

/// Rappel de module en attente, vu par les règles.
struct PendingReminder: Codable, Equatable {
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
    static let lastPendingKey: String = "plt.notifications.lastPending"
    /// Lancés exprès par l'utilisateur, ou annonce de la reprise : jamais retirés.
    static let untouchable: Set<String> = ["focus", "vacation_mode", "wake_alarm"]

    /// Pur : identifiants à retirer (type coupé, heure silencieuse, vacances, ou au-delà du maximum du jour, les premiers du jour gardés).
    static func toRemove(_ pending: [PendingReminder], preferences: NotificationPreferences, pause: VacationPause?,
                         calendar: Calendar) -> [String] {
        var removed: [String] = []
        var perDay: [Date: Int] = [:]
        for r in pending.sorted(by: { $0.date < $1.date }) {
            guard let type = r.type, !untouchable.contains(type) else { continue }
            let day: Date = calendar.startOfDay(for: r.date)
            let count: Int = perDay[day] ?? 0
            let blocked: Bool = !preferences.allows(type)
                || (pause?.contains(r.date) ?? false)
                || DetectionNotificationRules.isQuietHour(r.date, calendar: calendar, preferences: preferences)
                || count >= preferences.maxPerDay
            if blocked {
                removed.append(r.id)
            } else {
                perDay[day] = count + 1
            }
        }
        return removed
    }

    /// Pur : rappels qui étaient en attente au dernier passage et dont l'heure est passée depuis.
    static func fired(previous: [PendingReminder], now: Date) -> [PendingReminder] {
        return previous.filter { $0.type != nil && $0.date <= now }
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
    static func sweep(now: Date = Date(), calendar: Calendar = Calendar.current, defaults: UserDefaults = UserDefaults.standard) async {
        let history: NotificationHistoryStore = NotificationHistoryStore(defaults: defaults)
        if let data = defaults.data(forKey: lastPendingKey),
           let previous = try? JSONDecoder().decode([PendingReminder].self, from: data) {
            for r in fired(previous: previous, now: now) {
                // Une réponse a pu être notée avant ce passage : ne pas l'écraser.
                let known: Bool = history.traces.contains(where: { $0.id == r.id && abs($0.date.timeIntervalSince(r.date)) < 600 })
                if !known, let type = r.type { history.record(id: r.id, type: type, date: r.date) }
            }
        }
        let center: UNUserNotificationCenter = UNUserNotificationCenter.current()
        let pending: [PendingReminder] = await pendingReminders(center)
        let removed: [String] = toRemove(pending, preferences: NotificationPreferencesStore(defaults: defaults).effective(),
                                         pause: VacationPauseStore(defaults: defaults).activePause(), calendar: calendar)
        center.removePendingNotificationRequests(withIdentifiers: removed)
        let kept: [PendingReminder] = pending.filter { !removed.contains($0.id) }
        if let data = try? JSONEncoder().encode(kept) { defaults.set(data, forKey: lastPendingKey) }
    }

    /// L'utilisateur a répondu dans l'app : la notification de cette session n'a plus de raison d'être affichée.
    static func sessionAnswered(_ uid: UUID, defaults: UserDefaults = UserDefaults.standard) {
        let ids: [String] = ["plt.arrival.\(uid.uuidString)", "plt.departure.\(uid.uuidString)"]
        let history: NotificationHistoryStore = NotificationHistoryStore(defaults: defaults)
        for id in ids { history.markAnswered(id: id) }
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
