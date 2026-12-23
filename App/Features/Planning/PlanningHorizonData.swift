import Foundation

/// Toutes les semaines du planning, calculées une fois par changement de la base. Une semaine hors de la période se calcule à la demande.
struct PlanningHorizonData {
    let facts: AppFacts
    let weeks: [PlanningWeekSummary]
    let now: Date
    let active: Set<String>

    private let source: Source
    private let calendar: Calendar

    /// Ce qu'il faut pour calculer n'importe quelle semaine.
    private struct Source {
        let facts: AppFacts
        let active: Set<String>
        let now: Date
        let calendar: Calendar
        let snapshot: EcoleSnapshot
        let visits: [UUID: [PlaceVisitObservation]]
        let skipped: Set<String>

        func build(from first: Date, count: Int) -> [PlanningWeekSummary] {
            let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active, from: first, days: count * 7,
                                                          calendar: calendar)
            return PlanningHorizon.weeks(from: first, count: count, facts: facts, classes: classes,
                                         visits: { (id: UUID) -> [PlaceVisitObservation] in visits[id] ?? [] },
                                         skipped: skipped, ignoredConflicts: snapshot.decidedConflicts, now: now, calendar: calendar)
        }
    }

    init(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) {
        let log: PlaceVisitLog = PlaceVisitLog()
        let refused: Data = UserDefaults.standard.data(forKey: PlannedWorkDismissals.key) ?? Data()
        var visits: [UUID: [PlaceVisitObservation]] = [:]
        for place in facts.places { visits[place.id] = log.visits(place.id) }
        let source: Source = Source(facts: facts, active: active, now: now, calendar: calendar, snapshot: EcoleSnapshotLoader.load(),
                                    visits: visits, skipped: Set(PlannedWorkDismissals.decode(refused).keys))
        let range: (first: Date, count: Int) = PlanningHorizon.range(facts: facts, now: now, calendar: calendar)
        self.facts = facts
        self.active = active
        self.now = now
        self.calendar = calendar
        self.source = source
        self.weeks = source.build(from: range.first, count: range.count)
    }

    var currentWeek: Date { return PlanningRules.weekStart(for: now, calendar: calendar) }

    /// La semaine qui commence ce lundi.
    func week(_ start: Date) -> PlanningWeekSummary? {
        return weeks.first(where: { $0.week.start == start }) ?? source.build(from: start, count: 1).first
    }

    /// `count` semaines à partir de ce lundi.
    func weeks(from start: Date, count: Int) -> [PlanningWeekSummary] {
        return (0..<count).compactMap { week(PlanningRules.shiftWeek(start, by: $0, calendar: calendar)) }
    }

    func month(of date: Date, weeks: [PlanningWeekSummary]) -> PlanningMonthSummary {
        return PlanningHorizon.month(of: date, weeks: weeks, facts: facts, now: now, calendar: calendar)
    }

    /// Ce qui attend une réponse, le plus récent d'abord.
    var waiting: [PlanningWeekLine] {
        return weeks.filter { $0.week.start <= now }.flatMap { $0.waiting }.sorted { $0.start > $1.start }
    }

    func isBreak(_ day: Date) -> Bool {
        return active.contains("school_calendar") && SchoolCalendarRules.isSchoolBreak(day, in: source.snapshot.breaks, zone: source.snapshot.zone, calendar: calendar)
    }

    func cells(_ summary: PlanningWeekSummary, month: Date?) -> [PlanningDayCell] {
        return PlanningRows.cells(summary, month: month, isBreak: { isBreak($0) }, isHoliday: { SchoolCalendar.isHoliday($0, calendar: calendar) },
                                  now: now, calendar: calendar)
    }

    func rows(_ summary: PlanningWeekSummary) -> [PlanningRow] {
        return PlanningRows.rows(summary, leaves: facts.leaves, holiday: { SchoolCalendar.holidayName($0, calendar: calendar) }, calendar: calendar)
    }

    /// Le conflit de ce créneau, s'il est encore à venir.
    func clash(_ shiftID: UUID?) -> PlanningClash? {
        guard let id = shiftID else { return nil }
        return weeks.lazy.flatMap { $0.clashes }.first(where: { $0.shift.id == id })
    }

    /// Horaires qui sortent du conflit, calculés sur la semaine du créneau.
    func moves(for clash: PlanningClash) -> [PlanningMove] {
        let week: Date = PlanningRules.weekStart(for: clash.shift.start, calendar: calendar)
        return PlanningWeekData(facts: facts, weekStart: week, active: active, now: now, calendar: calendar).moves(for: clash)
    }
}
