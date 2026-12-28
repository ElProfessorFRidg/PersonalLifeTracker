import Foundation

/// La gratification : ce qu'un stage de plus de deux mois doit payer au minimum. Pur.
/// Service-public F32131 et F16734, plafond 2027 sur boss.gouv.fr, lus le 25 décembre 2026. Une alternance est un salaire : rien ici.
struct InternPay: Equatable {
    static let source: ContratSource = ContratSource(title: "Gratification de stage (service-public F32131)",
                                                     url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F32131")
    /// Au-delà, le stage est payé même s'il est coupé en morceaux.
    static let thresholdMinutes: Int = 308 * 60

    /// 15 % du plafond horaire de la sécurité sociale : 29 € en 2025, 30 € en 2026 et 2027.
    static func rateCents(on day: Date, calendar: Calendar) -> Int {
        return calendar.component(.year, from: day) <= 2025 ? 435 : 450
    }

    let doneMinutes: Int
    /// Ce que le stage fera en tout, quand sa fin est connue.
    let totalMinutes: Int
    let doneCents: Int
    let monthCents: Int
    let rateCents: Int
    /// Le stage doit être payé, depuis son premier jour.
    let isDue: Bool

    static func current(_ facts: AppFacts, now: Date, calendar: Calendar) -> ContractFact? {
        return facts.contracts.filter { $0.kind == .stage && $0.start <= now }.max { $0.start < $1.start }
    }

    static func of(_ contract: ContractFact, facts: AppFacts, now: Date, calendar: Calendar) -> InternPay {
        let start: Date = calendar.startOfDay(for: contract.start)
        let end: Date? = contract.end.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        func isHere(_ place: UUID?) -> Bool { return contract.placeIDs.isEmpty || place.map { contract.placeIDs.contains($0) } ?? true }
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        var (seconds, cents, monthCents): (Int, Double, Double) = (0, 0, 0)
        for s in facts.sessions where s.activity == .work && s.isConfirmed && isHere(s.placeID) && s.start >= start && s.start < (end ?? Date.distantFuture) {
            let done: Int = s.countedSeconds(base: facts.base, now: now, calendar: calendar)
            let earned: Double = Double(done) / 3600 * Double(rateCents(on: s.start, calendar: calendar))
            seconds += done
            cents += earned
            if month.contains(s.start) { monthCents += earned }
        }
        let minutes: Int = seconds / 60
        let lasts: Bool = calendar.date(byAdding: .month, value: 2, to: start).map { (limit: Date) -> Bool in (end ?? now) > limit } ?? false
        let planned: Int = end.map { (last: Date) -> Int in
            let days: Int = calendar.dateComponents([.day], from: start, to: last).day ?? 0
            return Int((Double(days) / 7 * contract.weeklyHours * 60).rounded())
        } ?? 0
        return InternPay(doneMinutes: minutes, totalMinutes: max(minutes, planned), doneCents: Int(cents.rounded()), monthCents: Int(monthCents.rounded()),
                         rateCents: rateCents(on: now, calendar: calendar), isDue: lasts || max(minutes, planned) > thresholdMinutes)
    }
}
