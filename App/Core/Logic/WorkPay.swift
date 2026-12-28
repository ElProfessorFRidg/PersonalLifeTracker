import Foundation

/// D'où viennent les règles de paie. `app` : ta convention et tes valeurs, comme l'écran Paie. `none` : le taux seul.
enum PayRulesSource: Equatable {
    case none
    case app
    case given([UUID: ConventionRules])
}

/// Le brut des heures faites ou prévues, majorations connues comprises. Un seul calcul (`PayRules`) pour les récaps, « Demande-moi »,
/// les échanges et Paie : le même mois ne peut plus donner deux montants.
extension AppFacts {
    /// Pour les phrases : « Estimation, majorations connues comprises ».
    var rateNote: String { return payRules == .none ? "sans majoration" : "majorations connues comprises" }
    /// Le même avec les primes, jamais comptées ici.
    var payNote: String { return payRules == .none ? "sans majoration ni prime" : "majorations connues comprises, sans les primes" }

    func rules(for contract: ContractFact, calendar: Calendar) -> ConventionRules? {
        switch payRules {
        case .none: return nil
        case .given(let all): return all[contract.id]
        case .app: return ArgentConfig.rules(facts: self, contract: contract, history: JobHistory.own(contract, in: contracts), calendar: calendar)
        }
    }

    /// Ce que la convention ajoute au taux normal, en euros, pour ce qui tombe entre `from` et `to`.
    func majoration(_ intervals: [PayInterval], contract: ContractFact, from: Date, to: Date, calendar: Calendar) -> Double {
        if intervals.isEmpty { return 0 }
        let own: [ContractFact] = JobHistory.own(contract, in: contracts)
        let last: ContractFact = own.last ?? contract
        guard let rules = rules(for: last, calendar: calendar) else { return 0 }
        let result: PayRulesResult = PayRules.compute(intervals: intervals, periodStart: from, periodEnd: to, rules: rules, rateOnDay: { (day: Date) -> Decimal? in
            let live: ContractFact? = own.last { (one: ContractFact) -> Bool in
                calendar.startOfDay(for: one.start) <= day && (one.end.map { calendar.startOfDay(for: $0) >= day } ?? true)
            }
            // Le taux change en cours de journée au plus tôt le matin : celui de midi vaut pour le jour.
            return hourlyGross(on: day.addingTimeInterval(43_200), contract: live ?? last).map { PayMath.decimal($0) }
        }, calendar: calendar)
        return PayMath.units(fromCents: result.majorationCents)
    }

    /// Les heures retenues de ces sessions, depuis le lundi de la première semaine : une heure en plus se compte sur sa semaine.
    func payIntervals(_ sessions: [SessionFact], in interval: DateInterval, now: Date, calendar: Calendar) -> [PayInterval] {
        let monday: Date = PayRules.weekStart(of: interval.start, calendar: calendar)
        let inputs: [PaySessionInput] = sessions.map { (s: SessionFact) -> PaySessionInput in
            return PaySessionInput(id: s.id, start: s.start, end: s.end, chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, isConfirmed: s.isConfirmed, unpaid: s.unpaid)
        }
        let kept: [PayInterval] = PayRules.retainedIntervals(sessions: inputs, base: base, now: now, calendar: calendar, window: (start: monday, end: interval.end))
        if interval.end >= now { return kept }
        // « Au même moment le mois dernier » : ce qui dépasse la période ne compte pas.
        return kept.compactMap { (one: PayInterval) -> PayInterval? in
            one.start >= interval.end ? nil : PayInterval(id: one.id, start: one.start, end: min(one.end, interval.end), isAbsence: one.isAbsence)
        }
    }

    /// Une journée imaginée ce jour-là, à ton heure de début d'habitude. `like` : les sessions qui la donnent.
    func imagined(on day: Date, minutes: Int, like past: [SessionFact], calendar: Calendar) -> ShiftFact {
        let starts: [Int] = past.map { calendar.component(.hour, from: $0.start) * 60 + calendar.component(.minute, from: $0.start) }.sorted()
        let from: Int = starts.isEmpty ? 540 : starts[starts.count / 2]
        let start: Date = calendar.date(bySettingHour: from / 60, minute: from % 60, second: 0, of: day) ?? day
        return ShiftFact(start: start, end: start.addingTimeInterval(Double(minutes) * 60))
    }

    /// Le prochain jour de ce nom qui n'est pas férié. `index` : 0 pour dimanche.
    static func plainDay(_ index: Int, after now: Date, calendar: Calendar) -> Date {
        let today: Date = calendar.startOfDay(for: now)
        let days: [Date] = (1...35).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.filter { calendar.component(.weekday, from: $0) == index + 1 }
        return days.first(where: { (day: Date) -> Bool in
            let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
            return !FrenchHolidays.isHoliday(year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0, scope: PackHolidayRule.scopeAll, calendar: calendar)
        }) ?? days.first ?? today
    }

    /// Ce que le montant d'un jour précis compte. Un dimanche dont le taux reste à choisir se dit.
    func dayNote(_ day: Date, calendar: Calendar) -> String {
        let isSunday: Bool = calendar.component(.weekday, from: day) == 1
        if payRules == .none { return isSunday ? "Sans ta majoration, qui s'ajoute." : "Sans majoration ni prime." }
        if isSunday, let one = contract(on: day, calendar: calendar), let rules = rules(for: one, calendar: calendar), rules.sunday == nil {
            return "Sans majoration du dimanche : choisis la tienne dans Paie."
        }
        return DonneesText.capitalized(payNote) + "."
    }

    /// Brut des créneaux prévus, en plus de ce que t'as déjà fait et prévu ces semaines-là. nil si aucun taux n'est connu.
    /// `isAlone` : une journée type, sans le reste de la semaine.
    func gross(of planned: [ShiftFact], isAlone: Bool = false, now: Date, calendar: Calendar) -> Double? {
        var total: Double = 0
        var found: Bool = false
        var jobs: [UUID: (contract: ContractFact, shifts: [ShiftFact])] = [:]
        for shift in planned {
            guard let c = contract(on: shift.start, placeID: shift.placeID, employerID: shift.employerID, calendar: calendar), let rate = hourlyGross(on: shift.start, contract: c) else { continue }
            found = true
            total += Double(shift.minutes) / 60 * rate
            let key: UUID = c.employerID ?? c.id
            jobs[key] = (contract: c, shifts: (jobs[key]?.shifts ?? []) + [shift])
        }
        if payRules != .none {
            for job in jobs.values { total += majoration(of: job.shifts, isAlone: isAlone, contract: job.contract, now: now, calendar: calendar) }
        }
        return found ? total : nil
    }

    private func majoration(of shifts: [ShiftFact], isAlone: Bool, contract: ContractFact, now: Date, calendar: Calendar) -> Double {
        guard let first = shifts.map({ $0.start }).min(), let last = shifts.map({ $0.end }).max() else { return 0 }
        let monday: Date = PayRules.weekStart(of: first, calendar: calendar)
        let end: Date = FactPeriods.week(last, calendar: calendar).end
        let span: DateInterval = DateInterval(start: monday, end: max(monday, end))
        let ids: Set<UUID> = Set(JobHistory.own(contract, in: contracts).map { $0.id })
        func isOwn(_ day: Date, _ place: UUID?, _ employer: UUID?) -> Bool {
            return self.contract(on: day, placeID: place, employerID: employer, calendar: calendar).map { ids.contains($0.id) } ?? false
        }
        func touches(_ start: Date, _ stop: Date) -> Bool { return shifts.contains { $0.start < stop && $0.end > start } }
        let mine: [PayInterval] = shifts.filter { $0.end > $0.start }.map { PayInterval(id: $0.id, start: $0.start, end: $0.end) }
        if isAlone { return majoration(mine, contract: contract, from: span.start, to: span.end, calendar: calendar) }
        var around: [PayInterval] = payIntervals(sessions.filter { (s: SessionFact) -> Bool in
            s.activity == .work && s.isConfirmed && s.overlaps(span, now: now) && !touches(s.start, s.end ?? now) && isOwn(s.start, s.placeID, nil)
        }, in: span, now: now, calendar: calendar)
        around += withoutLeaveShifts(calendar: calendar).shifts.filter { (s: ShiftFact) -> Bool in
            s.activity == .work && s.start > now && s.start < span.end && s.end > span.start && !touches(s.start, s.end) && isOwn(s.start, s.placeID, s.employerID)
        }.map { PayInterval(id: $0.id, start: $0.start, end: $0.end) }
        return majoration(around + mine, contract: contract, from: span.start, to: span.end, calendar: calendar)
            - majoration(around, contract: contract, from: span.start, to: span.end, calendar: calendar)
    }
}
