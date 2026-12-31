import Foundation

/// « Non, c'est fini » : la question ne revient plus pour ce contrat.
enum ContractEndedAnswers {
    static let key: String = "plt.contract.finished"

    static func decode(_ raw: String) -> Set<UUID> {
        return Set(raw.split(separator: "\n").compactMap { UUID(uuidString: String($0)) })
    }

    static func adding(_ id: UUID, to raw: String) -> String {
        return (raw.split(separator: "\n").map { String($0) } + [id.uuidString]).suffix(60).joined(separator: "\n")
    }

    static func load(_ defaults: UserDefaults = UserDefaults.standard) -> Set<UUID> { return decode(defaults.string(forKey: key) ?? "") }
}

/// Un contrat à date de fin, terminé, alors que tu travailles toujours au même endroit : il a sûrement été renouvelé. Pur.
enum ContractContinuation {
    struct Found: Equatable {
        let contract: ContractFact
        let end: Date
        /// Premier taf fait, ou à venir, après la fin.
        let firstWork: Date
        /// Dernier taf de la même série, et où : la mission suivante se remplit avec.
        var lastWork: Date? = nil
        var placeID: UUID? = nil

        var isMission: Bool { return contract.kind == .interim }
    }

    /// Trois jours sans taf : la mission d'après est une autre.
    private static let missionGap: TimeInterval = 4 * 86_400

    /// Le contrat à prolonger, nil si rien ne prouve que ça continue ou si la suite est déjà notée.
    static func find(facts: AppFacts, now: Date, calendar: Calendar, finished: Set<UUID> = []) -> Found? {
        let today: Date = calendar.startOfDay(for: now)
        let ended: [ContractFact] = facts.contracts.filter { (c: ContractFact) -> Bool in
            guard c.kind != .cdi, !finished.contains(c.id), let end = c.end else { return false }
            return calendar.startOfDay(for: end) < today && !hasNext(c, end: end, facts: facts)
        }
        for contract in ended.sorted(by: { ($0.end ?? .distantPast) > ($1.end ?? .distantPast) }) {
            guard let end = contract.end, let after = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)),
                  let first = firstWork(contract, after: after, facts: facts) else { continue }
            let run: (last: Date, place: UUID?) = series(from: first, facts: facts)
            return Found(contract: contract, end: end, firstWork: first, lastWork: run.last, placeID: run.place)
        }
        return nil
    }

    private static func hasNext(_ contract: ContractFact, end: Date, facts: AppFacts) -> Bool {
        return facts.contracts.contains { (c: ContractFact) -> Bool in
            c.id != contract.id && c.employerID == contract.employerID && (c.end.map { $0 > end } ?? true)
        }
    }

    private static func series(from first: Date, facts: AppFacts) -> (last: Date, place: UUID?) {
        let done: [(Date, UUID?)] = facts.sessions.filter { $0.activity == .work && $0.isConfirmed && $0.start >= first }.map { ($0.start, $0.placeID) }
        let planned: [(Date, UUID?)] = facts.shifts.filter { $0.activity == .work && $0.start >= first }.map { ($0.start, $0.placeID) }
        var last: Date = first
        var place: UUID? = nil
        for one in (done + planned).sorted(by: { $0.0 < $1.0 }) {
            if one.0.timeIntervalSince(last) > missionGap { break }
            if let there = one.1, let known = place, there != known { break }
            place = place ?? one.1
            last = one.0
        }
        return (last, place)
    }

    /// Une session confirmée ou un créneau prévu, au lieu du contrat. En intérim, la mission d'après est souvent ailleurs. Sans lieu rattaché, seulement s'il n'y a qu'un employeur.
    private static func firstWork(_ contract: ContractFact, after: Date, facts: AppFacts) -> Date? {
        let isOnlyEmployer: Bool = Set(facts.contracts.map { $0.employerID }).count <= 1
        func isHere(_ place: UUID?, employer: UUID?) -> Bool {
            if let employer = employer { return employer == contract.employerID }
            if let place = place, contract.kind == .interim { return !facts.contracts.contains { $0.id != contract.id && ($0.end.map { $0 >= after } ?? true) && $0.placeIDs.contains(place) } }
            if let place = place, !contract.placeIDs.isEmpty { return contract.placeIDs.contains(place) }
            return isOnlyEmployer
        }
        let done: Date? = facts.sessions.first { $0.activity == .work && $0.isConfirmed && $0.start >= after && isHere($0.placeID, employer: nil) }?.start
        let planned: Date? = facts.shifts.first { $0.activity == .work && $0.start >= after && isHere($0.placeID, employer: $0.employerID) }?.start
        return [done, planned].compactMap { $0 }.min()
    }
}
