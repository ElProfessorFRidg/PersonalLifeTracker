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

    /// Une heure que tu as choisie toi-même.
    var isAsked: Bool { return id.contains(".\(Todos.askedKey)") }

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

    /// Collés à un créneau ou à une session : tu es forcément debout. « Pars maintenant » à 4 h 40, la fin de pause, le quota ou la fin de service à 23 h 15
    /// sonnent même pendant les heures calmes.
    static let whileAwake: Set<String> = ["travel_departure", "breaks", "end_of_day_countdown", "departure_checklist", "badge_reminder", "contract_hours"]

    /// Pur : identifiants à retirer (type coupé, heure silencieuse ou vacances).
    static func toRemove(_ pending: [PendingReminder], preferences: NotificationPreferences, pause: VacationPause?,
                         calendar: Calendar) -> [String] {
        return pending.sorted(by: { $0.date < $1.date }).filter { (r: PendingReminder) -> Bool in
            guard let type = r.type, !untouchable.contains(type) else { return false }
            return !preferences.allows(type)
                || (pause?.contains(r.date) ?? false)
                || (!r.isAsked && !whileAwake.contains(type) && DetectionNotificationRules.isQuietHour(r.date, calendar: calendar, preferences: preferences))
        }.map { $0.id }
    }

    /// Le même rappel, à la même heure, sans son ni écran allumé.
    private static func hush(_ center: UNUserNotificationCenter, except removed: Set<String>, calendar: Calendar) async {
        let kept: [CalmReminders.Item] = await pendingReminders(center).compactMap { (r: PendingReminder) -> CalmReminders.Item? in
            // iOS retire en différé : un rappel qu'on vient d'enlever ne doit pas revenir.
            guard let type = r.type, !removed.contains(r.id) else { return nil }
            return CalmReminders.Item(id: r.id, type: type, date: r.date)
        }
        let quiet: Set<String> = Set(CalmReminders.toHush(kept, calendar: calendar))
        if quiet.isEmpty { return }
        for request in await center.pendingNotificationRequests() where quiet.contains(request.identifier) && request.content.sound != nil {
            guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { continue }
            content.sound = nil
            content.interruptionLevel = .passive
            try? await center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: request.trigger))
        }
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
        await hush(center, except: Set(removed), calendar: calendar)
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
