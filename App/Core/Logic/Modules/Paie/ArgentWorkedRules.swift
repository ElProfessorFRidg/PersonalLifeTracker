import Foundation

/// Ce qu'un contrat paie : ses sessions, et les créneaux passés pendant un congé payé. Pur, partagé par Paie, Stats et les outils Argent.
enum ArgentWorkedRules {
    /// Chaque session est payée par un seul employeur. Le lieu d'un contrat décide. Un lieu que personne ne réclame (supprimé puis remis,
    /// planning en photo, saisie rapide) va à ton seul employeur de ce jour-là, sinon à un seul des deux :
    /// jamais deux fois, jamais zéro.
    static func isPaid(place: UUID?, start: Date, by contract: ContractFact, among contracts: [ContractFact], calendar: Calendar) -> Bool {
        if let place = place, contract.placeIDs.contains(place) { return true }
        let day: Date = calendar.startOfDay(for: start)
        func isLive(_ c: ContractFact) -> Bool {
            return calendar.startOfDay(for: c.start) <= day && (c.end.map { calendar.startOfDay(for: $0) >= day } ?? true)
        }
        func isMine(_ c: ContractFact) -> Bool { return c.id == contract.id || c.employerID == contract.employerID }
        if let place = place {
            let owners: [ContractFact] = contracts.filter { $0.placeIDs.contains(place) }
            if owners.contains(where: { isMine($0) }) { return true }
            if owners.contains(where: { isLive($0) }) { return false }
            // Le lieu d'un job fini n'est pas celui d'un job d'avant ou d'après qui a les siens.
            if !owners.isEmpty && !contract.placeIDs.isEmpty { return false }
        }
        if !contracts.contains(where: { !isMine($0) && isLive($0) }) { return true }
        // Plusieurs employeurs possibles : celui qui n'a pas de lieu, sinon le dernier commencé, comme partout dans l'app.
        let live: [ContractFact] = contracts.filter { isLive($0) }
        let open: [ContractFact] = live.filter { (c: ContractFact) -> Bool in !contracts.contains { $0.employerID == c.employerID && !$0.placeIDs.isEmpty } }
        let taker: ContractFact? = (open.isEmpty ? live : open).max { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        return taker.map { isMine($0) } ?? false
    }

    /// Créneaux déjà commencés qui tombaient sur un congé payé, sans session à la place : ils gardent leur paie une fois le jour passé.
    /// Une semaine de congé sans aucun créneau noté (personne ne te fait un planning quand t'es pas là) vaut les heures du contrat,
    /// réparties du lundi au samedi. Estimation.
    static func paidLeave(shifts: [ShiftFact], leaves: [LeaveFact], employerID: UUID?, history: [ContractFact] = [], sessions: [PaySessionInput], now: Date,
                          calendar: Calendar) -> [PaySessionInput] {
        let paid: [LeaveFact] = leaves.filter {
            $0.isPaid && ($0.employerID == nil || $0.employerID == employerID)
        }
        if paid.isEmpty { return [] }
        let known: [PaySessionInput] = shifts
            .filter { (s: ShiftFact) -> Bool in
                s.activity == .work && s.end > s.start && s.start <= now && (s.employerID == nil || s.employerID == employerID)
                    && PlanningWeekRules.isOnLeave(s, leaves: paid, calendar: calendar)
                    && !sessions.contains(where: { $0.start < s.end && ($0.end ?? now) > s.start })
            }
            .map { PaySessionInput(id: $0.id, start: $0.start, end: $0.end, isAbsence: true) }
        return known + withoutPlanning(shifts: shifts, leaves: paid, employerID: employerID, history: history, sessions: sessions, now: now, calendar: calendar)
    }

    private static func withoutPlanning(shifts: [ShiftFact], leaves: [LeaveFact], employerID: UUID?, history: [ContractFact], sessions: [PaySessionInput],
                                        now: Date, calendar: Calendar) -> [PaySessionInput] {
        var days: Set<Date> = []
        for one in leaves {
            var day: Date = calendar.startOfDay(for: one.startDay)
            let last: Date = min(calendar.startOfDay(for: one.endDay), now)
            while day <= last && days.count < 400 {
                days.insert(day)
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? last.addingTimeInterval(1)
            }
        }
        var planned: Set<Date> = []
        for s in shifts where s.activity == .work && (s.employerID == nil || s.employerID == employerID) {
            planned.insert(PayRules.weekStart(of: s.start, calendar: calendar))
        }
        let worked: Set<Date> = Set(sessions.map { calendar.startOfDay(for: $0.start) })
        return days.sorted().compactMap { (day: Date) -> PaySessionInput? in
            if calendar.component(.weekday, from: day) == 1 || worked.contains(day) || planned.contains(PayRules.weekStart(of: day, calendar: calendar)) { return nil }
            guard let contract = history.last(where: { calendar.startOfDay(for: $0.start) <= day && ($0.end.map { calendar.startOfDay(for: $0) >= day } ?? true) }),
                  contract.weeklyHours > 0, let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) else { return nil }
            let end: Date = start.addingTimeInterval((contract.weeklyHours * 600).rounded())
            // L'heure « choisie » est l'exacte : ces heures-là ne s'arrondissent pas.
            return PaySessionInput(start: start, end: end, chosenStart: start, chosenEnd: end, isAbsence: true)
        }
    }
}
