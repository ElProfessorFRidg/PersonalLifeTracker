import Foundation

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
