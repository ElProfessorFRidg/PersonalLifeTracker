import Foundation

/// Fonctions dont les calculs du Planning tiennent compte.
func planningActiveIDs(_ modules: ModuleStore) -> Set<String> {
    return ecoleActiveIDs(modules).union(["schedule_rotation", "blocked_periods", "big_day", Driving.moduleID].filter { modules.isActive($0) })
}

/// Toutes les semaines du planning, calculées une fois par changement de la base. Une semaine hors de la période se calcule à la demande.
struct PlanningHorizonData {
    let facts: AppFacts
    let weeks: [PlanningWeekSummary]
    let now: Date
    let active: Set<String>
    /// Semaines A, B… réglées ou reconnues. Nil sans rythme.
    let cycle: PlanningCycle?
    /// Le planning, plus les semaines où t'as noté seulement tes heures : de quoi reconnaître tes horaires.
    let habitShifts: [ShiftFact]
    /// Leçons de conduite et jours J.
    let personal: [PlanningPersonal]

    private let source: Source
    private let calendar: Calendar
    /// Nil quand les vacances scolaires ne sont pas suivies.
    private let schoolBreak: ((Date) -> Bool)?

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
        self.schoolBreak = active.contains("school_calendar")
            ? SchoolCalendarRules.breakTest(in: source.snapshot.breaks, zone: source.snapshot.zone, calendar: calendar) : nil
        self.weeks = source.build(from: range.first, count: range.count)
        self.personal = PlanningPersonal.load(active: active, facts: facts, calendar: calendar)
        let none: HorRotation = HorRotation(anchor: now, weeks: [])
        self.habitShifts = LivedShifts.habits(facts, now: now, calendar: calendar)
        self.cycle = PlanningCycle.of(shifts: habitShifts, leaves: facts.leaves,
                                      saved: active.contains("schedule_rotation") ? HorStores.rotation.load(defaultValue: none) : none,
                                      now: now, calendar: calendar)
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

    func cells(_ summary: PlanningWeekSummary, month: Date?) -> [PlanningDayCell] {
        return PlanningRows.cells(summary, month: month, isBreak: { schoolBreak?($0) ?? false }, isHoliday: { SchoolCalendar.isHoliday($0, calendar: calendar) },
                                  now: now, calendar: calendar)
    }

    func rows(_ summary: PlanningWeekSummary) -> [PlanningRow] {
        return PlanningRows.rows(summary, leaves: facts.leaves, personal: personal, holiday: { SchoolCalendar.holidayName($0, calendar: calendar) }, calendar: calendar)
    }

    /// « Semaine prochaine (B) » quand les semaines alternent.
    func title(_ week: Date, short: Bool) -> String {
        let name: String = short ? PlanningWeekRules.shortTitle(weekStart: week, calendar: calendar) : PlanningHorizon.title(week, now: now, calendar: calendar)
        guard let letter = cycle?.letter(week, calendar: calendar) else { return name }
        return "\(name) (\(letter))"
    }

    /// Ce que le rythme pose dans ces semaines.
    func fill(_ weeks: [Date]) -> [PlanningCycleItem] {
        let items: [PlanningCycleItem] = cycle?.items(weeks: weeks, shifts: habitShifts, leaves: facts.leaves,
                                                      blocks: HorStores.activeBlocks(active.contains("blocked_periods")), now: now, calendar: calendar) ?? []
        return items.filter { $0.activity != .work || facts.isHired(on: $0.start, now: now, calendar: calendar) }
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
