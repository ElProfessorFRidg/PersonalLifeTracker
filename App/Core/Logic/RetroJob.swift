import Foundation

/// Un contrat raconté en entier, du premier au dernier service. Pur.
enum RetroJob {
    /// L'Accueil le propose aussi longtemps qu'il dit au revoir.
    static var offerDays: Int { return FinishedContract.farewellDays }
    /// Au-delà, les colonnes ne se lisent plus.
    private static let maximumColumns: Int = 12

    /// Du premier jour au dernier, compris. Nil sans date de fin.
    static func interval(_ contract: ContractFact, calendar: Calendar) -> DateInterval? {
        guard let end = contract.end, contract.start <= end else { return nil }
        let from: Date = calendar.startOfDay(for: contract.start)
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)).map { DateInterval(start: from, end: $0) }
    }

    /// Les heures de ce job seulement. Deux jobs qui se croisent ne se mélangent pas.
    static func facts(_ contract: ContractFact, in all: AppFacts, calendar: Calendar) -> AppFacts {
        let days: [Date] = [contract.start, contract.end ?? contract.start]
        guard let day = days.first(where: { all.liveJobs(on: $0, calendar: calendar).count > 1 }) else { return all }
        return all.only(contract, on: day, calendar: calendar)
    }

    /// Un contrat renouvelé se raconte d'un bout à l'autre, une seule fois : le dernier de la suite porte le tout.
    static func whole(_ facts: AppFacts, calendar: Calendar) -> [ContractFact] {
        let all: [ContractFact] = facts.contracts.map { JobHistory.whole($0, in: facts.contracts, sameKind: true, calendar: calendar) }
        return all.enumerated().filter { (index: Int, one: ContractFact) -> Bool in
            !all.enumerated().contains { $0.offset > index && $0.element.employerID == one.employerID && $0.element.start == one.start && $0.element.end == one.end }
        }.map { $0.element }
    }

    /// Le contrat qui vient de finir : dès son dernier service, puis quelques jours. Un renouvellement n'est pas une fin.
    static func ending(_ facts: AppFacts, now: Date, calendar: Calendar) -> ContractFact? {
        let today: Date = calendar.startOfDay(for: now)
        return whole(facts, calendar: calendar).first { (one: ContractFact) -> Bool in
            guard let last = lastDay(one, calendar: calendar), !goesOn(one, facts: facts, calendar: calendar),
                  let days = calendar.dateComponents([.day], from: last, to: today).day, days <= offerDays else { return false }
            if days > 0 { return true }
            guard facts.running == nil, days > -3 else { return false }
            // Avant la date de fin, seulement une fois le dernier service du planning passé.
            let own: AppFacts = RetroJob.facts(one, in: facts, calendar: calendar).withoutLeaveShifts(calendar: calendar)
            let shifts: [ShiftFact] = own.shifts.filter { $0.activity == .work && $0.start >= calendar.startOfDay(for: one.start) }
            guard !shifts.contains(where: { $0.end > now }) else { return false }
            if days == 0 { return calendar.component(.hour, from: now) >= RetroRules.readyHour || shifts.contains(where: { calendar.isDate($0.start, inSameDayAs: now) }) }
            return shifts.contains(where: { $0.end > now.addingTimeInterval(-3 * 86_400) }) && shifts.count > 3
        }
    }

    /// Ceux qui ont fini dans l'année, le plus récent d'abord.
    static func finished(in year: DateInterval, facts: AppFacts, now: Date, calendar: Calendar) -> [ContractFact] {
        return whole(facts, calendar: calendar).filter { (one: ContractFact) -> Bool in
            guard let last = lastDay(one, calendar: calendar) else { return false }
            return last >= year.start && last < year.end && last < calendar.startOfDay(for: now) && !goesOn(one, facts: facts, calendar: calendar)
        }.sorted { ($0.end ?? $0.start) > ($1.end ?? $1.start) }
    }

    /// Le soir où le récap s'ouvre. Le lendemain matin si le dernier service finit tard.
    static func reminder(_ facts: AppFacts, now: Date, calendar: Calendar) -> ModuleReminder? {
        for one in whole(facts, calendar: calendar) {
            guard let last = lastDay(one, calendar: calendar), last >= calendar.startOfDay(for: now), last.timeIntervalSince(now) < 16 * 86_400, !goesOn(one, facts: facts, calendar: calendar),
                  let whole = interval(one, calendar: calendar), let evening = calendar.date(bySettingHour: RetroRules.readyHour, minute: 0, second: 0, of: last) else { continue }
            let own: AppFacts = RetroJob.facts(one, in: facts, calendar: calendar).withoutLeaveShifts(calendar: calendar)
            let ahead: [ShiftFact] = own.shifts.filter { $0.activity == .work && $0.start > now && $0.start < whole.end }
            if BilansStats.tracked(own.confirmed, in: whole).filter({ $0.activity == .work }).count + ahead.count < RetroRules.monthMinimum { continue }
            let isLate: Bool = ahead.contains(where: { $0.end > evening })
            guard let date = isLate ? calendar.date(byAdding: .hour, value: 17, to: evening) : evening, date > now else { continue }
            let hours: Int = (own.minutes(in: whole, activity: .work, now: now, calendar: calendar) + ahead.reduce(0) { $0 + $1.minutes }) / 60
            return ModuleReminder(key: "job", date: date, title: "\(title(one.kind)) en chiffres", body: "≈\u{00A0}\(hours) h de taf en \(span(whole, calendar: calendar)). Ta valise est prête.")
        }
        return nil
    }

    // MARK: Mots

    static func title(_ kind: ContractKind) -> String {
        switch kind {
        case .cdi: return "Ton CDI"
        case .cdd: return "Ton CDD"
        case .interim: return "Ta mission"
        case .apprentissage: return "Ton alternance"
        case .stage: return "Ton stage"
        case .saisonnier: return "Ta saison"
        case .autre: return "Ton contrat"
        }
    }

    static func ending(_ kind: ContractKind) -> String {
        switch kind {
        case .saisonnier: return "Bien joué. Saison bouclée."
        case .interim: return "Bien joué. Mission bouclée."
        case .stage: return "Bien joué. Stage bouclé."
        default: return "Bien joué. Contrat bouclé."
        }
    }

    /// « 9 jours », « 10 semaines », « 6 mois », « 2 ans ».
    static func span(_ interval: DateInterval, calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
        if days < 14 { return DonneesText.glued(DonneesText.plural(max(1, days), "jour", "jours")) }
        if days < 98 { return DonneesText.glued("\(Int((Double(days) / 7).rounded())) semaines") }
        let months: Int = Int((Double(days) / 30.44).rounded())
        return DonneesText.glued(months < 24 ? "\(months) mois" : "\(Int((Double(days) / 365.25).rounded())) ans")
    }

    // MARK: Une colonne par semaine, ou par mois

    /// Les semaines d'un contrat court, les mois d'un plus long. Nil quand il n'y a pas trois colonnes, ou qu'il y en a trop.
    static func columns(_ f: RetroFigures) -> (values: [Int], names: [String], axis: [String], isMonths: Bool)? {
        for isMonths in [false, true] {
            var starts: [Date] = []
            var cursor: Date = isMonths ? FactPeriods.month(f.interval.start, calendar: f.calendar).start : FactPeriods.week(f.interval.start, calendar: f.calendar).start
            while cursor < f.interval.end && starts.count <= maximumColumns {
                starts.append(cursor)
                guard let next = f.calendar.date(byAdding: isMonths ? .month : .day, value: isMonths ? 1 : 7, to: cursor) else { break }
                cursor = next
            }
            if starts.count > maximumColumns { continue }
            if starts.count < 3 { return nil }
            var values: [Int] = Array(repeating: 0, count: starts.count)
            for s in f.mainSessions { if let i = starts.lastIndex(where: { $0 <= s.start }) { values[i] += f.minutes(s) } }
            let days: [String] = starts.map { (day: Date) -> String in
                DonneesText.day(day, calendar: f.calendar).split(separator: " ").dropFirst().joined(separator: "\u{00A0}")
            }
            let months: [String] = starts.map { DonneesText.months[f.calendar.component(.month, from: $0) - 1] }
            let names: [String] = isMonths ? months.map { DonneesText.capitalized($0) } : days.map { "Semaine du \($0)" }
            return (values, names, isMonths ? months.map { String($0.prefix(1)).uppercased() } : starts.indices.map { "\($0 + 1)" }, isMonths)
        }
        return nil
    }

    // MARK: Au même endroit, la suite

    private static func lastDay(_ contract: ContractFact, calendar: Calendar) -> Date? { return contract.end.map { calendar.startOfDay(for: $0) } }

    /// Un autre contrat du même employeur prend la suite, ou des heures sont notées après la date de fin.
    private static func goesOn(_ contract: ContractFact, facts: AppFacts, calendar: Calendar) -> Bool {
        guard let last = lastDay(contract, calendar: calendar), let near = calendar.date(byAdding: .day, value: 15, to: last), let after = calendar.date(byAdding: .day, value: 1, to: last) else { return true }
        let isRenewed: Bool = facts.contracts.contains { (one: ContractFact) -> Bool in
            one.id != contract.id && one.employerID == contract.employerID && one.start > contract.start && one.start < near && (one.end.map { calendar.startOfDay(for: $0) > last } ?? true)
        }
        if isRenewed { return true }
        return facts.sessions.contains { (s: SessionFact) -> Bool in
            guard s.activity == .work, s.start >= after, s.start < near else { return false }
            if let place = s.placeID, !contract.placeIDs.isEmpty { return contract.placeIDs.contains(place) }
            return !facts.contracts.contains(where: { $0.id != contract.id && $0.start <= s.start && ($0.end.map { calendar.startOfDay(for: $0) >= calendar.startOfDay(for: s.start) } ?? true) })
        }
    }
}
