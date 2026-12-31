import Foundation

/// Plusieurs jobs en même temps : la semaine se compare à la somme des contrats, Mon contrat à ses seules heures. Pur.
extension AppFacts {
    /// Un contrat par employeur ce jour-là, le plus ancien d'abord. Un vieux contrat resté sans date de fin ne compte que s'il a encore
    /// des heures autour de ce jour.
    func liveJobs(on day: Date, calendar: Calendar) -> [ContractFact] {
        let active: [ContractFact] = contracts(on: day, calendar: calendar).sorted { $0.start < $1.start }
        guard active.count > 1, let latest = active.last else { return active }
        var kept: [ContractFact] = []
        for c in active {
            // Un avenant remplace le contrat d'avant chez le même employeur.
            if active.contains(where: { $0.employerID == c.employerID && $0.start > c.start }) { continue }
            if c.id == latest.id || hasWork(c, around: day) { kept.append(c) }
        }
        return kept
    }

    /// Faux après la fin de ton contrat, quand aucun autre ne suit : l'habitude ne va pas plus loin.
    /// Sans contrat aujourd'hui, rien ne dit que tu arrêtes : vrai.
    func isHired(on day: Date, now: Date, calendar: Calendar) -> Bool {
        return !contracts(on: day, calendar: calendar).isEmpty || contracts(on: now, calendar: calendar).isEmpty
    }

    /// Ton dernier jour, quand tous tes contrats en ont un et que t'as rien bossé ni prévu après. Nil : ça continue.
    func lastDay() -> Date? {
        if contracts.isEmpty || contracts.contains(where: { $0.end == nil }) { return nil }
        guard let end = contracts.compactMap({ $0.end }).max() else { return nil }
        let after: Date = end.addingTimeInterval(86_400)
        if sessions.contains(where: { $0.activity == .work && $0.start > after }) || shifts.contains(where: { $0.activity == .work && $0.start > after }) { return nil }
        return end
    }

    /// Des créneaux proposés, sans le taf d'après ton dernier jour. Les cours restent.
    func whileHired(_ items: [HorPlanned], now: Date, calendar: Calendar) -> [HorPlanned] {
        return items.filter { $0.activity != .work || isHired(on: $0.start, now: now, calendar: calendar) }
    }

    private static let nearby: Double = 45 * 86_400

    private func hasWork(_ c: ContractFact, around day: Date) -> Bool {
        let from: Date = day.addingTimeInterval(-AppFacts.nearby)
        let to: Date = day.addingTimeInterval(AppFacts.nearby)
        func isHere(_ place: UUID?) -> Bool { return place.map { c.placeIDs.contains($0) } ?? false }
        if sessions.contains(where: { $0.activity == .work && $0.start >= from && $0.start < to && isHere($0.placeID) }) { return true }
        return shifts.contains { (s: ShiftFact) -> Bool in
            s.activity == .work && s.start >= from && s.start < to && ((s.employerID != nil && s.employerID == c.employerID) || isHere(s.placeID))
        }
    }

    /// Le contrat auquel comparer une semaine entière : le seul, ou la somme de tous. Un contrat sans heures rend la somme inconnue.
    func weekContract(on day: Date, calendar: Calendar) -> ContractFact? {
        let jobs: [ContractFact] = liveJobs(on: day, calendar: calendar)
        guard jobs.count > 1, let first = jobs.first, let latest = jobs.last else { return contract(on: day, calendar: calendar) }
        let isKnown: Bool = jobs.allSatisfy { $0.weeklyHours > 0 }
        let ends: [Date] = jobs.compactMap { $0.end }
        return ContractFact(id: latest.id, kind: latest.kind, start: first.start, end: ends.count == jobs.count ? ends.max() : nil,
                            weeklyHours: isKnown ? jobs.reduce(0) { $0 + $1.weeklyHours } : 0, placeIDs: jobs.flatMap { $0.placeIDs }, isSum: true)
    }

    /// Les données d'un seul job : ses sessions, ses créneaux, ses congés. Les cours restent. Un seul job : rien ne change.
    func only(_ contract: ContractFact, on day: Date, calendar: Calendar) -> AppFacts {
        return liveJobs(on: day, calendar: calendar).count < 2 ? self : own(contract, calendar: calendar)
    }

    /// Les jobs en cours, plus ceux finis pendant la période avec des heures dedans.
    func jobs(during period: DateInterval?, now: Date, calendar: Calendar) -> [ContractFact] {
        let live: [ContractFact] = liveJobs(on: now, calendar: calendar)
        guard let period = period else { return live }
        var ended: [ContractFact] = []
        for c in contracts.sorted(by: { $0.start > $1.start }) {
            guard let end = c.end, calendar.startOfDay(for: end) < calendar.startOfDay(for: now), end >= period.start, c.start < period.end else { continue }
            if (live + ended).contains(where: { $0.employerID == c.employerID }) { continue }
            let hasHours: Bool = sessions.contains { (s: SessionFact) -> Bool in
                s.activity == .work && s.start >= period.start && s.start < period.end
                    && ArgentWorkedRules.isPaid(place: s.placeID, start: s.start, by: c, among: contracts, calendar: calendar)
            }
            if hasHours { ended.append(c) }
        }
        return ended.reversed() + live
    }

    /// Les données d'un seul employeur, coupées des autres.
    func own(_ contract: ContractFact, calendar: Calendar) -> AppFacts {
        var kept: AppFacts = self
        kept.contracts = contracts.filter { $0.employerID == contract.employerID }
        kept.employers = employers.filter { $0.id == contract.employerID }
        kept.leaves = leaves.filter { $0.employerID == nil || $0.employerID == contract.employerID }
        kept.sessions = sessions.filter { (s: SessionFact) -> Bool in
            if s.activity != .work { return true }
            return ArgentWorkedRules.isPaid(place: s.placeID, start: s.start, by: contract, among: contracts, calendar: calendar)
        }
        kept.shifts = shifts.filter { (s: ShiftFact) -> Bool in
            if s.activity != .work { return true }
            if let employer = s.employerID { return employer == contract.employerID }
            return s.placeID.map { contract.placeIDs.contains($0) } ?? false
        }
        return kept
    }
}
