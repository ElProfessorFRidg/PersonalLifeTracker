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
    /// Taf passé sans réponse, jamais compté comme fait.
    var waitingSeconds: Int = 0
    /// Le même, jour par jour. Vide : rien à confirmer.
    var waitingByDay: [Int] = []

    var remainingSeconds: Int { return remainingByDay.reduce(0, +) }
    /// Fait plus encore prévu.
    var plannedSeconds: Int { return doneSeconds + remainingSeconds }

    /// En plus ou en moins que le contrat, comme dans Planning, l'Accueil et Mon contrat.
    func gap(isFinished: Bool) -> HoursGap? {
        return HoursGap.of(done: doneSeconds / 60, waiting: waitingSeconds / 60, planned: remainingSeconds / 60, contract: targetSeconds.map { $0 / 60 },
                           isFinished: isFinished, isLackExcused: isLackExcused)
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
