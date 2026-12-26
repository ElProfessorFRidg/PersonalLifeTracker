import Foundation
import UserNotifications

/// Rappel local à une date précise.
struct ModuleReminder: Equatable {
    let key: String
    let date: Date
    let title: String
    let body: String
    /// Boutons de réponse, aucun par défaut.
    var category: String? = nil
    var info: [String: String] = [:]
    /// L'heure vient de toi : elle sonne même pendant les heures calmes.
    var isAsked: Bool { return key.hasPrefix(Todos.askedKey) }
}

/// Programme les rappels d'un module. `moduleID` sert de préfixe : reprogrammer remplace tous ses anciens rappels.
enum ModuleReminderScheduler {
    static func prefix(_ moduleID: String) -> String { return "plt.module.\(moduleID)." }

    /// Pur : garde les dates futures, hors heures silencieuses, au plus `limit` (iOS n'accepte que 64 rappels en attente au total).
    /// `isAwake` : le rappel accompagne un créneau, il sonne aussi pendant ces heures.
    static func usable(_ reminders: [ModuleReminder], now: Date, calendar: Calendar, limit: Int = 5,
                       preferences: NotificationPreferences = .standard, isAwake: Bool = false) -> [ModuleReminder] {
        let kept: [ModuleReminder] = reminders
            .filter { $0.date > now && ($0.isAsked || isAwake || !DetectionNotificationRules.isQuietHour($0.date, calendar: calendar, preferences: preferences)) }
            .sorted { $0.date < $1.date }
        return Array(kept.prefix(limit))
    }

    /// Pur : identifiants des rappels en attente dont la fonction est coupée.
    static func identifiersToRemove(_ pending: [String], isEnabled: (String) -> Bool) -> [String] {
        return pending.filter { (id: String) -> Bool in
            guard id.hasPrefix("plt.module.") else { return false }
            let parts: [Substring] = id.dropFirst("plt.module.".count).split(separator: ".", maxSplits: 1)
            guard let moduleID = parts.first else { return false }
            return !isEnabled(String(moduleID))
        }
    }

    static func removeDisabled() async {
        let center: UNUserNotificationCenter = UNUserNotificationCenter.current()
        let pending: [String] = await center.pendingNotificationRequests().map { $0.identifier }
        center.removePendingNotificationRequests(withIdentifiers: identifiersToRemove(pending, isEnabled: { ModuleFlag.isEnabled($0) }))
    }

    static func replace(moduleID: String, with reminders: [ModuleReminder], now: Date = Date(), calendar: Calendar = Calendar.current) async {
        let center: UNUserNotificationCenter = UNUserNotificationCenter.current()
        let start: String = prefix(moduleID)
        let pending: [UNNotificationRequest] = await center.pendingNotificationRequests()
        let old: [String] = pending.map { $0.identifier }.filter { $0.hasPrefix(start) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        await add(moduleID: moduleID, reminders: reminders, now: now, calendar: calendar)
    }

    /// Ajoute sans toucher aux autres rappels du module. Même clé : l'ancien est remplacé.
    static func add(moduleID: String, reminders: [ModuleReminder], now: Date, calendar: Calendar) async {
        let center: UNUserNotificationCenter = UNUserNotificationCenter.current()
        let start: String = prefix(moduleID)
        // Une fonction coupée ne rappelle plus rien.
        guard ModuleFlag.isEnabled(moduleID) else { return }
        let settings: UNNotificationSettings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let wanted: [ModuleReminder] = usable(reminders, now: now, calendar: calendar, preferences: NotificationPreferencesStore().effective(),
                                              isAwake: NotificationCoordinator.whileAwake.contains(moduleID))
        if wanted.isEmpty { return }
        // Même clé : l'ancien est remplacé, il ne prend pas de place en plus.
        let own: Set<String> = Set(wanted.map { start + $0.key })
        let others: [(id: String, date: Date?)] = await center.pendingNotificationRequests().filter { !own.contains($0.identifier) }
            .map { (one: UNNotificationRequest) -> (id: String, date: Date?) in (one.identifier, (one.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()) }
        let plan: (added: [ModuleReminder], evicted: [String]) = ReminderRoom.fitting(wanted, pending: others)
        if !plan.evicted.isEmpty { center.removePendingNotificationRequests(withIdentifiers: plan.evicted) }
        for r in plan.added {
            let content: UNMutableNotificationContent = UNMutableNotificationContent()
            content.title = r.title
            content.body = r.body
            content.sound = UNNotificationSound.default
            if let category = r.category { content.categoryIdentifier = category }
            content.userInfo = r.info
            let comps: DateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: r.date)
            let trigger: UNCalendarNotificationTrigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: start + r.key, content: content, trigger: trigger))
        }
    }
}
