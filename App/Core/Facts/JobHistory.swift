import Foundation

/// Un renouvellement, un passage en CDI ou un avenant ajoute un contrat : le job, lui, continue. Son début, sa fin et ses taux se lisent sur toute la suite. Pur.
enum JobHistory {
    /// Un week-end entre deux contrats ne coupe rien.
    static let gapDays: Int = 3

    /// Les contrats du même employeur, le plus ancien d'abord. Un stage reste à part.
    static func own(_ contract: ContractFact, in contracts: [ContractFact]) -> [ContractFact] {
        return contracts.filter { (one: ContractFact) -> Bool in
            one.id == contract.id || (one.employerID != nil && one.employerID == contract.employerID && (one.kind == .stage) == (contract.kind == .stage))
        }.sorted { $0.start < $1.start }
    }

    /// Le contrat étendu à toute sa suite : premier jour du premier, dernier jour du dernier. Heures, taux et type restent les siens.
    /// `sameKind` : la dernière paie se compte sur un même type de contrat, et chaque mission d'intérim a la sienne.
    static func whole(_ contract: ContractFact, in contracts: [ContractFact], sameKind: Bool = false, calendar: Calendar) -> ContractFact {
        if sameKind && contract.kind == .interim { return contract }
        let list: [ContractFact] = own(contract, in: contracts).filter { !sameKind || $0.kind == contract.kind }
        guard let here = list.firstIndex(where: { $0.id == contract.id }) else { return contract }
        func follows(_ next: ContractFact, _ end: Date?) -> Bool {
            guard let end = end else { return true }
            let gap: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: end), to: calendar.startOfDay(for: next.start)).day ?? 99
            return gap <= gapDays
        }
        var result: ContractFact = contract
        for one in list[..<here].reversed() {
            if !follows(ContractFact(start: result.start), one.end) { break }
            result.start = one.start
        }
        for one in list[(here + 1)...] {
            guard let end = result.end else { break }
            if !follows(one, end) { break }
            result.end = one.end.map { max($0, end) }
        }
        return result
    }

    /// Les taux de tout le job : un contrat renouvelé n'efface pas ce que valaient les heures d'avant.
    static func rates(of contract: ContractFact, in contracts: [ContractFact], rates: [RateFact], calendar: Calendar) -> [PayRateEntry] {
        let list: [ContractFact] = own(contract, in: contracts)
        var result: [PayRateEntry] = []
        for (index, one) in list.enumerated() {
            let dated: [PayRateEntry] = rates.filter { $0.contractID == one.id }.map { PayRateEntry(effectiveDate: $0.effective, hourlyGross: PayMath.decimal($0.hourlyGross)) }
            let known: [PayRateEntry] = PayRateRules.entries(dated: dated, contractRate: one.hourlyGross, contractStart: one.start, calendar: calendar)
            let next: Date? = index + 1 < list.count ? calendar.startOfDay(for: list[index + 1].start) : nil
            result += known.filter { (entry: PayRateEntry) -> Bool in next.map { calendar.startOfDay(for: entry.effectiveDate) < $0 } ?? true }
        }
        return result.sorted { $0.effectiveDate < $1.effectiveDate }
    }
}

extension AppFacts {
    /// Le job en cours ce jour-là, du premier contrat au dernier : son ancienneté et sa vraie fin.
    func job(on day: Date, calendar: Calendar) -> ContractFact? {
        return contract(on: day, calendar: calendar).map { JobHistory.whole($0, in: contracts, calendar: calendar) }
    }
}
