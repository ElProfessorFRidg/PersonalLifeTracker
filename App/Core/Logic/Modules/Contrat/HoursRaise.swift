import Foundation

/// À temps partiel, deux heures de plus que le contrat en moyenne sur douze semaines : le contrat passe à cette durée.
/// Article L3123-13, relu le 25 décembre 2026. Un accord collectif peut allonger la période : « À vérifier ». Pur.
struct HoursRaise: Equatable {
    static let source: ContratSource = ContratSource(title: "Code du travail, L3123-13",
                                                     url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000033020045")
    static let weeksNeeded: Int = 12
    static let window: Int = 15
    static let extraMinutes: Int = 120
    /// Avant un mois, une moyenne ne dit rien.
    static let earliest: Int = 4
    private static let fullTimeMinutes: Int = 2100

    let contractMinutes: Int
    /// Minutes de chaque semaine finie, de la plus ancienne à la plus récente.
    let weeks: [Int]

    var averageMinutes: Int { return weeks.isEmpty ? 0 : weeks.reduce(0, +) / weeks.count }
    var isDue: Bool { return weeks.count >= HoursRaise.weeksNeeded }

    /// Nil tant que la moyenne ne dépasse pas le contrat de deux heures.
    static func of(_ facts: AppFacts, contract: ContractFact, now: Date, calendar: Calendar) -> HoursRaise? {
        let planned: Int = Int((contract.weeklyHours * 60).rounded())
        guard planned > 0, planned < fullTimeMinutes, contract.kind != .stage, contract.kind != .apprentissage else { return nil }
        if let end = contract.end, calendar.startOfDay(for: end) < calendar.startOfDay(for: now) { return nil }
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        // Un renouvellement aux mêmes heures ne remet pas le compte à zéro, un avenant si.
        let same: [ContractFact] = JobHistory.chain(contract, in: facts.contracts, calendar: calendar).prefix { $0.start <= contract.start }.reversed().prefix { $0.weeklyHours == contract.weeklyHours }
        let first: Date = calendar.startOfDay(for: same.last?.start ?? contract.start)
        let mondays: [Date] = (1...window).compactMap { calendar.date(byAdding: .day, value: -7 * $0, to: monday) }.filter { $0 >= first }.reversed()
        guard let oldest = mondays.first, mondays.count >= earliest else { return nil }
        var minutes: [Date: Int] = [:]
        for s in facts.sessions where s.activity == .work && s.isConfirmed && s.end != nil && s.start >= oldest && s.start < monday {
            if !ArgentWorkedRules.isPaid(place: s.placeID, start: s.start, by: contract, among: facts.contracts, calendar: calendar) { continue }
            minutes[PlanningRules.weekStart(for: s.start, calendar: calendar), default: 0] += s.countedMinutes(base: facts.base, now: now, calendar: calendar)
        }
        // Douze de suite, ou douze parmi quinze quand un congé a coupé la période.
        let worked: [Date] = mondays.filter { (day: Date) -> Bool in
            let after: Date = calendar.date(byAdding: .day, value: 7, to: day) ?? day
            return !facts.leaves.contains { ($0.employerID == nil || $0.employerID == contract.employerID) && $0.startDay < after && $0.endDay >= day }
        }
        let options: [HoursRaise] = [mondays, worked].filter { $0.count >= earliest }.map { (list: [Date]) -> HoursRaise in
            HoursRaise(contractMinutes: planned, weeks: list.suffix(weeksNeeded).map { minutes[$0] ?? 0 })
        }
        return options.filter { $0.averageMinutes >= planned + extraMinutes }.max { ($0.weeks.count, $0.averageMinutes) < ($1.weeks.count, $1.averageMinutes) }
    }

    /// Le contrat suivi par l'app.
    static func current(_ facts: AppFacts, now: Date, calendar: Calendar) -> HoursRaise? {
        let spans: [ContractSpan] = facts.contracts.map { ContractSpan(id: $0.id, start: $0.start, end: $0.end) }
        return ContractRules.followedIndex(in: spans, at: now, calendar: calendar).flatMap { of(facts, contract: facts.contracts[$0], now: now, calendar: calendar) }
    }

    /// Une fois par durée atteinte, à l'heure près.
    static func nudge(_ facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let raise = current(facts, now: now, calendar: calendar), raise.isDue else { return nil }
        return ModuleNudge(id: "contract_hours-raise-\(raise.contractMinutes)-\(raise.averageMinutes / 60)", moduleID: "contract_hours", priority: 72,
                           symbol: "arrow.up.forward.circle.fill", title: "Ton contrat devrait passer à \(Formatting.duration(minutes: raise.averageMinutes))",
                           message: "Ta moyenne sur \(weeksNeeded) semaines")
    }
}
