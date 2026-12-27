import Foundation

/// Le salaire d'un mois, décomposé comme sur une fiche.
struct ArgentMonthlyStatement: Equatable {
    let baseMinutes: Int
    let extraMinutes: Int
    let absentMinutes: Int
    let estimate: ArgentEstimate
}

/// Ton choix par employeur, quand aucune fiche ne le dit ou qu'elle se trompe.
struct ArgentPayBasisData: Codable, Equatable {
    var monthly: [String: Bool] = [:]

    static func load() -> ArgentPayBasisData {
        let store: JSONFileStore<ArgentPayBasisData> = ArgentStore.file("pay_basis")
        return store.load(defaultValue: ArgentPayBasisData())
    }

    func save() {
        let store: JSONFileStore<ArgentPayBasisData> = ArgentStore.file("pay_basis")
        store.save(self)
    }

    /// Ton choix d'abord, tes fiches ensuite, sinon tes heures.
    func isMonthly(employerKey: String, weeklyHours: Double, slips: ArgentPayslipData) -> Bool {
        if weeklyHours <= 0 { return false }
        return monthly[employerKey] ?? ArgentMonthlyPay.isMonthly(slips, employerKey: employerKey, weeklyHours: weeklyHours)
    }
}

/// Paie mensualisée : la même base chaque mois (heures du contrat x 52 / 12, comme 151 h 67 pour 35 h), plus les heures faites
/// au-delà du contrat. Ta fiche dit si c'est ton cas. Pur.
enum ArgentMonthlyPay {
    /// Écart d'arrondi accepté sur les heures d'une fiche.
    static let toleranceMinutes: Double = 3

    static func minutes(weeklyHours: Double) -> Int {
        return Int((weeklyHours * 60 * 52 / 12).rounded())
    }

    /// Une fiche dont la base tombe sur les heures mensualisées du contrat. Sans salaire de base, les heures payées suffisent.
    static func isMonthly(_ slip: ArgentPayslip, weeklyHours: Double) -> Bool {
        if weeklyHours <= 0 { return false }
        let expected: Double = weeklyHours * 60 * 52 / 12
        if let rate = slip.rate, rate > 0, let base = slip.baseCents {
            return abs(Double(base) / 100 / rate * 60 - expected) <= toleranceMinutes
        }
        return slip.paidMinutes.map { abs(Double($0) - expected) <= toleranceMinutes } ?? false
    }

    /// Une seule fiche mensualisée chez cet employeur suffit : tomber juste par hasard ne se produit pas.
    static func isMonthly(_ data: ArgentPayslipData, employerKey: String, weeklyHours: Double) -> Bool {
        return data.slips.contains { $0.key.hasPrefix(employerKey + "|") && isMonthly($0.value, weeklyHours: weeklyHours) }
    }

    /// Vrai si le contrat couvre toute la période : un mois entamé ou quitté en route est payé au cas par cas.
    static func coversWhole(_ interval: DateInterval, start: Date, end: Date?, calendar: Calendar) -> Bool {
        if calendar.startOfDay(for: start) > interval.start { return false }
        guard let end = end else { return true }
        return ArgentPeriod.addDays(1, to: calendar.startOfDay(for: end), calendar: calendar) >= interval.end
    }

    /// Heures au-delà du contrat, semaine par semaine. Une semaine compte dans la période où elle finit.
    static func extraMinutes(job: ArgentJob, config: ArgentConfig, base: CalculationBase, weeklyHours: Double, interval: DateInterval,
                             now: Date, calendar: Calendar) -> Int {
        let quota: Int = Int((weeklyHours * 60).rounded())
        var total: Int = 0
        var start: Date = PayRules.weekStart(of: interval.start, calendar: calendar)
        while start < interval.end {
            let next: Date = ArgentPeriod.addDays(7, to: start, calendar: calendar)
            if next > interval.start && next <= interval.end {
                let week: ArgentEstimate = ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: config, base: base,
                                                                  interval: DateInterval(start: start, end: next), periodicPremiums: false,
                                                                  now: now, calendar: calendar)
                total += max(0, week.seconds / 60 - quota)
            }
            start = next
        }
        return total
    }

    /// Créneaux manqués sans solde ou pour maladie : la fiche les retire de la base.
    static func absentMinutes(job: ArgentJob, interval: DateInterval, now: Date) -> Int {
        return job.unpaidLeave.filter { (s: ShiftFact) -> Bool in
            s.start >= interval.start && s.start < interval.end && !job.sessions.contains(where: { $0.start < s.end && ($0.end ?? now) > s.start })
        }.reduce(0) { $0 + $1.minutes }
    }

    /// Le salaire d'une période d'un mois, nil si tu es payé à l'heure, si le contrat n'en couvre qu'un bout ou sans taux.
    static func statement(job: ArgentJob, config: ArgentConfig, base: CalculationBase, interval: DateInterval, now: Date,
                          calendar: Calendar) -> ArgentMonthlyStatement? {
        // Une semaine ou une année ne sont pas un salaire mensuel. 27 : février, moins l'heure d'été.
        let days: Double = interval.duration / 86_400
        guard config.isMonthly, days > 27, days < 32, let contract = job.contract(over: interval, calendar: calendar), contract.weeklyHours > 0,
              let rate = job.rate(on: ArgentPeriod.addDays(-1, to: interval.end, calendar: calendar), calendar: calendar) else { return nil }
        let done: ArgentEstimate = ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: config, base: base,
                                                          interval: interval, now: now, calendar: calendar)
        let extra: Int = extraMinutes(job: job, config: config, base: base, weeklyHours: contract.weeklyHours, interval: interval,
                                      now: now, calendar: calendar)
        let monthly: Int = minutes(weeklyHours: contract.weeklyHours)
        let absent: Int = min(monthly, absentMinutes(job: job, interval: interval, now: now))
        return ArgentMonthlyStatement(baseMinutes: monthly, extraMinutes: extra, absentMinutes: absent,
                                      estimate: expected(done, extraMinutes: extra, absentMinutes: absent, weeklyHours: contract.weeklyHours,
                                                         rate: rate, config: config))
    }

    /// La paie d'une période : le salaire du mois si tu es mensualisé, tes heures sinon. Une longue période additionne ses mois.
    /// Le seul calcul du mois, pour Paie, l'Accueil, les Outils, Stats et Demande-moi.
    static func estimate(job: ArgentJob, config: ArgentConfig, base: CalculationBase, interval: DateInterval, now: Date,
                         calendar: Calendar) -> ArgentEstimate {
        if let found = statement(job: job, config: config, base: base, interval: interval, now: now, calendar: calendar) { return found.estimate }
        guard interval.duration >= 32 * 86_400 else {
            return ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: config, base: base, interval: interval,
                                          now: now, calendar: calendar)
        }
        var total: ArgentEstimate = ArgentEstimate()
        var start: Date = interval.start
        while start < interval.end {
            let next: Date = ArgentPeriod.addMonths(1, to: ArgentPeriod.monthStart(start, calendar: calendar), calendar: calendar)
            let end: Date = min(next, interval.end)
            // Un mois à venir ne compte que s'il a déjà du planning.
            if start <= now || (!config.isMonthly && job.paid.contains(where: { $0.start >= start && $0.start < end })) {
                total = total + estimate(job: job, config: config, base: base, interval: DateInterval(start: start, end: end), now: now,
                                         calendar: calendar)
            }
            start = end
        }
        return total
    }

    /// L'estimation telle qu'une fiche mensualisée l'écrit : base fixe, puis heures en plus au taux normal et absences retirées.
    /// Majorations et primes inchangées.
    static func expected(_ done: ArgentEstimate, extraMinutes: Int, absentMinutes: Int, weeklyHours: Double, rate: Decimal,
                         config: ArgentConfig) -> ArgentEstimate {
        var result: ArgentEstimate = done
        let monthly: Int = minutes(weeklyHours: weeklyHours)
        let absent: Int = min(absentMinutes, monthly)
        result.seconds = (monthly + extraMinutes - absent) * 60
        result.unratedSeconds = 0
        result.baseGrossCents = PayMath.roundedCents(Decimal(monthly) * rate / 60)
        result.grossCents = result.baseGrossCents + PayMath.roundedCents(Decimal(extraMinutes - absent) * rate / 60)
            + done.majorationCents + done.premiumGrossCents
        result.netCents = config.net(result.grossCents) + done.premiumNetCents
        return result
    }
}
