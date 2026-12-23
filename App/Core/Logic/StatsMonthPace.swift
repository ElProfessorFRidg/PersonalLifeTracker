import Foundation

/// Le rythme d'un mois : heures par semaine, sur les semaines entières et finies. Comparer « du 1er au 23 » de deux mois ne veut rien dire
/// quand on bosse deux ou trois jours par semaine : ils n'ont pas le même nombre de samedis. Pur.
struct StatsMonthPace: Equatable {
    /// Moyenne par semaine notée, nil sans semaine notée.
    let workSeconds: Int?
    let studySeconds: Int?

    /// Une semaine appartient au mois de son jeudi. Semaines vides à part, et semaines de congé à part pour le taf.
    static func of(month day: Date, inputs: [DaySessionInput], leaves: [LeaveFact], base: CalculationBase, now: Date, calendar: Calendar) -> StatsMonthPace {
        let month: DateInterval = FactPeriods.month(day, calendar: calendar)
        var work: [Int] = []
        var study: [Int] = []
        var week: DateInterval = FactPeriods.week(month.start, calendar: calendar)
        while week.start < month.end {
            let thursday: Date = calendar.date(byAdding: .day, value: 3, to: week.start) ?? week.start
            if thursday >= month.start && thursday < month.end && week.end <= now {
                let mine: [DaySessionInput] = inputs.filter { $0.start < week.end && ($0.end ?? now) > week.start }
                let total: StatsResult = StatsAggregator.aggregate(period: .week, reference: week.start, inputs: mine, base: base, now: now, calendar: calendar)
                let isAway: Bool = leaves.contains {
                    calendar.startOfDay(for: $0.startDay) < week.end && calendar.startOfDay(for: $0.endDay) >= week.start
                }
                if total.workSeconds > 0 && !isAway { work.append(total.workSeconds) }
                if total.studySeconds > 0 { study.append(total.studySeconds) }
            }
            let next: DateInterval = FactPeriods.week(week.start, calendar: calendar, offset: 1)
            if next.start <= week.start { break }
            week = next
        }
        return StatsMonthPace(workSeconds: mean(work), studySeconds: mean(study))
    }

    /// Moyenne à la minute.
    private static func mean(_ list: [Int]) -> Int? {
        return list.isEmpty ? nil : list.reduce(0, +) / list.count / 60 * 60
    }

    /// « 2 h 00 de plus qu'en novembre », nil sans rien à comparer.
    static func gapText(_ seconds: Int, before: Int?, month: String) -> String? {
        guard let before = before else { return nil }
        let gap: Int = seconds - before
        if gap == 0 { return "Comme en \(month)" }
        return "\(Formatting.duration(seconds: abs(gap))) de \(gap > 0 ? "plus" : "moins") qu'en \(month)"
    }
}
