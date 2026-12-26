import Foundation

/// Le net du mois qui s'empile jour après jour : fait jusqu'à aujourd'hui, prévu ensuite. Mêmes totaux que la prévision. Pur.
struct EarningsCurve: Equatable {
    /// Cumul en centimes au soir de chaque jour, 0 en tête.
    let cents: [Double]
    /// Index dans `cents` d'aujourd'hui au soir.
    let today: Int

    var total: Double { return cents.last ?? 0 }

    /// Nil quand rien ne monte jour par jour : salaire mensuel, ou mois sans heures.
    static func make(_ forecast: ArgentForecast, job: ArgentJob, config: ArgentConfig, base: CalculationBase, interval: DateInterval, now: Date,
                     calendar: Calendar) -> EarningsCurve? {
        let count: Int = SchoolCalendarRules.daysBetween(interval.start, interval.end, calendar: calendar)
        if forecast.isMonthly || count < 2 || forecast.realisedNetCents + forecast.toComeNetCents <= 0 { return nil }
        func index(_ date: Date) -> Int {
            return min(count - 1, max(0, SchoolCalendarRules.daysBetween(interval.start, date, calendar: calendar)))
        }
        let current: Int = index(now)

        var done: [Double] = [Double](repeating: 0, count: count)
        for s in job.paid where s.isConfirmed && s.start >= interval.start && s.start < interval.end {
            let end: Date = s.end ?? max(s.start, now)
            // Un congé payé déjà compté se range au plus tard aujourd'hui.
            done[min(current, index(s.start))] += max(0, end.timeIntervalSince(s.start))
        }
        var planned: [Double] = [Double](repeating: 0, count: count)
        for s in job.plannedSessions(after: now) where s.start < interval.end {
            // Ce soir compte à partir de demain sur la courbe : le point d'aujourd'hui est ce qui est gagné, pas plus.
            planned[min(count - 1, max(index(s.start), current + 1))] += (s.end ?? s.start).timeIntervalSince(s.start)
        }
        var usual: [Double] = [Double](repeating: 0, count: count)
        if forecast.usualNetCents > 0, let week = ArgentUsualWeek.minutes(job: job, base: base, now: now, calendar: calendar) {
            for item in ArgentUsualWeek.minutesToCome(usual: week.days, job: job, config: config, base: base, interval: interval, now: now, calendar: calendar) {
                usual[index(item.day)] += Double(item.minutes)
            }
        }

        let parts: [(weights: [Double], cents: Int, fallback: Int)] = [
            (done, forecast.realisedNetCents, current),
            (planned, forecast.toComeNetCents - forecast.usualNetCents, count - 1),
            (usual, forecast.usualNetCents, count - 1)
        ]
        var perDay: [Double] = [Double](repeating: 0, count: count)
        for part in parts where part.cents > 0 {
            let sum: Double = part.weights.reduce(0, +)
            if sum <= 0 {
                perDay[part.fallback] += Double(part.cents)
                continue
            }
            for day in 0..<count { perDay[day] += Double(part.cents) * part.weights[day] / sum }
        }
        var running: Double = 0
        let cents: [Double] = [0] + perDay.map { (value: Double) -> Double in
            running += value
            return running
        }
        return EarningsCurve(cents: cents, today: current + 1)
    }
}
