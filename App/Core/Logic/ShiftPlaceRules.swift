import Foundation

/// Un planning photo ne dit pas où tu travailles. Le lieu vient de ton contrat, de ton seul taf, ou de là où tu vas toujours. Pur.
enum ShiftPlaceRules {
    /// Sessions de taf regardées, et part du même lieu demandée quand tu as plusieurs lieux de taf.
    static let recentCount: Int = 20
    static let usualShare: Double = 0.8
    static let minimumSessions: Int = 5

    /// Lieu d'un créneau de taf sans lieu. nil : plusieurs réponses possibles, on ne choisit pas.
    static func place(for shift: ShiftFact, facts: AppFacts, calendar: Calendar) -> UUID? {
        let known: Set<UUID> = Set(facts.places.map { $0.id })
        // Un lieu supprimé depuis ne dit plus rien : le créneau retrouve son lieu comme s'il n'en avait pas.
        guard shift.activity == .work, !(shift.placeID.map { known.contains($0) } ?? false) else { return shift.placeID }
        let active: [ContractFact] = facts.contracts.filter { (c: ContractFact) -> Bool in
            if let employer = shift.employerID, c.employerID != employer { return false }
            let ends: Bool = c.end.map { calendar.startOfDay(for: $0).addingTimeInterval(86_400) <= shift.start } ?? false
            return calendar.startOfDay(for: c.start) <= shift.start && !ends
        }
        let written: Set<UUID> = Set(active.flatMap { $0.placeIDs }).intersection(known)
        if written.count == 1 { return written.first }
        let work: [UUID] = facts.places.filter { $0.type == .taf && (written.isEmpty || written.contains($0.id)) }.map { $0.id }
        if work.count == 1 { return work.first }
        return usual(among: work, facts: facts)
    }

    private static func usual(among work: [UUID], facts: AppFacts) -> UUID? {
        let recent: [UUID] = facts.sessions.filter { $0.activity == .work }.sorted { $0.start > $1.start }
            .compactMap { $0.placeID }.prefix(recentCount).map { $0 }
        guard recent.count >= minimumSessions else { return nil }
        return work.first { (id: UUID) -> Bool in
            Double(recent.filter { $0 == id }.count) >= usualShare * Double(recent.count)
        }
    }
}

extension AppFacts {
    /// Le planning avec le lieu de chaque créneau de taf, quand il n'y a pas de doute.
    func withShiftPlaces(calendar: Calendar = Calendar.current) -> AppFacts {
        let known: Set<UUID> = Set(places.map { $0.id })
        guard shifts.contains(where: { $0.activity == .work && !($0.placeID.map { known.contains($0) } ?? false) }) else { return self }
        var result: AppFacts = self
        result.shifts = shifts.map { (shift: ShiftFact) -> ShiftFact in
            var filled: ShiftFact = shift
            filled.placeID = ShiftPlaceRules.place(for: shift, facts: self, calendar: calendar)
            return filled
        }
        return result
    }
}
