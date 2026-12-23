import Foundation

/// La semaine face au contrat : fait, encore prévu, et un seul écart à la fois (« dépasse de » ou « reste »).
struct StatsWeekPlan: Equatable {
    let doneSeconds: Int
    /// Créneaux de taf encore à venir, un par jour affiché.
    let remainingByDay: [Int]
    /// Heures du contrat pour la semaine, nil si elles ne sont pas connues.
    let targetSeconds: Int?
    /// Congé, ou contrat qui finit cette semaine : ce qui manque ne « reste » pas à faire.
    var isLackExcused: Bool = false

    var remainingSeconds: Int { return remainingByDay.reduce(0, +) }
    /// Fait plus encore prévu.
    var plannedSeconds: Int { return doneSeconds + remainingSeconds }

    /// Ce que le prévu dépasse du contrat, nil s'il ne dépasse pas.
    var overSeconds: Int? {
        guard let target = targetSeconds, plannedSeconds > target else { return nil }
        return plannedSeconds - target
    }

    /// Ce qui manque pour le contrat, nil si le prévu le dépasse (jamais les deux) ou si ce manque est normal.
    var leftSeconds: Int? {
        guard let target = targetSeconds, overSeconds == nil else { return nil }
        if isLackExcused && plannedSeconds < target { return nil }
        return max(0, target - doneSeconds)
    }

    /// Secondes des créneaux à venir (après `now`), jour par jour. `days` : débuts de journée.
    static func remaining(days: [Date], shifts: [ShiftFact], activity: ActivityType, now: Date, calendar: Calendar) -> [Int] {
        let mine: [ShiftFact] = shifts.filter { $0.activity == activity && $0.end > now && $0.end > $0.start }
        return days.map { (day: Date) -> Int in
            let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
            var seconds: Int = 0
            for shift in mine {
                let from: Date = max(shift.start, interval.start, now)
                let to: Date = min(shift.end, interval.end)
                if to > from { seconds += Int(to.timeIntervalSince(from)) }
            }
            return seconds
        }
    }
}
