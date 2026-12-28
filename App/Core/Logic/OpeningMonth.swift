import Foundation

/// Le mois sur lequel la paie et le relevé s'ouvrent. Le 1er, celui qui vient de finir : c'est lui qui va être payé. Pur.
enum OpeningMonth {
    /// Avec une paie du 21 au 20, le mois est celui où la période se clôture.
    static func start(workStarts: [Date], closingDay: Int = 0, now: Date, calendar: Calendar) -> Date {
        let current: DateInterval = ArgentPeriod.interval(containing: now, closingDay: closingDay, calendar: calendar)
        let last: DateInterval = ArgentPeriod.interval(containing: now, closingDay: closingDay, offset: -1, calendar: calendar)
        let isStarted: Bool = workStarts.contains { $0 >= current.start && $0 < current.end }
        let hadWork: Bool = workStarts.contains { $0 >= last.start && $0 < last.end }
        return ArgentPeriod.closingMonth(of: !isStarted && hadWork ? last : current, calendar: calendar)
    }
}

/// La semaine sur laquelle la revue s'ouvre : celle où il reste à vérifier, sinon la dernière qui a des sessions. Pur.
enum OpeningWeek {
    static func start(facts: AppFacts, now: Date, calendar: Calendar) -> Date {
        let current: DateInterval = FactPeriods.week(now, calendar: calendar)
        let weeks: [DateInterval] = [current, FactPeriods.week(now, calendar: calendar, offset: -1)]
        func finished(_ week: DateInterval) -> [SessionFact] {
            return facts.sessions.filter { (one: SessionFact) -> Bool in
                guard let end = one.end else { return false }
                return one.start < week.end && end > week.start
            }
        }
        // Un créneau passé sans session pose aussi sa question.
        let isMissed: Bool = facts.shifts.contains { (shift: ShiftFact) -> Bool in
            shift.activity == .work && shift.start >= current.start && shift.end <= now
                && !facts.sessions.contains { $0.start < shift.end && ($0.end ?? now) > shift.start }
        }
        if isMissed { return current.start }
        let waiting: DateInterval? = weeks.first { finished($0).contains { !$0.isConfirmed || $0.hasDoubt || $0.activity == .unknown } }
        return (waiting ?? weeks.first { !finished($0).isEmpty } ?? current).start
    }
}
