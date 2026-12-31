import Foundation

/// Le chômage après ce contrat : as-tu assez travaillé ? Pur.
/// Unédic et service-public A18888, relus le 26 décembre 2026 : 108 jours en 24 mois pour un premier droit, depuis avril 2026.
/// Une semaine entière sous contrat compte cinq jours, même à 10 h par semaine ; un stage ne compte pas.
struct JobLossRight: Equatable {
    static let source: ContratSource = ContratSource(title: "Premier droit au chômage (service-public A18888)",
                                                     url: "https://www.service-public.gouv.fr/particuliers/actualites/A18888")
    static let neededDays: Int = 108
    /// Si tu as déjà touché le chômage.
    static let usualDays: Int = 130

    let days: Int
    /// Dernier jour du contrat.
    let lastDay: Date
    /// Le jour où le compte y est. Nil s'il n'y est pas à la fin.
    let reached: Date?
    /// Une démission n'ouvre pas de droit, sauf exceptions.
    let isResignation: Bool

    var isEnough: Bool { return days >= JobLossRight.neededDays }
    var missingDays: Int { return max(0, JobLossRight.neededDays - days) }

    static func of(contracts: [ContractFact], leaving: ContractFact, lastDay: Date, leavesEarly: Bool, calendar: Calendar) -> JobLossRight? {
        guard leaving.kind != .stage else { return nil }
        let last: Date = calendar.startOfDay(for: lastDay)
        guard let from = calendar.date(byAdding: .month, value: -24, to: last) else { return nil }
        let first: Date = ArgentPeriod.addDays(1, to: from, calendar: calendar)
        let spans: [(start: Date, end: Date)] = contracts.filter { $0.kind != .stage }.map { (c: ContractFact) -> (start: Date, end: Date) in
            let end: Date = c.id == leaving.id ? last : min(last, c.end.map { calendar.startOfDay(for: $0) } ?? last)
            return (max(first, calendar.startOfDay(for: c.start)), end)
        }.filter { $0.start <= $0.end }
        var total: Int = 0
        var reached: Date? = nil
        if var day = spans.map({ $0.start }).min() {
            var monday: Date = PlanningRules.weekStart(for: day, calendar: calendar)
            var week: Int = 0
            while day <= last {
                let own: Date = PlanningRules.weekStart(for: day, calendar: calendar)
                if own != monday { (monday, week) = (own, 0) }
                if week < 5 && spans.contains(where: { $0.start <= day && $0.end >= day }) {
                    week += 1
                    total += 1
                    if total == neededDays { reached = day }
                }
                day = ArgentPeriod.addDays(1, to: day, calendar: calendar)
            }
        }
        return JobLossRight(days: total, lastDay: last, reached: reached, isResignation: leavesEarly || !LeavingJob.hasTerm(leaving.kind))
    }
}
