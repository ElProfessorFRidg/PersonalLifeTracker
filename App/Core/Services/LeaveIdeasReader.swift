import Foundation

/// Les congés d'après les données de l'app : solde du contrat en cours et bonnes dates. Partagé par l'écran Congés et l'assistant.
@MainActor
enum LeaveIdeasReader {
    /// Nil sans contrat aujourd'hui.
    static func balance(facts: AppFacts, params: LeaveParameters, now: Date, calendar: Calendar) -> LeaveBalance? {
        guard let contract = facts.contract(on: now, calendar: calendar) else { return nil }
        let spans: [LeaveSpan] = facts.contracts.filter { $0.employerID == contract.employerID }.map { LeaveSpan(start: $0.start, end: $0.end) }
        let known: Set<UUID> = Set(facts.employers.map { $0.id })
        let ranges: [LeaveRange] = facts.leaves.filter { (leave: LeaveFact) -> Bool in
            if let id = leave.employerID, known.contains(id) { return id == contract.employerID }
            return facts.contract(on: leave.startDay, calendar: calendar)?.employerID == contract.employerID
        }.map { LeaveRange(start: $0.startDay, end: $0.endDay, kind: LeaveKindChoice.from(raw: $0.kind)) }
        return LeaveRules.balance(spans: spans, ranges: ranges, asOf: now, params: params, calendar: calendar)
    }

    /// Le planning connu, plus les semaines à venir que le rythme sait déjà remplir.
    static func ideas(facts: AppFacts, remaining: Double, unit: LeaveUnit, followsSchool: Bool, now: Date, calendar: Calendar) -> [LeaveIdea] {
        var planned: [Date] = facts.shifts.filter { $0.activity == .work && $0.start > now }.map { $0.start }
        let empty: HorRotation = HorRotation(anchor: now, weeks: [])
        let saved: HorRotation = ModuleFlag.isEnabled("schedule_rotation") ? HorStores.rotation.load(defaultValue: empty) : empty
        let known: [ShiftFact] = LivedShifts.habits(facts, now: now, calendar: calendar)
        if let cycle = PlanningCycle.of(shifts: known, leaves: facts.leaves, saved: saved, now: now, calendar: calendar) {
            let first: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: 1, calendar: calendar)
            let weeks: [Date] = (0..<(LeaveIdeas.horizonDays / 7)).map { PlanningRules.shiftWeek(first, by: $0, calendar: calendar) }.filter { (monday: Date) -> Bool in
                let end: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
                return !planned.contains { $0 >= monday && $0 < end }
            }
            planned += cycle.items(weeks: weeks, shifts: known, leaves: facts.leaves, blocks: [], now: now, calendar: calendar)
                .filter { $0.activity == .work && facts.isHired(on: $0.start, now: now, calendar: calendar) }.map { $0.start }
        }
        let school: EcoleSnapshot? = followsSchool ? EcoleSnapshotLoader.load() : nil
        return LeaveIdeas.best(facts: facts, planned: planned, remaining: remaining, unit: unit,
                               isSchoolBreak: school.map { SchoolCalendarRules.breakTest(in: $0.breaks, zone: $0.zone, calendar: calendar) }, now: now, calendar: calendar)
    }

    private struct Known {
        let facts: AppFacts
        let hour: Date
        let ideas: [LeaveIdea]
    }

    private static var known: Known?

    /// Pour l'Accueil : recalculé quand tes données changent, sinon une fois par heure.
    static func upcoming(facts: AppFacts, now: Date, calendar: Calendar) -> [LeaveIdea] {
        let hour: Date = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        if let known = known, known.hour == hour, known.facts == facts { return known.ideas }
        let ideas: [LeaveIdea] = ask(facts: facts, now: now, calendar: calendar)?.ideas() ?? []
        known = Known(facts: facts, hour: hour, ideas: ideas)
        return ideas
    }

    /// Nil quand l'outil Congés est coupé.
    static func ask(facts: AppFacts, now: Date, calendar: Calendar) -> AskLeave? {
        let defaults: UserDefaults = UserDefaults.standard
        guard ModuleStore.isActive("leave", in: defaults) else { return nil }
        let params: LeaveParameters = LeaveParameters.load(from: defaults).following(facts, now: now, calendar: calendar)
        guard let known = balance(facts: facts, params: params, now: now, calendar: calendar) else { return nil }
        let found: () -> [LeaveIdea] = {
            ideas(facts: facts, remaining: known.remaining, unit: params.unit, followsSchool: ModuleStore.isActive("school_calendar", in: defaults),
                  now: now, calendar: calendar)
        }
        return AskLeave(remaining: CongesFormat.days(max(0, known.remaining)), ideas: found)
    }
}
