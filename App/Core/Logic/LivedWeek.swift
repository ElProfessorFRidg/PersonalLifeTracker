import Foundation

/// Tes heures par semaine en vrai, quand le contrat ne les dit pas. Pur.
enum LivedWeek {
    struct Found: Equatable {
        let minutes: Int
        let weeks: Int
    }

    /// Le milieu de tes huit dernières semaines finies chez cet employeur, au quart d'heure. Nil avec moins de trois semaines travaillées.
    static func usual(facts: AppFacts, contract: ContractFact, now: Date, calendar: Calendar) -> Found? {
        let mine: AppFacts = facts.only(contract, on: now, calendar: calendar)
        let monday: Date = FactPeriods.week(now, calendar: calendar).start
        var weeks: [Int] = []
        for back in 1...8 {
            guard let start = calendar.date(byAdding: .day, value: -7 * back, to: monday), start >= calendar.startOfDay(for: contract.start) else { break }
            let done: Int = mine.minutes(in: FactPeriods.week(start, calendar: calendar), activity: .work, now: now, calendar: calendar)
            // Une semaine de congé ne dit rien de ta semaine normale.
            if done > 0 { weeks.append(done) }
        }
        guard weeks.count >= 3 else { return nil }
        let sorted: [Int] = weeks.sorted()
        let half: Int = sorted.count / 2
        let middle: Int = sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
        return Found(minutes: (middle + 7) / 15 * 15, weeks: weeks.count)
    }
}
