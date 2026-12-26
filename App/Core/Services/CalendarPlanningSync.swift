import EventKit
import Foundation
import SwiftData

/// Tient le planning à jour avec les calendriers choisis. Lecture seule : rien n'est écrit dans le Calendrier.
@MainActor
enum CalendarPlanningSync {
    struct Entry: Identifiable, Equatable {
        let id: String
        let title: String
        let isUseful: Bool
        let next: CalendarPlanningEvent?
    }

    static let key: String = "plt.planning_ocr.calendar"
    /// Un seul accès au Calendrier : il prévient aussi des changements (`EKEventStoreChanged`).
    private static let store: EKEventStore = EKEventStore()

    static var isAuthorized: Bool { return EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var isUnasked: Bool { return EKEventStore.authorizationStatus(for: .event) == .notDetermined }

    static var state: CalendarPlanningState {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return CalendarPlanningState() }
            return (try? JSONDecoder().decode(CalendarPlanningState.self, from: data)) ?? CalendarPlanningState()
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: key) }
        }
    }

    static func requestAccess() async -> Bool {
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    static func entries(now: Date = Date()) -> [Entry] {
        let calendars: [EKCalendar] = store.calendars(for: .event).filter { $0.type != .birthday }
        let list: [CalendarPlanningEvent] = events(in: calendars, now: now)
        return calendars.map { (c: EKCalendar) -> Entry in
            let next: CalendarPlanningEvent? = list.first(where: { $0.calendarID == c.calendarIdentifier && !$0.isAllDay && $0.end > now })
            return Entry(id: c.calendarIdentifier, title: c.title, isUseful: CalendarPlanningRules.looksUseful(c.title), next: next)
        }.sorted { (a: Entry, b: Entry) -> Bool in
            if a.isUseful != b.isUseful { return a.isUseful }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// Le rôle d'un calendrier change : ses créneaux à venir repartent de zéro.
    static func set(_ source: CalendarPlanningSource?, for id: String, context: ModelContext) {
        var current: CalendarPlanningState = state
        current.sources[id] = nil
        state = current
        run(context: context)
        guard let source = source else { return }
        current = state
        current.sources[id] = source
        state = current
        run(context: context)
    }

    static func run(context: ModelContext, now: Date = Date()) {
        let current: CalendarPlanningState = state
        guard isAuthorized, !current.sources.isEmpty || !current.known.isEmpty else { return }
        let calendars: [EKCalendar] = store.calendars(for: .event)
        let used: [EKCalendar] = calendars.filter { current.sources[$0.calendarIdentifier] != nil }
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.end > now })
        guard let shifts = try? context.fetch(query) else { return }
        let facts: [ShiftFact] = shifts.map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID, source: s.sourceRaw, note: s.note)
        }
        let change: CalendarPlanningChange = CalendarPlanningRules.change(
            events: used.isEmpty ? [] : events(in: used, now: now), available: Set(calendars.map { $0.calendarIdentifier }),
            shifts: facts, state: current, now: now)
        if change.added.isEmpty && change.removed.isEmpty {
            if change.state != current { state = change.state }
            return
        }
        for shift in shifts where change.removed.contains(shift.uid) { context.delete(shift) }
        let contracts: [Contract] = change.added.isEmpty ? [] : ((try? context.fetch(FetchDescriptor<Contract>())) ?? [])
        for s in change.added {
            context.insert(PlannedShift(start: s.start, end: s.end, activity: s.activity, placeUID: s.placeUID,
                                        employerUID: PlanningActions.employerUID(place: s.placeUID, start: s.start, end: s.end, contracts: contracts),
                                        source: CalendarPlanningRules.shiftSource, note: s.note))
        }
        if context.saveOrReport() { state = change.state }
    }

    private static func events(in calendars: [EKCalendar], now: Date) -> [CalendarPlanningEvent] {
        if calendars.isEmpty { return [] }
        let start: Date = Calendar.current.startOfDay(for: now)
        guard let end = Calendar.current.date(byAdding: .day, value: CalendarPlanningRules.horizonDays, to: start) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars))
            .map { (e: EKEvent) -> CalendarPlanningEvent in
                CalendarPlanningEvent(calendarID: e.calendar.calendarIdentifier, title: ICSReader.withRoom(e.title ?? "", location: e.location), start: e.startDate, end: e.endDate,
                                      isAllDay: e.isAllDay, isCancelled: e.status == .canceled)
            }
            .sorted { $0.start < $1.start }
    }
}
