import Foundation

/// Un contrat à date de fin, terminé, alors que tu travailles toujours au même endroit : il a sûrement été renouvelé. Pur.
enum ContractContinuation {
    struct Found: Equatable {
        let contract: ContractFact
        let end: Date
        /// Premier taf fait, ou à venir, après la fin.
        let firstWork: Date
    }

    /// Le contrat à prolonger, nil si rien ne prouve que ça continue ou si la suite est déjà notée.
    static func find(facts: AppFacts, now: Date, calendar: Calendar) -> Found? {
        let today: Date = calendar.startOfDay(for: now)
        let ended: [ContractFact] = facts.contracts.filter { (c: ContractFact) -> Bool in
            guard c.kind != .cdi, let end = c.end else { return false }
            return calendar.startOfDay(for: end) < today && !hasNext(c, end: end, facts: facts)
        }
        for contract in ended.sorted(by: { ($0.end ?? .distantPast) > ($1.end ?? .distantPast) }) {
            guard let end = contract.end, let after = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)),
                  let first = firstWork(contract, after: after, facts: facts) else { continue }
            return Found(contract: contract, end: end, firstWork: first)
        }
        return nil
    }

    private static func hasNext(_ contract: ContractFact, end: Date, facts: AppFacts) -> Bool {
        return facts.contracts.contains { (c: ContractFact) -> Bool in
            c.id != contract.id && c.employerID == contract.employerID && (c.end.map { $0 > end } ?? true)
        }
    }

    /// Une session confirmée ou un créneau prévu, au lieu du contrat. Sans lieu rattaché, seulement s'il n'y a qu'un employeur.
    private static func firstWork(_ contract: ContractFact, after: Date, facts: AppFacts) -> Date? {
        let isOnlyEmployer: Bool = Set(facts.contracts.map { $0.employerID }).count <= 1
        func isHere(_ place: UUID?, employer: UUID?) -> Bool {
            if let employer = employer { return employer == contract.employerID }
            if let place = place, !contract.placeIDs.isEmpty { return contract.placeIDs.contains(place) }
            return isOnlyEmployer
        }
        let done: Date? = facts.sessions.first { $0.activity == .work && $0.isConfirmed && $0.start >= after && isHere($0.placeID, employer: nil) }?.start
        let planned: Date? = facts.shifts.first { $0.activity == .work && $0.start >= after && isHere($0.placeID, employer: $0.employerID) }?.start
        return [done, planned].compactMap { $0 }.min()
    }
}
