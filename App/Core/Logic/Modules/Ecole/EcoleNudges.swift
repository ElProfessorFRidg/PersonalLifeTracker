import Foundation

/// Messages d'Accueil du groupe École : un au plus par module, seulement quand il sert maintenant.
enum EcoleNudges {

    static func all(facts: AppFacts, snapshot: EcoleSnapshot, active: Set<String>,
                    now: Date, calendar: Calendar) -> [ModuleNudge] {
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active,
                                                      from: now, days: ClassWorkRules.horizonDays, calendar: calendar)
        var result: [ModuleNudge?] = []
        if active.contains("school_calendar") { result.append(calendarNudge(snapshot, now, calendar)) }
        if active.contains("exam_mode") { result.append(examNudge(snapshot, now, calendar)) }
        if active.contains("study_slots") {
            var taken: AppFacts = facts
            if active.contains(Driving.moduleID) { taken.shifts += Driving.shifts(DrivingData.load()) }
            result.append(studyNudge(taken, snapshot, classes, now, calendar))
        }
        if active.contains("short_night") { result.append(nightNudge(facts, snapshot, classes, now, calendar)) }
        if active.contains("breaks") { result.append(breakNudge(facts, snapshot, now, calendar)) }
        if active.contains("travel_departure") { result.append(travelNudge(facts, snapshot, classes, now, calendar)) }
        if active.contains("school_timetable") { result.append(timetableNudge(snapshot, active, classes, now, calendar)) }
        if active.contains("exam_budget") { result.append(budgetNudge(facts, snapshot, classes, now, calendar)) }
        if active.contains("class_work_tradeoff") { result.append(conflictNudge(facts, snapshot, classes, now, calendar)) }
        if active.contains("parcoursup") { result.append(Parcoursup.nudge(data: ParcoursupData.load(), now: now, calendar: calendar)) }
        if active.contains("homework") { result.append(Homeworks.nudge(data: HomeworkData.load(), now: now, calendar: calendar)) }
        if active.contains(Grades.moduleID) || active.contains("homework") { result.append(Grades.nudge(homework: HomeworkData.load().items, data: GradesData.load(), now: now, calendar: calendar)) }
        if active.contains("flashcards") {
            let next: Date = tomorrow(now, calendar)
            result.append(Flashcards.nudge(cards: FlashcardData.load().cards, tomorrow: classes.filter { calendar.isDate($0.start, inSameDayAs: next) }.map { $0.subject },
                                           exam: active.contains("exam_mode") ? snapshot.examPeriod?.next(after: now) : nil, now: now, calendar: calendar))
        }
        return result.compactMap { $0 }
    }

    private static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        return SchoolCalendarRules.dayText(date, calendar: calendar)
    }

    private static func tomorrow(_ now: Date, _ calendar: Calendar) -> Date {
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    }

    static func calendarNudge(_ s: EcoleSnapshot, _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        let next: Date = tomorrow(now, calendar)
        if let holiday = SchoolCalendarRules.holiday(on: next, calendar: calendar) {
            return ModuleNudge(id: "school_calendar-\(dayKey(next, calendar))", moduleID: "school_calendar", priority: 40,
                               symbol: "flag", tone: .neutral, title: "Demain, c'est férié", message: holiday.name)
        }
        for span in SchoolCalendarRules.breaks(s.breaks, zone: s.zone, calendar: calendar) {
            let days: Int = SchoolCalendarRules.daysBetween(now, span.start, calendar: calendar)
            if days >= 1 && days <= 7 {
                let lead: String = days == 1 ? "Demain" : "Dans \(days) jours"
                return ModuleNudge(id: "school_calendar-\(span.item.id)", moduleID: "school_calendar", priority: 40,
                                   symbol: "sun.max", title: span.item.name, message: "\(lead), pense à ton planning.")
            }
        }
        return nil
    }

    static func examNudge(_ s: EcoleSnapshot, _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        guard let period = s.examPeriod,
              !ExamModeRules.isSkipped(skippedDay: s.examSkippedDay, now: now, calendar: calendar),
              let text = ExamModeRules.periodText(period, now: now, calendar: calendar) else { return nil }
        let exam: String? = ExamModeRules.nextExam(in: period, now: now)
            .map { ExamModeRules.examText($0, now: now, calendar: calendar) }
        return ModuleNudge(id: "exam_mode-\(ExamModeRules.nextExam(in: period, now: now).map { dayKey($0.start, calendar) } ?? "fin")", moduleID: "exam_mode", priority: 70,
                           symbol: "graduationcap", tone: .study, title: text, message: exam ?? "Les rappels se font discrets.")
    }

    static func studyNudge(_ facts: AppFacts, _ s: EcoleSnapshot, _ classes: [ClassSlot],
                           _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        guard ExamBudgetRules.isApproaching(s.examPeriod, now: now, calendar: calendar),
              let period = s.examPeriod,
              !ExamModeRules.isSkipped(skippedDay: s.examSkippedDay, now: now, calendar: calendar) else { return nil }
        var busy: [StudyBusy] = facts.withoutLeaveShifts(calendar: calendar).shifts.map { StudyBusy(start: $0.start, end: $0.end) }
        busy += facts.sessions.map { StudyBusy(start: $0.start, end: $0.end ?? now) }
        busy += classes.map { StudyBusy(start: $0.start, end: $0.end) }
        var config: StudySlotConfig = StudySlotConfig()
        config.horizonDays = 2
        busy += LivedShifts.likely(facts, from: now, days: config.horizonDays, now: now, calendar: calendar).map { StudyBusy(start: $0.start, end: $0.end) }
        let exams: [StudyExam] = period.exams.map { StudyExam(title: $0.title, start: $0.start) }
        guard let slot = StudySlotsRules.slots(now: now, busy: busy, exams: exams, config: config, calendar: calendar).first
        else { return nil }
        let day: String = StudySlotsRules.dayLabel(slot.start, now: now, calendar: calendar).lowercased()
        return ModuleNudge(id: "study_slots-\(dayKey(slot.start, calendar))", moduleID: "study_slots", priority: 40,
                           symbol: "book.fill", tone: .study, title: "Un créneau pour réviser",
                           message: "\(Formatting.duration(minutes: slot.minutes)) \(day) à \(Formatting.clock(slot.start, calendar: calendar)).")
    }

    static func nightNudge(_ facts: AppFacts, _ s: EcoleSnapshot, _ classes: [ClassSlot],
                           _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        let slots: [ShortNightSlot] = EcoleClasses.nightSlots(facts: facts, classes: classes, calendar: calendar)
        guard let night = ShortNightRules.alert(now: now, slots: slots, thresholdMinutes: s.nightThresholdMinutes,
                                                calendar: calendar) else { return nil }
        return ModuleNudge(id: "short_night-\(dayKey(night.nextStart, calendar))", moduleID: "short_night", priority: 70,
                           symbol: "moon.zzz", title: ShortNightRules.title,
                           message: ShortNightRules.message(night, calendar: calendar))
    }

    static func breakNudge(_ facts: AppFacts, _ s: EcoleSnapshot, _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        guard s.breakMode != BreakMode.none, let session = facts.running, session.activity == .work else { return nil }
        let breaks: [BreakInterval] = s.breaksBySession[session.id] ?? []
        guard let due = BreaksRules.reminderDate(sessionStart: session.start, sessionEnd: nil, breaks: breaks,
                                                 afterHours: s.breakReminderHours), now >= due else { return nil }
        return ModuleNudge(id: "breaks-\(session.id.uuidString)", moduleID: "breaks", priority: 70,
                           symbol: "pause.circle", title: "Une pause ?",
                           message: BreaksRules.reminderMessage(hours: s.breakReminderHours))
    }

    static func travelNudge(_ facts: AppFacts, _ s: EcoleSnapshot, _ classes: [ClassSlot],
                            _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        if facts.running != nil { return nil }
        let shifts: [TravelShift] = EcoleClasses.travelShifts(facts: facts, classes: classes, calendar: calendar)
        guard let shift = TravelDepartureRules.nextShift(shifts: shifts, now: now) else { return nil }
        let seconds: Int = HomeTravel.estimate(to: shift.placeUID, arrival: shift.start, places: facts.places,
                                                 settings: s.travel, calendar: calendar).seconds
        let departure: Date = TravelDepartureRules.departure(shiftStart: shift.start, travelSeconds: seconds,
                                                             marginMinutes: s.travel.marginMinutes)
        guard TravelDepartureRules.isInWindow(now: now, shiftStart: shift.start, departure: departure,
                                              windowMinutes: s.travel.windowMinutes) else { return nil }
        let late: Bool = now >= departure
        let title: String = late ? "Pars maintenant" : TravelDepartureRules.headline(departure: departure, calendar: calendar)
        let place: String = facts.place(shift.placeUID)?.name ?? "ton lieu"
        return ModuleNudge(id: "travel_departure-\(Int(shift.start.timeIntervalSince1970))", moduleID: "travel_departure",
                           priority: late ? 100 : 70, symbol: "figure.walk", title: title,
                           message: "\(place) à \(Formatting.clock(shift.start, calendar: calendar)), estimation.")
    }

    static func timetableNudge(_ s: EcoleSnapshot, _ active: Set<String>, _ classes: [ClassSlot],
                               _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        let cancelled: CourseOccurrence? = SchoolTimetableRules.occurrences(
            s.timetable, from: now, days: 2,
            isOff: EcoleClasses.offTest(snapshot: s, active: active, calendar: calendar),
            calendar: calendar)
            .first(where: { $0.isCancelled && $0.end > now })
        if let c = cancelled {
            return ModuleNudge(id: "school_timetable-off-\(c.id)", moduleID: "school_timetable", priority: 70,
                               symbol: "calendar.badge.minus", tone: .study, title: "Un créneau s'est libéré",
                               message: "\(c.subject) annulé, à \(Formatting.clock(c.start, calendar: calendar)).")
        }
        let next: Date = tomorrow(now, calendar)
        guard calendar.component(.hour, from: now) >= 18,
              let first = classes.first(where: { calendar.isDate($0.start, inSameDayAs: next) }) else { return nil }
        return ModuleNudge(id: "school_timetable-\(dayKey(next, calendar))", moduleID: "school_timetable", priority: 40,
                           symbol: "book.fill", tone: .study,
                           title: "Demain, cours à \(Formatting.clock(first.start, calendar: calendar))",
                           message: first.title)
    }

    static func budgetNudge(_ facts: AppFacts, _ s: EcoleSnapshot, _ classes: [ClassSlot],
                            _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        guard ExamBudgetRules.isApproaching(s.examPeriod, now: now, calendar: calendar) else { return nil }
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        // La semaine entière, jours passés compris.
        let load = ExamBudgetRules.classLoad(classes, week: week, calendar: calendar)
        let budget: ExamBudget = ExamBudgetRules.budget(classMinutes: load.minutes, classDays: load.days, settings: s.budget)
        let work: Int = ExamBudgetRules.workMinutes(facts: facts, week: week, now: now, calendar: calendar)
        if work <= budget.workMinutes { return nil }
        return ModuleNudge(id: "exam_budget-\(dayKey(week.start, calendar))", moduleID: "exam_budget", priority: 70,
                           symbol: "hourglass", tone: .study, title: "Budget de travail dépassé",
                           message: "\(Formatting.duration(minutes: work)) cette semaine pour un budget de \(Formatting.duration(minutes: budget.workMinutes)).")
    }

    static func conflictNudge(_ facts: AppFacts, _ s: EcoleSnapshot, _ classes: [ClassSlot],
                              _ now: Date, _ calendar: Calendar) -> ModuleNudge? {
        let open: [ClassWorkConflict] = ClassWorkRules.conflicts(shifts: facts.withoutLeaveShifts(calendar: calendar).shifts, classes: classes, now: now)
            .filter { !s.decidedConflicts.contains($0.id) }
        guard let first = open.first else { return nil }
        let soon: Bool = first.shift.start.timeIntervalSince(now) <= 48 * 3600
        return ModuleNudge(id: "class_work_tradeoff-\(first.id)", moduleID: "class_work_tradeoff", priority: soon ? 100 : 70,
                           symbol: "arrow.left.arrow.right", tone: .study, title: "Taf et cours en même temps",
                           message: "\(DonneesText.dayTitle(first.shift.start, calendar: calendar)), à \(Formatting.clock(first.shift.start, calendar: calendar)).")
    }
}
