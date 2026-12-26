import Foundation

/// Un créneau tombé un jour de congé ou de maladie : prévu, plus attendu.
struct PlanningAwayShift: Equatable {
    let shift: ShiftFact
    let leave: LeaveFact
}

/// Une semaine de planning : ses jours, ce qui est fait, ce qui attend une réponse, ce qui vient, et le contrat. Pur.
struct PlanningWeekSummary: Equatable, Identifiable {
    let week: DateInterval
    let days: [PlanningWeekDay]
    var away: [PlanningAwayShift] = []
    /// Conflits encore à venir.
    var clashes: [PlanningClash] = []
    /// Taf confirmé, compté comme dans Stats.
    let doneMinutes: Int
    /// Taf passé sans réponse : rien de noté, ou détecté pas encore confirmé.
    let waitingMinutes: Int
    let upcomingMinutes: Int
    /// Nil sans contrat, ou quand il n'y a rien à comparer (semaine de congé, avant l'embauche).
    let contractMinutes: Int?
    /// Congé, ou contrat qui commence ou finit dans la semaine : ce qui manque n'est pas en moins.
    var isLackExcused: Bool = false
    let studyMinutes: Int
    let isFinished: Bool

    var id: Date { return week.start }
    var lines: [PlanningWeekLine] { return days.flatMap { $0.lines } }
    var waiting: [PlanningWeekLine] { return lines.filter { $0.isWaiting } }
    /// Minutes à confirmer, au jour où elles commencent.
    var waitingByDay: [Date: Int] {
        return Dictionary(uniqueKeysWithValues: days.map { (day: PlanningWeekDay) -> (Date, Int) in
            (day.day, day.lines.filter { $0.isWaiting }.reduce(0) { $0 + $1.minutes })
        }).filter { $0.value > 0 }
    }
    /// Tout le taf de la semaine, fait ou pas encore.
    var workMinutes: Int { return doneMinutes + waitingMinutes + upcomingMinutes }

    /// En plus ou en moins que le contrat. Une semaine à venir encore vide n'a pas d'écart.
    var gap: HoursGap? {
        if !isFinished && workMinutes == 0 { return nil }
        return HoursGap.of(done: doneMinutes, waiting: waitingMinutes, planned: upcomingMinutes, contract: contractMinutes, isFinished: isFinished,
                           isLackExcused: isLackExcused)
    }

    /// Ce qui reste à placer pour faire les heures du contrat.
    var freeMinutes: Int? {
        guard let contract = contractMinutes else { return nil }
        return max(0, contract - workMinutes)
    }
}

/// Le même résumé sur un mois civil.
struct PlanningMonthSummary: Equatable {
    var doneMinutes: Int = 0
    var waitingMinutes: Int = 0
    var upcomingMinutes: Int = 0
}

/// Plusieurs semaines d'un coup, avec les mêmes règles que la semaine seule.
enum PlanningHorizon {
    /// Toujours visibles, même vides : on y ajoute des créneaux.
    static let minimumPast: Int = 4
    static let minimumFuture: Int = 8
    /// Un an et demi : au-delà, l'historique est dans Stats.
    static let maximumPast: Int = 78
    static let maximumFuture: Int = 52

    /// Premier lundi et nombre de semaines : du premier créneau ou de la première session, jusqu'au dernier créneau prévu.
    static func range(facts: AppFacts, now: Date, calendar: Calendar) -> (first: Date, count: Int) {
        let current: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        func distance(_ date: Date) -> Int {
            let days: Int = calendar.dateComponents([.day], from: current, to: PlanningRules.weekStart(for: date, calendar: calendar)).day ?? 0
            return Int((Double(days) / 7).rounded())
        }
        let oldest: Date? = (facts.shifts.map { $0.start } + facts.sessions.map { $0.start }).min()
        let newest: Date? = facts.shifts.map { $0.start }.max()
        let past: Int = min(maximumPast, max(minimumPast, oldest.map { -distance($0) } ?? 0))
        let future: Int = min(maximumFuture, max(minimumFuture, newest.map { distance($0) } ?? 0))
        return (PlanningRules.shiftWeek(current, by: -past, calendar: calendar), past + future + 1)
    }

    /// `classes` : tous les cours de la période. `visits` : passages mesurés à un lieu. `skipped` : clés de `PlannedWorkDismissals`.
    static func weeks(from first: Date, count: Int, facts: AppFacts, classes: [ClassSlot], visits: (UUID) -> [PlaceVisitObservation],
                      skipped: Set<String>, ignoredConflicts: Set<String>, now: Date, calendar: Calendar) -> [PlanningWeekSummary] {
        let workPlaces: [PlaceFact] = facts.places.filter { $0.type == .taf }
        let onlyWorkPlace: UUID? = workPlaces.count == 1 ? workPlaces[0].id : nil
        let total: Int = max(0, count)
        // Un an et demi de planning : chaque semaine ne relit que ce qui la touche, pas toute la base.
        let shifts: [[ShiftFact]] = shared(facts.shifts, from: first, count: total) { ($0.start, $0.end) }
        let done: [[SessionFact]] = shared(facts.sessions, from: first, count: total) { ($0.start, $0.end ?? max(now, $0.start)) }
        let courses: [[ClassSlot]] = shared(classes, from: first, count: total) { ($0.start, $0.end) }
        return (0..<total).map { (index: Int) -> PlanningWeekSummary in
            var facts: AppFacts = facts
            facts.shifts = shifts[index]
            facts.sessions = done[index]
            let classes: [ClassSlot] = courses[index]
            let start: Date = PlanningRules.shiftWeek(first, by: index, calendar: calendar)
            let week: DateInterval = DateInterval(start: start, end: PlanningRules.shiftWeek(start, by: 1, calendar: calendar))
            // Un créneau de la veille peut finir dans la semaine.
            let near: [ShiftFact] = facts.shifts.filter { $0.end > week.start && $0.start < week.end }
            let lessons: [ClassSlot] = classes.filter { $0.start >= week.start && $0.start < week.end }
            let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: near, classes: lessons, leaves: facts.leaves, calendar: calendar)
            let clashes: [PlanningClash] = week.end <= now ? [] : PlanningWeekRules.clashes(
                shifts: near, classes: lessons, leaves: facts.leaves, ignored: ignoredConflicts, now: max(now, week.start), calendar: calendar)
            let sessions: [SessionFact] = facts.sessions(in: week, now: now)
            let days: [PlanningWeekDay] = PlanningWeekLines.days(
                week: week, busy: busy, sessions: sessions, visits: visits, skipped: skipped,
                conflictIDs: Set(clashes.map { $0.shift.id }), onlyWorkPlace: onlyWorkPlace, base: facts.base, now: now, calendar: calendar)
                // Une nuit du dimanche au lundi reste dans la semaine où elle commence, jamais dans les deux.
                .map { (d: PlanningWeekDay) -> PlanningWeekDay in PlanningWeekDay(day: d.day, lines: d.lines.filter { $0.start >= week.start }) }
            let totals: StatsResult = totals(.week, reference: week.start, sessions: sessions, base: facts.base, now: now, calendar: calendar)
            let waiting: Int = days.flatMap { $0.lines }.filter { $0.isWaiting && $0.activity == .work }.reduce(0) { $0 + $1.minutes }
            let away: [PlanningAwayShift] = near.filter { $0.start >= week.start }.compactMap { (s: ShiftFact) -> PlanningAwayShift? in
                facts.leaves.first(where: { PlanningWeekRules.isOnLeave(s, leaves: [$0], calendar: calendar) }).map { PlanningAwayShift(shift: s, leave: $0) }
            }
            let target: HoursWeekTarget? = ContractHoursInputs.target(facts: facts, week: week, now: now, calendar: calendar)
            return PlanningWeekSummary(
                week: week, days: days, away: away, clashes: clashes, doneMinutes: totals.workSeconds / 60, waitingMinutes: waiting,
                upcomingMinutes: PlanningWeekRules.upcomingMinutes(.work, busy: busy, week: week, now: now),
                contractMinutes: target?.minutes, isLackExcused: target?.isLackExcused ?? false,
                studyMinutes: PlanningWeekRules.plannedMinutes(.education, busy: busy, week: week), isFinished: week.end <= now)
        }
    }

    /// Les éléments rangés par semaine, dans leur ordre. Large d'un jour de chaque côté : la semaine trie elle-même ce qui la touche.
    private static func shared<T>(_ items: [T], from first: Date, count: Int, span: (T) -> (start: Date, end: Date)) -> [[T]] {
        var buckets: [[T]] = Array(repeating: [], count: count)
        let week: Double = 7 * 86_400
        for item in items {
            let range: (start: Date, end: Date) = span(item)
            let from: Int = max(0, Int(((range.start.timeIntervalSince(first) - 86_400) / week).rounded(.down)))
            let to: Int = min(count - 1, Int(((max(range.start, range.end).timeIntervalSince(first) + 86_400) / week).rounded(.down)))
            if from <= to { for index in from...to { buckets[index].append(item) } }
        }
        return buckets
    }

    /// Le mois de `date` : fait comme dans Stats, le reste selon le jour où le créneau commence.
    static func month(of date: Date, weeks: [PlanningWeekSummary], facts: AppFacts, now: Date, calendar: Calendar) -> PlanningMonthSummary {
        let range: (start: Date, end: Date) = StatsAggregator.range(period: .month, reference: date, calendar: calendar)
        let interval: DateInterval = DateInterval(start: range.start, end: range.end)
        let done: StatsResult = totals(.month, reference: range.start, sessions: facts.sessions(in: interval, now: now), base: facts.base,
                                       now: now, calendar: calendar)
        let lines: [PlanningWeekLine] = weeks.filter { $0.week.end > range.start && $0.week.start < range.end }.flatMap { $0.lines }
            .filter { $0.activity == .work && $0.start >= range.start && $0.start < range.end }
        return PlanningMonthSummary(
            doneMinutes: done.workSeconds / 60,
            waitingMinutes: lines.filter { $0.isWaiting }.reduce(0) { $0 + $1.minutes },
            upcomingMinutes: lines.reduce(0) { $0 + $1.minutesLeft(now) })
    }

    /// En plus et en moins sur les dernières semaines finies.
    static func tally(_ weeks: [PlanningWeekSummary]) -> HoursTally? {
        return HoursTally.of(weeks.filter { $0.isFinished }.suffix(HoursTally.weeksShown).map { $0.gap })
    }

    /// Le prochain taf, congés exclus. Un créneau commencé n'est plus « prochain ».
    static func next(in weeks: [PlanningWeekSummary], now: Date) -> PlanningWeekLine? {
        return weeks.lazy.flatMap { $0.lines }.first(where: { $0.activity == .work && $0.state == .plain && $0.start > now })
    }

    /// « Cette semaine », « Semaine dernière », « Semaine prochaine », puis les dates.
    static func title(_ week: Date, now: Date, calendar: Calendar) -> String {
        let current: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        if week == current { return "Cette semaine" }
        if week == PlanningRules.shiftWeek(current, by: -1, calendar: calendar) { return "Semaine dernière" }
        if week == PlanningRules.shiftWeek(current, by: 1, calendar: calendar) { return "Semaine prochaine" }
        return PlanningWeekRules.shortTitle(weekStart: week, calendar: calendar)
    }

    private static func totals(_ period: StatsPeriod, reference: Date, sessions: [SessionFact], base: CalculationBase, now: Date,
                               calendar: Calendar) -> StatsResult {
        let inputs: [DaySessionInput] = sessions.filter { $0.isConfirmed }.map { (s: SessionFact) -> DaySessionInput in
            DaySessionInput(id: s.id, start: s.start, end: s.end, activity: s.activity,
                            chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, unpaid: s.unpaid)
        }
        return StatsAggregator.aggregate(period: period, reference: reference, inputs: inputs, base: base, now: now, calendar: calendar)
    }
}
