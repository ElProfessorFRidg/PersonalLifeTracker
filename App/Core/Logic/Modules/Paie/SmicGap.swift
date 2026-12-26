import Foundation

/// Ce qui manque quand ton taux est resté sous le SMIC. Pur, en brut.
/// Stage et alternance ont un autre minimum : rien n'est réclamé pour eux. Lu le 25 décembre 2026.
struct SmicGap: Equatable {
    let grossCents: Int
    /// Ton taux et le SMIC d'aujourd'hui, en centimes.
    let rateCents: Int
    let smicCents: Int

    /// L'action en rappel de salaire remonte à trois ans (article L3245-1).
    static let years: Int = 3

    static func applies(to kind: ContractKind?) -> Bool { return kind != .stage && kind != .apprentissage }

    /// `override` : le SMIC que tu as saisi toi-même.
    /// Avant 18 ans : 80 % du SMIC, puis 90 % à 17 ans (article D3231-3). Six mois dans le métier donnent le SMIC entier, l'app ne le sait pas.
    static func floor(on day: Date, birth: Date?, override: Double = 0, calendar: Calendar) -> Decimal? {
        guard let smic = SmicReference.hourlyGross(on: day, override: override, calendar: calendar) else { return nil }
        let age: Int = birth.map { ContratAge.age(birth: $0, on: day, calendar: calendar) } ?? 18
        return age >= 18 ? smic : Decimal(PayMath.roundedCents(smic * (age < 17 ? 80 : 90) / 100)) / 100
    }

    /// Ton employeur a suivi le SMIC, mais pas le taux noté ici : les taux à écrire, à chaque date où le tien était dessous.
    static func corrections(_ rates: [PayRateEntry], birth: Date?, override: Double = 0, now: Date, calendar: Calendar) -> [PayRateEntry] {
        guard let first = rates.map({ $0.effectiveDate }).min() else { return [] }
        let raises: [Date] = PayRateRules.smicEntries(contractStart: first, calendar: calendar).map { $0.effectiveDate }
        let days: [Date] = Set((rates.map { $0.effectiveDate } + raises).map { calendar.startOfDay(for: $0) }).sorted()
        return days.compactMap { (day: Date) -> PayRateEntry? in
            guard day <= now, let paid = PayCalculator.rate(on: day, rates: rates, calendar: calendar),
                  let legal = floor(on: day, birth: birth, override: override, calendar: calendar), paid < legal else { return nil }
            return PayRateEntry(effectiveDate: day, hourlyGross: legal)
        }
    }

    static func of(_ job: ArgentJob, base: CalculationBase, birth: Date?, override: Double = 0, now: Date, calendar: Calendar) -> SmicGap? {
        guard applies(to: job.contract?.kind), let rate = PayRateRules.current(job.rates, on: now, calendar: calendar),
              let smic = floor(on: now, birth: birth, override: override, calendar: calendar), rate.hourlyGross < smic else { return nil }
        let oldest: Date = calendar.date(byAdding: .year, value: -years, to: now) ?? now
        var missing: Decimal = 0
        for s in job.sessions where s.isConfirmed && s.end != nil && s.start >= oldest {
            guard let paid = PayCalculator.rate(on: s.start, rates: job.rates, calendar: calendar),
                  let legal = floor(on: s.start, birth: birth, override: override, calendar: calendar), paid < legal else { continue }
            let seconds: Int = SessionDurations.worked(base: base, start: s.start, end: s.end, chosenStart: s.chosenStart, chosenEnd: s.chosenEnd,
                                                       unpaid: s.unpaid, now: now, calendar: calendar).seconds
            missing += (legal - paid) * Decimal(seconds) / 3600
        }
        return SmicGap(grossCents: PayMath.roundedCents(missing), rateCents: PayMath.roundedCents(rate.hourlyGross), smicCents: PayMath.roundedCents(smic))
    }
}
