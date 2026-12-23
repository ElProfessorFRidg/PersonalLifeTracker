import Foundation

/// Ce qu'un contrat paie : ses sessions, et les créneaux passés pendant un congé payé. Pur, partagé par Paie, Stats et les outils Argent.
enum ArgentWorkedRules {
    /// Une session sans lieu (planning importé en photo, saisie rapide) est payée par ce contrat s'il est ton seul employeur ce jour-là.
    /// Sans ça, elle compterait dans Mon contrat et pas dans la Paie.
    static func isPaid(place: UUID?, start: Date, by contract: ContractFact, among contracts: [ContractFact], calendar: Calendar) -> Bool {
        if contract.placeIDs.isEmpty { return true }
        if let place = place { return contract.placeIDs.contains(place) }
        let day: Date = calendar.startOfDay(for: start)
        return !contracts.contains { (c: ContractFact) -> Bool in
            if c.id == contract.id || c.employerID == contract.employerID { return false }
            return calendar.startOfDay(for: c.start) <= day && (c.end.map { calendar.startOfDay(for: $0) >= day } ?? true)
        }
    }

    /// Créneaux déjà commencés qui tombaient sur un congé payé, sans session à la place : ils gardent leur paie une fois le jour passé.
    static func paidLeave(shifts: [ShiftFact], leaves: [LeaveFact], employerID: UUID?, sessions: [PaySessionInput], now: Date,
                          calendar: Calendar) -> [PaySessionInput] {
        let paid: [LeaveFact] = leaves.filter {
            $0.kind == LeaveKindChoice.paid.rawValue && ($0.employerID == nil || $0.employerID == employerID)
        }
        if paid.isEmpty { return [] }
        return shifts
            .filter { (s: ShiftFact) -> Bool in
                s.activity == .work && s.end > s.start && s.start <= now && (s.employerID == nil || s.employerID == employerID)
                    && PlanningWeekRules.isOnLeave(s, leaves: paid, calendar: calendar)
                    && !sessions.contains(where: { $0.start < s.end && ($0.end ?? now) > s.start })
            }
            .map { PaySessionInput(id: $0.id, start: $0.start, end: $0.end) }
    }
}
