import Foundation
import SwiftData
import UserNotifications

/// Le rappel « Tu y es ? » : programmé 20 min après chaque début prévu, retiré dès qu'une session de la même activité démarre.
enum MissedShiftReminder {
    static let moduleID: String = "missing_hours"
    static let category: String = "plt.shift.missed"
    static let workCategory: String = "plt.shift.missed.work"
    static let yesActionID: String = "plt.action.shift.yes"
    static let noActionID: String = "plt.action.shift.no"
    static let lateActionID: String = "plt.action.shift.late"

    private static let uidKey: String = "shiftUID"
    private static let startKey: String = "shiftStart"
    private static let endKey: String = "shiftEnd"
    private static let activityKey: String = "shiftActivity"
    private static let placeKey: String = "shiftPlace"

    /// Au taf, il y a quelqu'un à prévenir : la réponse ouvre le message déjà écrit.
    static var notificationCategories: [UNNotificationCategory] {
        let yes = UNNotificationAction(identifier: yesActionID, title: "Oui, depuis le début", options: [])
        let no = UNNotificationAction(identifier: noActionID, title: "Non", options: [])
        let late = UNNotificationAction(identifier: lateActionID, title: "En retard, prévenir", options: [.foreground])
        return [UNNotificationCategory(identifier: category, actions: [yes, no], intentIdentifiers: [], options: []),
                UNNotificationCategory(identifier: workCategory, actions: [yes, late, no], intentIdentifiers: [], options: [])]
    }

    // MARK: Programmer

    @MainActor
    static func sync(facts: AppFacts, now: Date, calendar: Calendar) async {
        let hasSchool: Bool = facts.places.contains(where: { $0.type == .cours })
        var shifts: [ShiftFact] = facts.shifts.filter { $0.activity != .education }
        if hasSchool { shifts += ClassDayRules.shifts(ClassDayReader.classes(facts: facts, from: now, days: 8, calendar: calendar)) }
        let list: [MissedShift] = MissedShiftRules.pending(shifts: shifts, sessions: facts.sessions, leaves: facts.leaves,
                                                           tracksClasses: hasSchool, now: now, calendar: calendar)
        await ModuleReminderScheduler.replace(moduleID: moduleID, with: list.map { reminder($0, facts: facts, calendar: calendar) }, now: now, calendar: calendar)
    }

    private static func reminder(_ missed: MissedShift, facts: AppFacts, calendar: Calendar) -> ModuleReminder {
        let shift: ShiftFact = missed.shift
        var info: [String: String] = [uidKey: shift.id.uuidString, activityKey: shift.activity.rawValue,
                                      startKey: "\(shift.start.timeIntervalSince1970)", endKey: "\(shift.end.timeIntervalSince1970)"]
        if let place = shift.placeID { info[placeKey] = place.uuidString }
        return ModuleReminder(key: "\(shift.activity.rawValue)-\(Int(shift.start.timeIntervalSince1970))", date: missed.date,
                              title: MissedShiftRules.title(shift.activity), body: MissedShiftRules.body(shift, job: DayLine.job(shift, facts: facts), calendar: calendar),
                              category: shift.activity == .work ? workCategory : category, info: info)
    }

    static func info(_ content: UNNotificationContent) -> [String: String]? {
        let values: [String: String] = content.userInfo as? [String: String] ?? [:]
        return values[startKey] == nil ? nil : values
    }

    private static func date(_ info: [String: String], _ key: String) -> Date? {
        return info[key].flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
    }

    // MARK: Session démarrée ou arrêtée, app ouverte ou non

    /// Les créneaux que cette session couvre n'ont plus de question.
    static func sessionStarted(at start: Date, activity: ActivityType) {
        let center: UNUserNotificationCenter = UNUserNotificationCenter.current()
        let isCovered: (UNNotificationRequest) -> Bool = { (request: UNNotificationRequest) -> Bool in
            guard request.identifier.hasPrefix(ModuleReminderScheduler.prefix(moduleID)), let values = info(request.content),
                  values[activityKey] == activity.rawValue, let planned = date(values, startKey) else { return false }
            return abs(planned.timeIntervalSince(start)) < MissedShiftRules.runningCover
        }
        center.getPendingNotificationRequests { (requests: [UNNotificationRequest]) in
            center.removePendingNotificationRequests(withIdentifiers: requests.filter(isCovered).map { $0.identifier })
        }
        center.getDeliveredNotifications { (delivered: [UNNotification]) in
            center.removeDeliveredNotifications(withIdentifiers: delivered.map { $0.request }.filter(isCovered).map { $0.identifier })
        }
    }

    /// Le créneau de taf suivant de la journée retrouve sa question. Les cours n'en posent qu'une par jour.
    static func sessionStopped(at end: Date, activity: ActivityType, context: ModelContext, calendar: Calendar = Calendar.current) {
        guard activity == .work, ModuleFlag.isEnabled(moduleID) else { return }
        let from: Date = calendar.startOfDay(for: end)
        let to: Date = end.addingTimeInterval(MissedShiftRules.runningCover)
        // Un mois de planning : c'est ce qui dit si t'as deux jobs, donc s'il faut nommer le bon.
        let since: Date = calendar.date(byAdding: .day, value: -30, to: from) ?? from
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start >= since && $0.start < to })
        var known: AppFacts = AppFacts()
        known.shifts = ((try? context.fetch(query)) ?? []).map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID)
        }
        known.places = ((try? context.fetch(FetchDescriptor<Place>())) ?? []).map { (p: Place) -> PlaceFact in
            PlaceFact(id: p.uid, name: p.name, type: p.type, latitude: p.latitude, longitude: p.longitude, radius: p.radius, address: p.address)
        }
        let shifts: [ShiftFact] = known.shifts.filter { $0.start >= from }
        // Le créneau que la session vient de couvrir ne compte pas comme manqué.
        let done: SessionFact = SessionFact(activity: activity, start: from, end: end)
        let list: [ModuleReminder] = MissedShiftRules.pending(shifts: shifts, sessions: [done], leaves: [], tracksClasses: false,
                                                              now: max(end, Date()), calendar: calendar)
            .map { reminder($0, facts: known, calendar: calendar) }
        if list.isEmpty { return }
        Task { await ModuleReminderScheduler.add(moduleID: moduleID, reminders: list, now: Date(), calendar: calendar) }
    }

    // MARK: Répondre

    /// Oui : session depuis le début prévu. Répondu après la fin prévue, elle se ferme là et reste à confirmer.
    @MainActor
    static func answer(actionID: String, info: [String: String], context: ModelContext, now: Date = Date()) {
        guard let start = date(info, startKey), let end = date(info, endKey),
              let activity = info[activityKey].flatMap({ ActivityType(rawValue: $0) }) else { return }
        if actionID == lateActionID {
            WorkMessageAsk.open(.late)
            return
        }
        if actionID == noActionID {
            if let uid = info[uidKey].flatMap({ UUID(uuidString: $0) }) {
                PlannedWorkDismissals.add(PlannedWorkDismissals.id(shift: uid, start: start, end: end), reason: "Non", now: now)
            }
            return
        }
        guard actionID == yesActionID, now > start else { return }
        let near: Date = start.addingTimeInterval(-24 * 3600)
        let recent = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > near && $0.startDate < end })
        // Une session tourne déjà ou couvre ce créneau : rien à créer.
        guard let sessions = try? context.fetch(recent), !sessions.contains(where: { ($0.endDate ?? now) > start }) else { return }
        let service: SessionService = SessionService(context: context)
        let place: Place? = plannedPlace(info, context: context)
            ?? IntentActions.usualPlace(for: activity, store: LastStartStore(), context: context)
        guard let session = try? service.start(activity: activity, place: place, now: start) else { return }
        context.insert(DetectionEvent(kind: .sessionStarted, date: start, placeName: place?.name, placeUID: place?.uid,
                                      detail: "Confirmé depuis le rappel du planning"))
        if now >= end {
            session.isConfirmed = false
            _ = try? service.stop(session, now: end)
        }
        context.saveOrReport()
        LiveActivityService.sessionDidChange()
    }

    @MainActor
    private static func plannedPlace(_ info: [String: String], context: ModelContext) -> Place? {
        guard let uid = info[placeKey].flatMap({ UUID(uuidString: $0) }) else { return nil }
        return (try? context.fetch(FetchDescriptor<Place>(predicate: #Predicate<Place> { $0.uid == uid })))?.first
    }
}
