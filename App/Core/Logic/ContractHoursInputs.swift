import Foundation

/// Ce que Mon contrat, l'Accueil, les Outils, les Stats et l'alerte de quota donnent au même calcul :
/// les créneaux à faire d'un côté, les congés et leurs créneaux de l'autre.
enum ContractHoursInputs {
    static func contract(_ c: ContractFact) -> HoursContractInput {
        return HoursContractInput(weeklyMinutes: Int((c.weeklyHours * 60).rounded()), start: c.start, end: c.end)
    }

    /// Une heure encore à choisir garde sa durée exacte, comme dans Stats, Planning et Paie : le taf a été fait, seul l'arrondi manque.
    static func sessions(_ sessions: [SessionFact], base: CalculationBase, now: Date, calendar: Calendar) -> [HoursSessionInput] {
        return sessions.filter { $0.activity == .work }.map { (s: SessionFact) -> HoursSessionInput in
            let kept = SessionDurations.worked(base: base, start: s.start, end: s.end, chosenStart: s.chosenStart,
                                               chosenEnd: s.chosenEnd, unpaid: s.unpaid, now: now, calendar: calendar)
            return HoursSessionInput(start: s.start, end: s.end, minutes: kept.seconds / 60, isConfirmed: s.isConfirmed)
        }
    }

    /// Heures attendues une semaine donnée, passée, en cours ou à venir. Nil sans contrat, ou s'il n'y a rien à comparer.
    static func target(facts: AppFacts, week: DateInterval, now: Date, calendar: Calendar) -> HoursWeekTarget? {
        let day: Date = now >= week.start && now < week.end ? now : week.start
        // Semaine finie : un contrat commencé après le lundi est bien celui de cette semaine-là.
        let days: [Date] = week.end > now ? [day] : (0..<7).map { ContractHoursBalance.addDays($0, to: week.start, calendar: calendar) }
        guard let c = days.lazy.compactMap({ facts.contract(on: $0, calendar: calendar) }).first, c.weeklyHours > 0 else { return nil }
        let kept: [SessionFact] = facts.sessions.filter { $0.start >= week.start && $0.start < week.end }
        let shifts: [ShiftFact] = facts.shifts.filter { $0.end > week.start && $0.start < week.end }
        return ContractHoursBalance.target(contract: contract(c), week: week,
                                           sessions: sessions(kept, base: facts.base, now: now, calendar: calendar),
                                           leave: split(shifts: shifts, leaves: facts.leaves, employerID: c.employerID, calendar: calendar).leave,
                                           now: now, calendar: calendar)
    }

    static func split(shifts: [ShiftFact], leaves: [LeaveFact], employerID: UUID?, calendar: Calendar) -> (planned: [HoursPlannedShift], leave: HoursLeave) {
        let away: [LeaveFact] = leaves.filter { $0.employerID == nil || $0.employerID == employerID }
        var planned: [HoursPlannedShift] = []
        var leave: HoursLeave = HoursLeave(days: away.map { (l: LeaveFact) -> DateInterval in
            let start: Date = calendar.startOfDay(for: l.startDay)
            let last: Date = max(start, calendar.startOfDay(for: l.endDay))
            return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: last) ?? last.addingTimeInterval(86_400))
        })
        for s in shifts where s.activity == .work && s.end > s.start && (s.employerID == nil || s.employerID == employerID) {
            let shift: HoursPlannedShift = HoursPlannedShift(start: s.start, end: s.end)
            if PlanningWeekRules.isOnLeave(s, leaves: away, calendar: calendar) {
                leave.shifts.append(shift)
            } else {
                planned.append(shift)
            }
        }
        return (planned, leave)
    }
}
