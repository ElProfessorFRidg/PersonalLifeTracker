import Foundation

/// Construit l'instantané des widgets à partir des données de l'app. Pur.
/// Les totaux ne comptent que les sessions confirmées, comme l'Accueil, les Stats et la Paie.
enum WidgetSnapshotBuilder {
    static let maximumSlots: Int = 8
    static let maximumPicks: Int = 3
    /// Arriver jusqu'à 90 min avant le début prévu compte encore pour ce créneau.
    static let earlyArrival: TimeInterval = 90 * 60

    static func build(facts: AppFacts, moduleEnabled: Bool, showPlace: Bool, picks: [WidgetPickMoment] = [], jar: WidgetSnapshot.Jar? = nil,
                      exam: WidgetSnapshot.Exam? = nil, bigDays: [WidgetSnapshot.BigDay]? = nil, city: WidgetSnapshot.City? = nil, classes: [ClassSlot] = [], tasks: [WidgetSnapshot.TodoLine]? = nil, payday: WidgetSnapshot.Payday? = nil,
                      now: Date, calendar: Calendar) -> WidgetSnapshot {
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let inputs: [DaySessionInput] = facts.sessions
            .filter { !$0.isRunning && $0.isConfirmed }
            .map { (s: SessionFact) -> DaySessionInput in
                return DaySessionInput(id: s.id, start: s.start, end: s.end, activity: s.activity,
                                       chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, unpaid: s.unpaid)
            }
        let days: [WidgetSnapshot.Day] = FactPeriods.days(in: week, calendar: calendar).map { (day: Date) -> WidgetSnapshot.Day in
            let work: ActivityDayTotal = DaySummary.total(activity: .work, day: day, inputs: inputs, base: facts.base,
                                                          now: now, calendar: calendar)
            let study: ActivityDayTotal = DaySummary.total(activity: .education, day: day, inputs: inputs, base: facts.base,
                                                           now: now, calendar: calendar)
            return WidgetSnapshot.Day(date: day,
                                      workMinutes: work.seconds / 60 - pausedMinutes(facts.running, .work, day: day, now: now, calendar: calendar),
                                      studyMinutes: study.seconds / 60 - pausedMinutes(facts.running, .education, day: day, now: now, calendar: calendar))
        }
        var running: WidgetSnapshot.Running? = nil
        if let s = facts.running {
            running = WidgetSnapshot.Running(id: s.id, activityRaw: s.activity.rawValue, placeName: showPlace ? s.placeName : nil,
                                             start: s.start, plannedEnd: plannedEnd(for: s, shifts: facts.shifts, now: now))
        }
        return WidgetSnapshot(generatedAt: now, moduleEnabled: moduleEnabled, running: running,
                              weekStart: week.start, weekEnd: week.end, days: days, upcoming: upcoming(facts.withoutLeaveShifts(calendar: calendar).shifts, now: now),
                              picks: picks, jar: jar, exam: exam, bigDays: bigDays, plan: plan(facts, classes: classes, now: now, calendar: calendar),
                              city: city, tasks: tasks, payday: payday)
    }

    /// Sans la session en cours : le widget l'ajoute lui-même, à la minute de l'affichage.
    static func city(_ facts: AppFacts, now: Date, calendar: Calendar) -> WidgetSnapshot.City {
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        var done: AppFacts = facts
        done.sessions = facts.sessions.filter { !$0.isRunning }
        return WidgetSnapshot.City(month: month.start, blocks: CityMonth.blocks(facts: done, month: month, now: now, calendar: calendar))
    }

    static let planDays: Int = 14
    static let maximumPlan: Int = 80

    /// Congés retirés. Deux semaines d'avance : le widget reste juste sans ouvrir l'app.
    static func plan(_ facts: AppFacts, classes: [ClassSlot], now: Date, calendar: Calendar) -> [WidgetSnapshot.Slot] {
        let today: Date = calendar.startOfDay(for: now)
        let end: Date = calendar.date(byAdding: .day, value: planDays, to: today) ?? today
        let near: [ShiftFact] = facts.shifts.filter { (s: ShiftFact) -> Bool in
            return s.end > today && s.start < end && !(s.activity == .work && PlanningWeekRules.isOnLeave(s, leaves: facts.leaves, calendar: calendar))
        }
        var slots: [WidgetSnapshot.Slot] = ShiftChain.merged(near).map { (shift: ShiftFact) -> WidgetSnapshot.Slot in
            let isDone: Bool = shift.start <= now && facts.sessions.contains { $0.end != nil && ShiftChain.covers($0, shift, now: now) }
            return WidgetSnapshot.Slot(start: shift.start, end: shift.end, activityRaw: shift.activity.rawValue, isDone: isDone ? true : nil)
        }
        for c in classes where c.end > today && c.start < end && !slots.contains(where: { $0.activity == .education && $0.start < c.end && $0.end > c.start }) {
            slots.append(WidgetSnapshot.Slot(start: c.start, end: c.end, activityRaw: ActivityType.education.rawValue))
        }
        return Array(slots.sorted { $0.start < $1.start }.prefix(maximumPlan))
    }

    /// Les jours d'aujourd'hui à la dernière épreuve.
    static func exam(_ period: ExamPeriod?, facts: AppFacts, school: EcoleSnapshot, now: Date, calendar: Calendar) -> WidgetSnapshot.Exam? {
        guard let period = period else { return nil }
        let days: [ExamPathDay] = ExamPath.days(period, facts: facts, isBreak: SchoolCalendarRules.breakTest(in: school.breaks, zone: school.zone, calendar: calendar),
                                                now: now, calendar: calendar).filter { $0 != .none }
        if days.isEmpty { return nil }
        return WidgetSnapshot.Exam(name: period.title, firstDay: calendar.startOfDay(for: now), path: days.map { $0.rawValue }.joined())
    }

    static let maximumTasks: Int = 20

    /// Dans l'ordre de l'écran : en retard, aujourd'hui, puis la suite.
    static func tasks(_ data: TodosData, now: Date, calendar: Calendar) -> [WidgetSnapshot.TodoLine] {
        return Todos.groups(data, now: now, calendar: calendar).flatMap { $0.items }.prefix(maximumTasks)
            .map { WidgetSnapshot.TodoLine(id: $0.id, text: $0.text, day: $0.day, minutes: $0.minutes, cue: $0.cue?.title) }
    }

    /// Quatre virements d'avance. `plan` : ton solde noté, s'il est encore bon.
    static func payday(rule: ArgentPayDayRule?, plan: UntilPayday.Plan?, now: Date, calendar: Calendar) -> WidgetSnapshot.Payday? {
        guard let rule = rule else { return nil }
        var dates: [Date] = [ArgentPayDay.next(after: calendar.startOfDay(for: now), rule: rule, calendar: calendar).date]
        while dates.count < 4, let last = dates.last { dates.append(UntilPayday.payday(rule: rule, now: last, calendar: calendar)) }
        // Un virement attendu aujourd'hui passe avant le solde, qui parle du suivant.
        let dry: Date? = plan?.payday == dates.first ? plan?.days.first { !$0.isHeld }?.date : nil
        return WidgetSnapshot.Payday(dates: dates, dry: dry)
    }

    static let maximumBigDays: Int = 6

    static func bigDays(_ data: BigDaysData, now: Date, calendar: Calendar) -> [WidgetSnapshot.BigDay] {
        return BigDays.ordered(data, now: now, calendar: calendar).filter { BigDays.daysLeft($0, now: now, calendar: calendar) >= 0 }.prefix(maximumBigDays)
            .map { WidgetSnapshot.BigDay(name: $0.name, symbol: BigDays.symbol($0), date: $0.date) }
    }

    /// Le premier objectif pas encore atteint, sinon le premier.
    static func jar(_ goals: [ArgentGoal], symbol: String) -> WidgetSnapshot.Jar? {
        guard let goal = goals.first(where: { !$0.isReached }) ?? goals.first, goal.targetCents > 0 else { return nil }
        return WidgetSnapshot.Jar(name: goal.name, share: min(1, max(0, Double(goal.savedCents) / Double(goal.targetCents))), symbol: symbol)
    }

    static func upcoming(_ shifts: [ShiftFact], now: Date) -> [WidgetSnapshot.Slot] {
        return ShiftChain.merged(shifts)
            .filter { $0.start > now }
            .sorted { $0.start < $1.start }
            .prefix(maximumSlots)
            .map { WidgetSnapshot.Slot(start: $0.start, end: $0.end, activityRaw: $0.activity.rawValue) }
    }

    /// Une proposition pour l'écran d'accueil du téléphone : son nom et sa raison, jamais un montant.
    static func pick(_ pick: SmartPick, symbol: String) -> WidgetPick {
        return WidgetPick(moduleID: pick.moduleID, title: pick.title, reason: pick.reason.contains("€") ? "" : pick.reason,
                          symbol: pick.symbol ?? symbol, toneName: WidgetPick.name(of: pick.tone))
    }

    /// Le widget ajoute la session en cours du début à maintenant : ses pauses non payées sont retirées ici, jour par jour.
    private static func pausedMinutes(_ running: SessionFact?, _ activity: ActivityType, day: Date, now: Date, calendar: Calendar) -> Int {
        guard let s = running, s.activity == activity, !s.unpaid.isEmpty else { return 0 }
        let start: Date = calendar.startOfDay(for: day)
        let end: Date = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return BreaksRules.unpaidSeconds(s.unpaid, from: max(s.start, start), to: min(now, end), now: now) / 60
    }

    /// Fin du créneau prévu qui correspond à la session (même activité, début le plus proche). nil si aucun : on n'invente pas de fin.
    static func plannedEnd(for session: SessionFact, shifts: [ShiftFact], now: Date? = nil) -> Date? {
        let slot: ShiftFact? = ShiftChain.merged(shifts)
            .filter { (s: ShiftFact) -> Bool in
                return s.activity == session.activity
                    && session.start >= s.start.addingTimeInterval(-earlyArrival)
                    && session.start < s.end
            }
            .min(by: { abs($0.start.timeIntervalSince(session.start)) < abs($1.start.timeIntervalSince(session.start)) })
        guard let found = slot, let date = now else { return slot?.end }
        return ShiftChain.reached(found, in: shifts, by: date).end
    }
}
