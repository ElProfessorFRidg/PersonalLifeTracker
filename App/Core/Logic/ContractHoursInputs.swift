import Foundation

/// Ce que Mon contrat, l'Accueil, les Outils, les Stats et l'alerte de quota donnent au même calcul :
/// les créneaux à faire d'un côté, les congés et leurs créneaux de l'autre.
enum ContractHoursInputs {
    /// Tout le job : un renouvellement en pleine semaine ne la coupe pas, et les semaines d'avant un avenant gardent leurs heures.
    static func contract(_ c: ContractFact, among contracts: [ContractFact], calendar: Calendar) -> HoursContractInput {
        let chain: [ContractFact] = JobHistory.chain(c, in: contracts, calendar: calendar)
        // Un contrat sans heures n'a rien à comparer : la suite s'arrête à lui.
        let before: [ContractFact] = chain.prefix { $0.id != c.id }.reversed().prefix { $0.weeklyHours > 0 }.reversed()
        let after: [ContractFact] = Array(chain.drop { $0.id != c.id }.dropFirst().prefix { $0.weeklyHours > 0 })
        let kept: [ContractFact] = before + [c] + after
        return HoursContractInput(weeklyMinutes: minutes(c), start: kept[0].start, end: JobHistory.lastDay(kept, from: c),
                                  steps: kept.map { HoursStep(start: calendar.startOfDay(for: $0.start), weeklyMinutes: minutes($0)) })
    }

    private static func minutes(_ c: ContractFact) -> Int { return Int((c.weeklyHours * 60).rounded()) }

    /// Une heure encore à choisir garde sa durée exacte, comme dans Stats, Planning et Paie : le taf a été fait, seul l'arrondi manque.
    static func sessions(_ sessions: [SessionFact], base: CalculationBase, now: Date, calendar: Calendar) -> [HoursSessionInput] {
        return sessions.filter { $0.activity == .work }.flatMap { (s: SessionFact) -> [HoursSessionInput] in
            // Une nuit confirmée se partage à minuit, pauses comprises : la même part que Stats et Paie.
            if s.isConfirmed, let end = s.end, end > FactPeriods.day(s.start, calendar: calendar).end {
                return FactPeriods.days(in: DateInterval(start: s.start, end: end), calendar: calendar).map { (day: Date) -> HoursSessionInput in
                    let span: DateInterval = FactPeriods.day(day, calendar: calendar)
                    let done: Int = s.countedSeconds(in: span, base: base, now: now, calendar: calendar)
                    return HoursSessionInput(start: max(s.start, span.start), end: min(end, span.end), minutes: done / 60, seconds: done)
                }
            }
            let kept = SessionDurations.worked(base: base, start: s.start, end: s.end, chosenStart: s.chosenStart,
                                               chosenEnd: s.chosenEnd, unpaid: s.unpaid, now: now, calendar: calendar)
            return [HoursSessionInput(start: s.start, end: s.end, minutes: kept.seconds / 60, seconds: kept.seconds, isConfirmed: s.isConfirmed,
                                      kept: base == .fullHours ? fullHours(s, calendar: calendar) : nil)]
        }
    }

    /// Les bornes arrondies ou choisies. Nil tant qu'une des deux est en doute, comme pour la paie.
    private static func fullHours(_ s: SessionFact, calendar: Calendar) -> DateInterval? {
        guard let end = s.end, let from = SessionDurations.resolvedBound(exact: s.start, chosen: s.chosenStart, calendar: calendar),
              let to = SessionDurations.resolvedBound(exact: end, chosen: s.chosenEnd, calendar: calendar), to > from else { return nil }
        return DateInterval(start: from, end: to)
    }

    /// Heures attendues une semaine donnée, passée, en cours ou à venir. Nil sans contrat, ou s'il n'y a rien à comparer.
    static func target(facts: AppFacts, week: DateInterval, now: Date, calendar: Calendar) -> HoursWeekTarget? {
        let day: Date = now >= week.start && now < week.end ? now : week.start
        // Semaine finie : un contrat commencé après le lundi est bien celui de cette semaine-là.
        let days: [Date] = week.end > now ? [day] : (0..<7).map { ContractHoursBalance.addDays($0, to: week.start, calendar: calendar) }
        guard let c = days.lazy.compactMap({ facts.weekContract(on: $0, calendar: calendar) }).first, c.weeklyHours > 0 else { return nil }
        let kept: [SessionFact] = facts.sessions.filter { $0.start >= week.start && $0.start < week.end }
        let shifts: [ShiftFact] = facts.shifts.filter { $0.end > week.start && $0.start < week.end }
        return ContractHoursBalance.target(contract: contract(c, among: facts.contracts, calendar: calendar), week: week,
                                           sessions: sessions(kept, base: facts.base, now: now, calendar: calendar),
                                           leave: split(shifts: shifts, leaves: facts.leaves, contract: c, calendar: calendar).leave,
                                           now: now, calendar: calendar)
    }

    static func split(shifts: [ShiftFact], leaves: [LeaveFact], contract: ContractFact, calendar: Calendar) -> (planned: [HoursPlannedShift], leave: HoursLeave) {
        return split(shifts: shifts, leaves: leaves, employerID: contract.employerID, isSum: contract.isSum, calendar: calendar)
    }

    /// Somme de plusieurs jobs : tous les créneaux comptent, et seul un congé posé partout enlève ses jours.
    static func split(shifts: [ShiftFact], leaves: [LeaveFact], employerID: UUID?, isSum: Bool = false, calendar: Calendar) -> (planned: [HoursPlannedShift], leave: HoursLeave) {
        let away: [LeaveFact] = leaves.filter { $0.employerID == nil || $0.employerID == employerID }
        var planned: [HoursPlannedShift] = []
        var leave: HoursLeave = HoursLeave(days: away.map { (l: LeaveFact) -> DateInterval in
            let start: Date = calendar.startOfDay(for: l.startDay)
            let last: Date = max(start, calendar.startOfDay(for: l.endDay))
            return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: last) ?? last.addingTimeInterval(86_400))
        })
        for s in shifts where s.activity == .work && s.end > s.start && (isSum || s.employerID == nil || s.employerID == employerID) {
            let shift: HoursPlannedShift = HoursPlannedShift(start: s.start, end: s.end)
            let own: [LeaveFact] = isSum ? leaves.filter { $0.employerID == nil || $0.employerID == s.employerID } : away
            if PlanningWeekRules.isOnLeave(s, leaves: own, calendar: calendar) {
                leave.shifts.append(shift)
            } else {
                planned.append(shift)
            }
        }
        return (planned, leave)
    }
}
