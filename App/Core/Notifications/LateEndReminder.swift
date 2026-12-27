import Foundation
import SwiftData
import UserNotifications

/// Le rappel « T'as fini ? » : 45 min après la fin prévue, sinon 1 h 30 après ta fin habituelle, sinon après 10 h. Retiré dès que la session s'arrête.
enum LateEndReminder {
    /// Même interrupteur que « Tu y es ? ».
    static let moduleID: String = MissedShiftReminder.moduleID
    static let plannedCategory: String = "plt.session.late.planned"
    static let openCategory: String = "plt.session.late.open"
    static let doneActionID: String = "plt.action.late.done"
    static let nowActionID: String = "plt.action.late.now"
    static let stillActionID: String = "plt.action.late.still"

    private static let key: String = "fin"
    private static let uidKey: String = "lateSession"
    private static let endKey: String = "lateEnd"
    private static let stillKey: String = "plt.late_end.still"

    static var notificationCategories: [UNNotificationCategory] {
        let done = UNNotificationAction(identifier: doneActionID, title: "Oui, à l'heure prévue", options: [])
        let now = UNNotificationAction(identifier: nowActionID, title: "Oui, à l'instant", options: [])
        let still = UNNotificationAction(identifier: stillActionID, title: "Encore là", options: [])
        return [UNNotificationCategory(identifier: plannedCategory, actions: [done, still], intentIdentifiers: [], options: []),
                UNNotificationCategory(identifier: openCategory, actions: [now, still], intentIdentifiers: [], options: [])]
    }

    // MARK: Programmer

    /// App ouverte : le planning et les cours sont déjà lus.
    static func sync(facts: AppFacts, now: Date, calendar: Calendar) async {
        guard ModuleFlag.isEnabled(moduleID), let session = facts.running else { return remove() }
        await schedule(session, facts: facts.withClassDays(calendar: calendar), now: now, calendar: calendar)
    }

    /// Arrivée, départ, démarrage ou arrêt, app ouverte ou non : relu depuis la base.
    static func sessionChanged(context: ModelContext, now: Date = Date(), calendar: Calendar = Calendar.current) {
        guard ModuleFlag.isEnabled(moduleID) else { return }
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.endDate == nil },
                                                 sortBy: [SortDescriptor(\WorkSession.startDate, order: .reverse)])
        guard let session = (try? context.fetch(query))?.first else { return remove() }
        let uid: UUID = session.uid
        let start: Date = session.startDate
        let place: UUID? = session.place?.uid
        let from: Date = start.addingTimeInterval(-24 * 3600)
        let to: Date = start.addingTimeInterval(24 * 3600)
        let planned = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.end > from && $0.start < to })
        var facts: AppFacts = AppFacts()
        facts.shifts = ((try? context.fetch(planned)) ?? []).map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID, note: s.note)
        }
        var running: SessionFact = SessionFact(id: uid, activity: session.activity, start: start, end: nil)
        running.placeID = place
        // Deux mois et demi de passages au même endroit : assez pour connaître ta fin habituelle.
        let oldest: Date = start.addingTimeInterval(-75 * 24 * 3600)
        let past = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > oldest && $0.startDate < start },
                                                sortBy: [SortDescriptor(\WorkSession.startDate)])
        let visits: [WorkSession] = ((try? context.fetch(past)) ?? []).filter { $0.endDate != nil && $0.place?.uid == place }
        facts.sessions = visits.map { (s: WorkSession) -> SessionFact in
            var fact: SessionFact = SessionFact(id: s.uid, activity: s.activity, start: s.startDate, end: s.endDate)
            fact.placeID = place
            return fact
        }
        facts.sessions.append(running)
        let known: AppFacts = facts.withClassDays(calendar: calendar)
        let current: SessionFact = running
        Task { await schedule(current, facts: known, now: now, calendar: calendar) }
    }

    private static func schedule(_ session: SessionFact, facts: AppFacts, now: Date, calendar: Calendar) async {
        let expected: QuoExpectedEnd? = QuoCountdownRules.expectedEnd(for: session, facts: facts, calendar: calendar, now: now)
        let usual: Date? = expected.flatMap { $0.isPlanned ? nil : $0.date }
        guard let question = LateEndRules.question(start: session.start, activity: session.activity, shifts: facts.shifts, usual: usual,
                                                   stillThere: stillThere(session.id), now: now, calendar: calendar,
                                                   preferences: NotificationPreferencesStore().effective()) else { return }
        var info: [String: String] = [uidKey: session.id.uuidString]
        if let end = question.end { info[endKey] = "\(end.timeIntervalSince1970)" }
        let reminder: ModuleReminder = ModuleReminder(key: key, date: question.date, title: LateEndRules.title(session.activity),
                                                      body: LateEndRules.body(start: session.start, end: question.end, calendar: calendar),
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
        let planned: Date? = info[endKey].flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
        guard let end = actionID == nowActionID ? now : (actionID == doneActionID ? planned : nil) else { return }
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == uid })
        // Arrêtée entre-temps : la réponse ne change plus rien.
        guard let session = (try? context.fetch(query))?.first, session.endDate == nil, end > session.startDate,
              (try? SessionService(context: context).stop(session, now: min(end, now))) != nil else { return }
        SessionBreaks.close(sessionUID: uid, at: session.endDate ?? end)
        context.insert(DetectionEvent(kind: .sessionStopped, date: end, placeName: session.place?.name, placeUID: session.place?.uid,
                                      detail: actionID == nowActionID ? "Fin donnée depuis le rappel" : "Fin prévue confirmée depuis le rappel"))
        // Tu viens de répondre : l'Accueil ne redemande pas la même chose, sauf une heure encore floue.
        if !session.isConfirmed && session.activity != .unknown && !session.hasUnresolvedDoubt {
            session.isConfirmed = true
            HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
        }
        context.saveOrReport()
    }

    private static func stillThere(_ uid: UUID) -> Date? {
        let parts: [Substring] = (UserDefaults.standard.string(forKey: stillKey) ?? "").split(separator: "|")
        guard parts.count == 2, String(parts[0]) == uid.uuidString else { return nil }
        return Double(parts[1]).map { Date(timeIntervalSince1970: $0) }
    }
}
