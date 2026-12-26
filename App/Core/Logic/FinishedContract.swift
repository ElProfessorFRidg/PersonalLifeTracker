import Foundation

/// Le dernier contrat est terminé, aucun autre ne court et plus aucun taf n'est prévu. Pur.
struct FinishedContract: Equatable {
    /// Combien de jours l'Accueil en parle.
    static let farewellDays: Int = 4

    let days: Int
    /// Taf fait pendant ce contrat.
    let minutes: Int

    /// Le dernier service est fait, le contrat court encore un jour ou deux.
    var isAfterLastService: Bool = false

    static func last(_ facts: AppFacts, now: Date, calendar: Calendar) -> FinishedContract? {
        let today: Date = calendar.startOfDay(for: now)
        guard facts.running == nil, let contract = facts.contracts.filter({ $0.end != nil }).max(by: { ($0.end ?? $0.start) < ($1.end ?? $1.start) }), let end = contract.end,
              !facts.contracts.contains(where: { (one: ContractFact) -> Bool in one.end.map { calendar.startOfDay(for: $0) >= today } ?? true }),
              !facts.shifts.contains(where: { $0.activity == .work && $0.end > now }),
              // Encore des heures après la fin : la carte « contrat renouvelé ? » s'en charge.
              !facts.sessions.contains(where: { $0.activity == .work && calendar.startOfDay(for: $0.start) > calendar.startOfDay(for: end) }),
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: end), to: today).day else { return nil }
        let span: DateInterval = DateInterval(start: min(contract.start, end), end: max(now, end))
        return FinishedContract(days: days, minutes: facts.minutes(in: span, activity: .work, now: now, calendar: calendar))
    }

    /// Plus loin de la fin, le planning n'est sans doute pas complet.
    private static let lastDays: Double = 3

    /// Le dernier service vient de finir : la page se tourne là, pas le lendemain de la date du contrat.
    static func afterLastService(_ facts: AppFacts, now: Date, calendar: Calendar) -> FinishedContract? {
        guard facts.running == nil, let shift = lastPlanned(facts, now: now, calendar: calendar), shift.end <= now, let contract = facts.contract(on: now, calendar: calendar) else { return nil }
        let span: DateInterval = DateInterval(start: min(contract.start, now), end: now)
        return FinishedContract(days: 0, minutes: facts.minutes(in: span, activity: .work, now: now, calendar: calendar), isAfterLastService: true)
    }

    /// Le tout dernier service avant la fin du contrat, s'il est aujourd'hui et pas encore fini.
    static func lastService(_ facts: AppFacts, now: Date, calendar: Calendar) -> ShiftFact? {
        guard let last = lastPlanned(facts, now: now, calendar: calendar), last.end > now, calendar.isDate(last.start, inSameDayAs: now) else { return nil }
        return last
    }

    /// Le dernier service du contrat en cours. Nil si un autre contrat prend la suite.
    private static func lastPlanned(_ facts: AppFacts, now: Date, calendar: Calendar) -> ShiftFact? {
        guard let contract = facts.contract(on: now, calendar: calendar), let end = contract.end, facts.liveJobs(on: now, calendar: calendar).count < 2,
              !facts.contracts.contains(where: { (one: ContractFact) -> Bool in one.id != contract.id && one.end.map { $0 > end } ?? true }) else { return nil }
        let work: [ShiftFact] = ShiftChain.merged(facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work })
        guard let last = work.last, work.count > 3, end.timeIntervalSince(last.start) < lastDays * 86_400 else { return nil }
        return last
    }
}
