import Foundation

/// Les semaines sans planning rentré, racontées par tes heures faites : tes habitudes s'apprennent aussi quand tu ne notes que tes sessions. Pur.
enum LivedShifts {
    /// Deux bouts de journée plus proches que ça sont le même créneau, coupé par une pause.
    static let sameShiftGap: TimeInterval = 90 * 60
    /// En dessous, c'est un passage, pas un créneau.
    static let shortest: TimeInterval = 3_600
    /// Écart d'une semaine à l'autre qui reste le même horaire.
    static let sameHours: Int = 30

    /// Le planning rentré, plus les créneaux déduits des sessions confirmées, dans l'ordre. Une semaine qui a un planning garde le sien.
    static func habits(_ facts: AppFacts, now: Date, calendar: Calendar) -> [ShiftFact] {
        let oldest: Date = now.addingTimeInterval(-Double(PlanningHabits.memoryDays) * 86_400)
        func week(_ date: Date) -> Date { return PlanningRules.weekStart(for: date, calendar: calendar) }
        let planned: Set<Date> = Set(facts.shifts.filter { $0.activity == .work && $0.start >= oldest.addingTimeInterval(-7 * 86_400) }.map { week($0.start) })
        // La semaine en cours n'est pas finie : elle ferait croire à un autre rythme.
        let monday: Date = week(now)
        let done: [SessionFact] = facts.sessions.filter { (one: SessionFact) -> Bool in
            return one.activity == .work && one.isConfirmed && !one.isRunning && one.start < monday && one.start >= oldest && !planned.contains(week(one.start))
        }
        let lived: [ShiftFact] = steady(joined(done, calendar: calendar), calendar: calendar).map { (one: ShiftFact) -> ShiftFact in
            var known: ShiftFact = one
            known.employerID = facts.contract(on: one.start, placeID: one.placeID, calendar: calendar)?.employerID
            return known
        }
        return lived.isEmpty ? facts.shifts : (facts.shifts + lived).sorted { $0.start < $1.start }
    }

    /// Ce qui a été fait, plus les créneaux du planning sans session : le midi déjà bossé compte dans la journée d'aujourd'hui.
    static func real(_ facts: AppFacts, calendar: Calendar) -> [ShiftFact] {
        let done: [ShiftFact] = joined(facts.sessions.filter { $0.activity == .work && $0.isConfirmed && !$0.isRunning }, calendar: calendar)
        let left: [ShiftFact] = facts.shifts.filter { (one: ShiftFact) -> Bool in one.activity == .work && !done.contains { $0.start < one.end && $0.end > one.start } }
        return (done + left).sorted { $0.start < $1.start }
    }

    /// Ton planning, puis tes jours d'habitude pour les semaines pas encore reçues, et jusqu'où ça va. Nil : rien de connu après maintenant.
    static func ahead(_ facts: AppFacts, now: Date, calendar: Calendar) -> (facts: AppFacts, last: Date, isUsual: Bool)? {
        let usual: [ShiftFact] = likely(facts, from: now, days: 14, now: now, calendar: calendar)
        var wide: AppFacts = facts
        wide.shifts = (facts.shifts + usual).sorted { $0.start < $1.start }
        guard let last = wide.shifts.filter({ $0.activity != .personal && $0.start > now }).map({ $0.start }).max() else { return nil }
        return (wide, last, !usual.isEmpty)
    }

    /// Tes créneaux d'habitude pas encore au planning. Une semaine qui a déjà du taf est crue telle quelle ; rien pendant un congé ni après ton dernier jour.
    static func likely(_ facts: AppFacts, from: Date, days: Int, now: Date, calendar: Calendar) -> [ShiftFact] {
        let planned: Set<Date> = Set(facts.shifts.filter { $0.activity == .work && $0.end > now.addingTimeInterval(-8 * 86_400) }.map { PlanningRules.weekStart(for: $0.start, calendar: calendar) })
        let over: Date = facts.lastDay()?.addingTimeInterval(86_400) ?? .distantFuture
        return PlanningHabits.upcoming(shifts: habits(facts, now: now, calendar: calendar), leaves: facts.leaves, from: from, days: days, now: now, calendar: calendar)
            .filter { (one: ShiftFact) -> Bool in
                return one.start < over && !planned.contains(PlanningRules.weekStart(for: one.start, calendar: calendar)) && facts.isHired(on: one.start, now: now, calendar: calendar)
            }
    }

    /// Les mêmes, en plages : « fermeture », « lundi matin », « comme la semaine dernière ».
    static func intervals(_ facts: AppFacts, now: Date, calendar: Calendar) -> [DateInterval] {
        return habits(facts, now: now, calendar: calendar).filter { $0.activity == .work && $0.end > $0.start }.map { DateInterval(start: $0.start, end: $0.end) }
    }

    /// Une session par créneau : la pause du midi ne coupe pas la journée en deux.
    private static func joined(_ sessions: [SessionFact], calendar: Calendar) -> [ShiftFact] {
        var result: [ShiftFact] = []
        for one in sessions.sorted(by: { $0.start < $1.start }) {
            let start: Date = one.chosenStart ?? one.start
            guard let end = one.chosenEnd ?? one.end, end > start else { continue }
            if let last = result.last, last.placeID == one.placeID, start.timeIntervalSince(last.end) <= sameShiftGap,
               calendar.isDate(last.start, inSameDayAs: start) {
                result[result.count - 1].end = max(last.end, end)
            } else {
                result.append(ShiftFact(id: one.id, start: start, end: end, activity: .work, placeID: one.placeID, source: "habit"))
            }
        }
        return result.filter { $0.end.timeIntervalSince($0.start) >= shortest }
    }

    /// 8 h 52, 9 h 03, 8 h 58 un samedi : c'est ton 9 h. Le milieu du groupe, au quart d'heure.
    private static func steady(_ shifts: [ShiftFact], calendar: Calendar) -> [ShiftFact] {
        struct Hours { let index: Int; let from: Int; let to: Int }
        func quarter(_ values: [Int]) -> Int {
            let sorted: [Int] = values.sorted()
            return Int((Double(sorted[sorted.count / 2]) / 15).rounded()) * 15
        }
        var groups: [Int: [[Hours]]] = [:]
        for (index, one) in shifts.enumerated() {
            let parts: DateComponents = calendar.dateComponents([.hour, .minute, .weekday], from: one.start)
            let from: Int = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            let hours: Hours = Hours(index: index, from: from, to: from + one.minutes)
            var day: [[Hours]] = groups[parts.weekday ?? 0] ?? []
            if let place = day.firstIndex(where: { (group: [Hours]) -> Bool in
                abs(group[0].from - hours.from) <= sameHours && abs(group[0].to - hours.to) <= sameHours && shifts[group[0].index].placeID == one.placeID
            }) { day[place].append(hours) } else { day.append([hours]) }
            groups[parts.weekday ?? 0] = day
        }
        var result: [ShiftFact] = shifts
        for group in groups.values.joined() {
            let from: Int = quarter(group.map { $0.from })
            let length: Int = quarter(group.map { $0.to }) - from
            if length <= 0 || from >= 1_440 { continue }
            for one in group {
                let day: Date = calendar.startOfDay(for: shifts[one.index].start)
                guard let start = calendar.date(bySettingHour: from / 60, minute: from % 60, second: 0, of: day) else { continue }
                result[one.index].start = start
                result[one.index].end = calendar.date(byAdding: .minute, value: length, to: start) ?? start.addingTimeInterval(Double(length) * 60)
            }
        }
        return result
    }
}
