import Foundation
import SwiftData
import UserNotifications

/// Le rappel « T'as fini ? » : 45 min après la fin prévue, ou après 10 h sans fin prévue. Retiré dès que la session s'arrête.
enum LateEndReminder {
    /// Même interrupteur que « Tu y es ? ».
    static let moduleID: String = MissedShiftReminder.moduleID
    static let plannedCategory: String = "plt.session.late.planned"
    static let openCategory: String = "plt.session.late.open"
    static let doneActionID: String = "plt.action.late.done"
    static let stillActionID: String = "plt.action.late.still"

    private static let key: String = "fin"
    private static let uidKey: String = "lateSession"
    private static let endKey: String = "lateEnd"
    private static let stillKey: String = "plt.late_end.still"

    static var notificationCategories: [UNNotificationCategory] {
        let done = UNNotificationAction(identifier: doneActionID, title: "Oui, à l'heure prévue", options: [])
        let still = UNNotificationAction(identifier: stillActionID, title: "Encore là", options: [])
        return [UNNotificationCategory(identifier: plannedCategory, actions: [done, still], intentIdentifiers: [], options: []),
                UNNotificationCategory(identifier: openCategory, actions: [still], intentIdentifiers: [], options: [])]
    }

    // MARK: Programmer

    /// App ouverte : le planning et les cours sont déjà lus.
    static func sync(facts: AppFacts, now: Date, calendar: Calendar) async {
        guard ModuleFlag.isEnabled(moduleID), let session = facts.running else { return remove() }
        await schedule(uid: session.id, start: session.start, activity: session.activity,
                       shifts: facts.withClassDays(calendar: calendar).shifts, now: now, calendar: calendar)
    }

    /// Arrivée, départ, démarrage ou arrêt, app ouverte ou non : relu depuis la base.
    static func sessionChanged(context: ModelContext, now: Date = Date(), calendar: Calendar = Calendar.current) {
        guard ModuleFlag.isEnabled(moduleID) else { return }
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.endDate == nil },
                                                 sortBy: [SortDescriptor(\WorkSession.startDate, order: .reverse)])
        guard let session = (try? context.fetch(query))?.first else { return remove() }
        let uid: UUID = session.uid
        let start: Date = session.startDate
        let activity: ActivityType = session.activity
        let from: Date = start.addingTimeInterval(-24 * 3600)
        let to: Date = start.addingTimeInterval(24 * 3600)
        let planned = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.end > from && $0.start < to })
        var facts: AppFacts = AppFacts()
        facts.shifts = ((try? context.fetch(planned)) ?? []).map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID, note: s.note)
        }
        facts.sessions = [SessionFact(id: uid, activity: activity, start: start, end: nil)]
        let shifts: [ShiftFact] = facts.withClassDays(calendar: calendar).shifts
        Task { await schedule(uid: uid, start: start, activity: activity, shifts: shifts, now: now, calendar: calendar) }
    }

    private static func schedule(uid: UUID, start: Date, activity: ActivityType, shifts: [ShiftFact], now: Date, calendar: Calendar) async {
        guard let question = LateEndRules.question(start: start, activity: activity, shifts: shifts, stillThere: stillThere(uid), now: now,
                                                   calendar: calendar, preferences: NotificationPreferencesStore().effective()) else { return }
        var info: [String: String] = [uidKey: uid.uuidString]
        if let end = question.end { info[endKey] = "\(end.timeIntervalSince1970)" }
        let reminder: ModuleReminder = ModuleReminder(key: key, date: question.date, title: LateEndRules.title(activity),
                                                      body: LateEndRules.body(start: start, end: question.end, calendar: calendar),
                                                      category: question.end == nil ? openCategory : plannedCategory, info: info)
        await ModuleReminderScheduler.add(moduleID: moduleID, reminders: [reminder], now: now, calendar: calendar)
    }

    private static func remove() {
        let ids: [String] = [ModuleReminderScheduler.prefix(moduleID) + key]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: Répondre

    static func info(_ content: UNNotificationContent) -> [String: String]? {
        let values: [String: String] = content.userInfo as? [String: String] ?? [:]
        return values[uidKey] == nil ? nil : values
    }

    @MainActor
    static func answer(actionID: String, info: [String: String], context: ModelContext, now: Date = Date()) {
        guard let uid = info[uidKey].flatMap({ UUID(uuidString: $0) }) else { return }
        if actionID == stillActionID {
            UserDefaults.standard.set("\(uid.uuidString)|\(now.timeIntervalSince1970)", forKey: stillKey)
            sessionChanged(context: context, now: now)
            return
        }
        guard actionID == doneActionID, let end = info[endKey].flatMap({ Double($0) }).map({ Date(timeIntervalSince1970: $0) }) else { return }
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == uid })
        // Arrêtée entre-temps : la réponse ne change plus rien.
        guard let session = (try? context.fetch(query))?.first, session.endDate == nil, end > session.startDate,
              (try? SessionService(context: context).stop(session, now: min(end, now))) != nil else { return }
        SessionBreaks.close(sessionUID: uid, at: session.endDate ?? end)
        context.insert(DetectionEvent(kind: .sessionStopped, date: end, placeName: session.place?.name, placeUID: session.place?.uid,
                                      detail: "Fin prévue confirmée depuis le rappel"))
        context.saveOrReport()
    }

    private static func stillThere(_ uid: UUID) -> Date? {
        let parts: [Substring] = (UserDefaults.standard.string(forKey: stillKey) ?? "").split(separator: "|")
        guard parts.count == 2, String(parts[0]) == uid.uuidString else { return nil }
        return Double(parts[1]).map { Date(timeIntervalSince1970: $0) }
    }
}
