import Foundation

/// Ce qu'un prix demande en heures de taf, et quel créneau du planning finit de le payer. Au net estimé, sans les majorations.
enum PriceInHours {
    /// La part d'un créneau qui sert à payer.
    struct Slice: Equatable, Identifiable {
        let shift: ShiftFact
        /// De 0 à 1 : la part du créneau utilisée.
        let part: Double
        let cents: Int

        var id: UUID { return shift.id }
    }

    struct Plan: Equatable {
        let minutes: Int
        let slices: [Slice]
        /// Le moment où tout est payé, nil si le planning ne suffit pas.
        let paidAt: Date?
        /// Ce qui reste à trouver après le planning.
        let missingMinutes: Int
    }

    static let amounts: [Int] = [1_000, 3_000, 6_000, 12_000, 30_000]

    /// Ton heure au net estimé, 0 sans taux.
    static func netHourlyCents(job: ArgentJob, config: ArgentConfig, now: Date, calendar: Calendar) -> Int {
        guard let rate = job.rate(on: now, calendar: calendar) else { return 0 }
        return PayMath.roundedCents(rate * config.netRatio)
    }

    static func minutes(cents: Int, netHourlyCents: Int) -> Int? {
        guard cents > 0, netHourlyCents > 0 else { return nil }
        return Int((Double(cents) * 60 / Double(netHourlyCents)).rounded(.up))
    }

    /// Les créneaux de taf à venir se remplissent l'un après l'autre. Celui en cours compte à partir de maintenant.
    static func plan(cents: Int, netHourlyCents: Int, shifts: [ShiftFact], now: Date) -> Plan? {
        guard let total = minutes(cents: cents, netHourlyCents: netHourlyCents) else { return nil }
        var left: Int = total
        var slices: [Slice] = []
        var paidAt: Date? = nil
        for shift in shifts.sorted(by: { $0.start < $1.start }) where shift.activity == .work && shift.end > now && shift.minutes > 0 {
            let from: Date = max(shift.start, now)
            let open: Int = Int(shift.end.timeIntervalSince(from)) / 60
            if open <= 0 { continue }
            let used: Int = min(open, left)
            slices.append(Slice(shift: shift, part: Double(used) / Double(open), cents: Int((Double(used) * Double(netHourlyCents) / 60).rounded())))
            left -= used
            if left == 0 {
                paidAt = from.addingTimeInterval(Double(used) * 60)
                break
            }
        }
        return Plan(minutes: total, slices: slices, paidAt: paidAt, missingMinutes: left)
    }

    /// La durée d'un taf habituel : la médiane des vingt derniers, nil avec moins de trois.
    static func usualMinutes(facts: AppFacts, now: Date, calendar: Calendar) -> Int? {
        let last: [Int] = facts.sessions.filter { $0.activity == .work && $0.isConfirmed && $0.end != nil }.suffix(20)
            .map { $0.countedMinutes(base: facts.base, now: now, calendar: calendar) }.filter { $0 > 0 }.sorted()
        return last.count < 3 ? nil : last[last.count / 2]
    }

    /// « Trois jours de taf » : arrondi au demi, jamais un faux chiffre rond.
    static func inShifts(minutes: Int, usual: Int?) -> String? {
        guard let usual = usual, usual > 0 else { return nil }
        let halves: Int = Int((Double(minutes) / Double(usual) * 2).rounded())
        if halves < 1 { return "Même pas une demi-journée de taf" }
        if halves == 1 { return "Une demi-journée de taf" }
        let whole: Int = halves / 2
        let half: String = halves % 2 == 1 ? " et demi" : ""
        return "\(whole == 1 ? "Un jour" : "\(whole) jours")\(half) de taf"
    }
}
