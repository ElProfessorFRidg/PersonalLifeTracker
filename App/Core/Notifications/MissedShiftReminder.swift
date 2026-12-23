import Foundation
import SwiftData
import UserNotifications

/// Le rappel « Tu y es ? » : programmé 20 min après chaque début prévu, retiré dès qu'une session démarre.
enum MissedShiftReminder {
    static let moduleID: String = "missing_hours"
    static let category: String = "plt.shift.missed"
    static let yesActionID: String = "plt.action.shift.yes"
    static let noActionID: String = "plt.action.shift.no"
    static let shiftKey: String = "shiftUID"

    static var notificationCategory: UNNotificationCategory {
        let yes = UNNotificationAction(identifier: yesActionID, title: "Oui, depuis le début", options: [])
        let no = UNNotificationAction(identifier: noActionID, title: "Non", options: [])
        return UNNotificationCategory(identifier: category, actions: [yes, no], intentIdentifiers: [], options: [])
    }

    private static func key(_ start: Date) -> String { return "\(Int(start.timeIntervalSince1970))" }

    static func sync(facts: AppFacts, now: Date, calendar: Calendar) async {
        let tracksClasses: Bool = facts.places.contains(where: { $0.type == .cours })
        let list: [MissedShift] = MissedShiftRules.pending(shifts: facts.shifts, sessions: facts.sessions, leaves: facts.leaves,
                                                           tracksClasses: tracksClasses, now: now, calendar: calendar)
        await ModuleReminderScheduler.replace(moduleID: moduleID, with: list.map { reminder($0, calendar: calendar) }, now: now, calendar: calendar)
    }

    private static func reminder(_ missed: MissedShift, calendar: Calendar) -> ModuleReminder {
        return ModuleReminder(key: key(missed.shift.start), date: missed.date, title: MissedShiftRules.title(missed.shift.activity),
                              body: MissedShiftRules.body(missed.shift, calendar: calendar), category: category,
                              info: [shiftKey: missed.shift.id.uuidString])
    }

    /// Une session démarre, app ouverte ou non : les créneaux qu'elle couvre n'ont plus de question.
    static func sessionStarted(at start: Date, context: ModelContext) {
        let from: Date = start.addingTimeInterval(-MissedShiftRules.runningCover)
        let to: Date = start.addingTimeInterval(MissedShiftRules.runningCover)
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start > from && $0.start < to })
        let ids: [String] = ((try? context.fetch(query)) ?? []).map { ModuleReminderScheduler.prefix(moduleID) + key($0.start) }
        if ids.isEmpty { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Une session s'arrête, app ouverte ou non : le créneau suivant de la journée retrouve sa question.
    static func sessionStopped(at end: Date, activity: ActivityType, context: ModelContext, calendar: Calendar = Calendar.current) {
        let from: Date = calendar.startOfDay(for: end)
        let to: Date = end.addingTimeInterval(MissedShiftRules.runningCover)
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start >= from && $0.start < to })
        let shifts: [ShiftFact] = ((try? context.fetch(query)) ?? []).map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID)
        }
        // Le créneau que la session vient de couvrir ne compte pas comme manqué.
        let done: SessionFact = SessionFact(activity: activity, start: from, end: end)
        let list: [ModuleReminder] = MissedShiftRules.pending(shifts: shifts, sessions: [done], leaves: [], tracksClasses: activity == .education,
                                                              now: max(end, Date()), calendar: calendar)
            .map { reminder($0, calendar: calendar) }
        if list.isEmpty { return }
        Task { await ModuleReminderScheduler.add(moduleID: moduleID, reminders: list, now: Date(), calendar: calendar) }
    }

    /// Réponse au rappel. Oui : session depuis le début prévu. Répondu après la fin prévue, la session se ferme là et reste à confirmer.
    @MainActor
    static func answer(actionID: String, shiftUID: UUID, context: ModelContext, now: Date = Date()) {
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.uid == shiftUID })
        guard let shift = (try? context.fetch(query))?.first else { return }
        if actionID == noActionID {
            PlannedWorkDismissals.add(PlannedWorkDismissals.id(shift: shift.uid, start: shift.start, end: shift.end), reason: "Non", now: now)
            return
        }
        guard actionID == yesActionID, now > shift.start else { return }
        let service: SessionService = SessionService(context: context)
        let start: Date = shift.start
        let end: Date = shift.end
        let near: Date = start.addingTimeInterval(-24 * 3600)
        let recent = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > near && $0.startDate < end })
        // Une session tourne déjà ou couvre ce créneau : rien à créer.
        guard let sessions = try? context.fetch(recent), !sessions.contains(where: { ($0.endDate ?? now) > start }) else { return }
        let place: Place? = shift.placeUID.flatMap { (uid: UUID) -> Place? in
            (try? context.fetch(FetchDescriptor<Place>(predicate: #Predicate<Place> { $0.uid == uid })))?.first
        } ?? IntentActions.usualPlace(for: shift.activity, store: LastStartStore(), context: context)
        guard let session = try? service.start(activity: shift.activity, place: place, now: start) else { return }
        context.insert(DetectionEvent(kind: .sessionStarted, date: start, placeName: place?.name, placeUID: place?.uid,
                                      detail: "Confirmé depuis le rappel du planning"))
        if now >= end {
            session.isConfirmed = false
            _ = try? service.stop(session, now: end)
        }
        context.saveOrReport()
        LiveActivityService.sessionDidChange()
    }
}
