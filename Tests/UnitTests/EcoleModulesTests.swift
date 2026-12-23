import XCTest
@testable import PersonalLifeTracker

/// Modules École : valeurs attendues écrites à la main. Lundi 16 novembre 2026, heure de Paris.
final class EcoleModulesTests: XCTestCase {
    private let paris: Calendar = TestCalendar.paris

    private func nov(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        return makeDate(paris, 2026, 11, d, h, m)
    }

    // MARK: Nuit courte

    // Fin à 23:00, reprise à 06:30 : 7 h 30, soit 450 min, sous le seuil de 480.
    func testShortNightAlertOpensAtFivePM() {
        let slots: [ShortNightSlot] = [ShortNightSlot(start: nov(16, 18), end: nov(16, 23)),
                                       ShortNightSlot(start: nov(17, 6, 30), end: nov(17, 12))]
        XCTAssertNil(ShortNightRules.alert(now: nov(16, 16, 59), slots: slots, thresholdMinutes: 480, calendar: paris))
        XCTAssertEqual(ShortNightRules.alert(now: nov(16, 17), slots: slots, thresholdMinutes: 480, calendar: paris)?.restMinutes, 450)
        XCTAssertNil(ShortNightRules.alert(now: nov(16, 17), slots: slots, thresholdMinutes: 450, calendar: paris))
    }

    func testShortNightReminderAtEightPMAndSilentDuringExams() {
        let slots: [ShortNightSlot] = [ShortNightSlot(start: nov(16, 18), end: nov(16, 23)),
                                       ShortNightSlot(start: nov(17, 6, 30), end: nov(17, 12))]
        var snapshot: EcoleSnapshot = EcoleSnapshot()
        let list: [ModuleReminder] = EcoleReminders.shortNights(slots: slots, snapshot: snapshot, active: [],
                                                                now: nov(16, 9), calendar: paris)
        XCTAssertEqual(list.map { $0.date }, [nov(16, 20)])
        snapshot.examPeriod = ExamPeriod(title: "Bac", startDay: nov(16, 0), endDay: nov(20, 0))
        XCTAssertTrue(EcoleReminders.shortNights(slots: slots, snapshot: snapshot, active: ["exam_mode"],
                                                 now: nov(16, 9), calendar: paris).isEmpty)
    }

    // MARK: Pauses

    // Deux pauses qui se chevauchent : 10:00 à 10:30 et 10:20 à 10:40, soit 40 min.
    func testOverlappingBreaksCountOnce() {
        let breaks: [BreakInterval] = [BreakInterval(start: nov(16, 10), end: nov(16, 10, 30)),
                                       BreakInterval(start: nov(16, 10, 20), end: nov(16, 10, 40))]
        XCTAssertEqual(BreaksRules.breakSeconds(breaks: breaks, sessionStart: nov(16, 9), sessionEnd: nov(16, 17), now: nov(16, 18)), 2400)
        XCTAssertEqual(BreaksRules.deductedSeconds(breaks: breaks, sessionStart: nov(16, 9), sessionEnd: nov(16, 17),
                                                   now: nov(16, 18), isPaid: true), 0)
        XCTAssertEqual(BreaksRules.netSeconds(retainedSeconds: 28_800, deductedSeconds: 2400), 26_400)
    }

    func testBreakReminderSixHoursAfterLastCut() {
        XCTAssertEqual(BreaksRules.reminderDate(sessionStart: nov(16, 9), sessionEnd: nil, breaks: [], afterHours: 6), nov(16, 15))
        let done: [BreakInterval] = [BreakInterval(start: nov(16, 12), end: nov(16, 12, 30))]
        XCTAssertEqual(BreaksRules.reminderDate(sessionStart: nov(16, 9), sessionEnd: nil, breaks: done, afterHours: 6), nov(16, 18, 30))
        let running: [BreakInterval] = [BreakInterval(start: nov(16, 12), end: nil)]
        XCTAssertNil(BreaksRules.reminderDate(sessionStart: nov(16, 9), sessionEnd: nil, breaks: running, afterHours: 6))
    }

    // MARK: Notes

    func testNoteTagsAndSearch() {
        XCTAssertEqual(DayNotesRules.parseTags("#rush, Rush; formation\n , "), ["rush", "formation"])
        let note = DayNote(id: UUID(), day: nov(16, 0), text: "Grosse journée", tags: ["rush"], sessionUID: nil,
                           createdAt: nov(16, 20), updatedAt: nov(16, 20))
        XCTAssertNil(note.mood)
        XCTAssertEqual(DayNotesRules.search([note], query: "journee rush").count, 1)
        XCTAssertEqual(DayNotesRules.search([note], query: "client").count, 0)
    }

    // MARK: Trajet

    // Début 18:00, 22 min de route, 10 min de marge : départ 17:28 (exemple de la section 35).
    func testDepartureTimeFromSpecExample() {
        XCTAssertEqual(TravelDepartureRules.departure(shiftStart: nov(16, 18), travelSeconds: 22 * 60, marginMinutes: 10), nov(16, 17, 28))
        XCTAssertEqual(TravelDepartureRules.lateMinutes(now: nov(16, 17, 44), travelSeconds: 22 * 60, shiftStart: nov(16, 18)), 6)
    }

    // MARK: Emploi du temps

    private func timetable() -> SchoolTimetable {
        let maths = SchoolCourse(subject: "Maths", weekday: 1, startMinutes: 8 * 60, endMinutes: 10 * 60)
        let sport = SchoolCourse(subject: "Sport", weekday: 1, startMinutes: 14 * 60, endMinutes: 16 * 60, week: "B")
        return SchoolTimetable(courses: [maths, sport], referenceWeekA: "2026-11-16")
    }

    func testWeekLetterAlternates() {
        XCTAssertEqual(SchoolTimetableRules.weekLetter(on: nov(22, 23), referenceWeekA: "2026-11-18", calendar: paris), "A")
        XCTAssertEqual(SchoolTimetableRules.weekLetter(on: nov(23, 0), referenceWeekA: "2026-11-18", calendar: paris), "B")
        XCTAssertEqual(SchoolTimetableRules.weekLetter(on: nov(9, 12), referenceWeekA: "2026-11-18", calendar: paris), "B")
        XCTAssertNil(SchoolTimetableRules.weekLetter(on: nov(16, 12), referenceWeekA: nil, calendar: paris))
    }

    private func course(_ week: String) -> SchoolCourse {
        return SchoolCourse(subject: week, weekday: 1, startMinutes: 8 * 60, endMinutes: 9 * 60, week: week)
    }

    private func mondayWeeks(_ table: SchoolTimetable, count: Int, isOff: (Date) -> Bool = { _ in return false }) -> [String] {
        return SchoolTimetableRules.occurrences(table, from: nov(16, 7), days: count * 7, isOff: isOff, calendar: paris)
            .map { $0.subject }
    }

    func testChosenOrderOfSchoolWeeks() {
        var table = SchoolTimetable(courses: [course("A"), course("B"), course("C")], referenceWeekA: "2026-11-16")
        // Sans ordre : les lettres qui ont des cours.
        XCTAssertEqual(SchoolTimetableRules.sequence(table), [0, 1, 2])
        table.order = [2, 0, 1]
        XCTAssertEqual(mondayWeeks(table, count: 4), ["C", "A", "B", "C"])
        table.order = [0, 1, 1, 0]
        XCTAssertEqual(mondayWeeks(table, count: 5), ["A", "B", "B", "A", "A"])
        XCTAssertEqual(SchoolTimetableRules.missingLetters(table), ["C"])
        XCTAssertEqual(SchoolTimetableRules.weekLetter(on: nov(9, 12), referenceWeekA: "2026-11-16", order: [0, 1, 2], calendar: paris), "C")
    }

    func testCourseWeeksOfferedInTheSheet() {
        var table: SchoolTimetable = timetable()
        XCTAssertEqual(SchoolTimetableRules.sequence(table), [0, 1])
        XCTAssertEqual(SchoolTimetableRules.courseWeeks(table, current: "all"), ["A", "B"])
        XCTAssertEqual(SchoolTimetableRules.courseWeeks(table, current: "D"), ["A", "B", "D"])
        table.order = [2, 0, 1]
        XCTAssertEqual(SchoolTimetableRules.courseWeeks(table, current: "all"), ["A", "B", "C"])
    }

    func testCurrentSchoolWeekByPosition() {
        var table = SchoolTimetable(courses: [course("A"), course("B")], order: [0, 1, 1, 0])
        table = SchoolTimetableRules.anchoring(table, position: 2, on: nov(18, 12), isOff: { _ in return false }, calendar: paris)
        XCTAssertEqual(table.referenceWeekA, "2026-11-02")
        XCTAssertEqual(mondayWeeks(table, count: 3), ["B", "A", "A"])
    }

    func testHolidayWeeksCanBeSkipped() {
        // Vacances du 23 au 29 novembre, et un seul lundi férié le 7 décembre.
        let isOff: (Date) -> Bool = { (d: Date) -> Bool in
            return (d >= self.nov(23, 0) && d < self.nov(30, 0)) || self.paris.isDate(d, inSameDayAs: makeDate(self.paris, 2026, 12, 7, 0, 0))
        }
        var table = SchoolTimetable(courses: [course("A"), course("B")], referenceWeekA: "2026-11-16")
        XCTAssertEqual(mondayWeeks(table, count: 4, isOff: isOff), ["A", "A"])
        table.skipsHolidays = true
        // La semaine de vacances ne compte pas ; la semaine du 7, ouverte dès le mardi, compte.
        XCTAssertEqual(mondayWeeks(table, count: 5, isOff: isOff), ["A", "B", "B"])
        XCTAssertEqual(SchoolTimetableRules.position(table, on: nov(9, 12), isOff: isOff, calendar: paris), 1)
        // « Cette semaine c'est la B » après les vacances, puis option retirée : la semaine en cours ne bouge pas.
        let chosen = SchoolTimetableRules.anchoring(table, position: 1, on: nov(30, 12), isOff: isOff, calendar: paris)
        XCTAssertEqual(chosen.referenceWeekA, "2026-11-16")
        let back = SchoolTimetableRules.keepingPosition(chosen, on: nov(30, 12), isOff: isOff, calendar: paris) { $0.skipsHolidays = nil }
        XCTAssertEqual(SchoolTimetableRules.position(back, on: nov(30, 12), isOff: isOff, calendar: paris), 1)
        XCTAssertEqual(back.referenceWeekA, "2026-11-23")
    }

    func testTimetableSavedBeforeOrdersStillLoads() throws {
        let old = Data("{\"courses\":[],\"referenceWeekA\":\"2026-11-16\",\"cancelled\":[]}".utf8)
        let table = try JSONDecoder().decode(SchoolTimetable.self, from: old)
        XCTAssertNil(table.order)
        XCTAssertNil(table.skipsHolidays)
        XCTAssertEqual(SchoolTimetableRules.sequence(table), [0, 1])
    }

    func testOccurrencesFollowAlternanceVacationsAndCancellations() {
        var table: SchoolTimetable = timetable()
        let week: [CourseOccurrence] = SchoolTimetableRules.occurrences(table, from: nov(16, 7), days: 14,
                                                                        isOff: { _ in return false }, calendar: paris)
        XCTAssertEqual(week.map { $0.start }, [nov(16, 8), nov(23, 8), nov(23, 14)])
        table.cancelled = [SchoolTimetableRules.cancelKey(courseID: table.courses[0].id, day: nov(16, 0), calendar: paris)]
        let after: [CourseOccurrence] = SchoolTimetableRules.occurrences(table, from: nov(16, 7), days: 1,
                                                                         isOff: { _ in return false }, calendar: paris)
        XCTAssertEqual(after.map { $0.isCancelled }, [true])
        XCTAssertTrue(SchoolTimetableRules.occurrences(table, from: nov(16, 7), days: 14, isOff: { _ in return true },
                                                       calendar: paris).isEmpty)
    }

    // Le 11 novembre est férié : pas de cours même sans le module calendrier.
    func testNoClassOnPublicHoliday() {
        XCTAssertTrue(EcoleClasses.isOff(nov(11, 9), snapshot: EcoleSnapshot(), active: [], calendar: paris))
        XCTAssertFalse(EcoleClasses.isOff(nov(12, 9), snapshot: EcoleSnapshot(), active: [], calendar: paris))
    }

    func testICSReadsEventsAndRepeats() {
        let text: String = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Physi\r\n que\r\nDTSTART:20261116T070000Z\r\nDTEND:20261116T080000Z\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nDTSTART;TZID=Europe/Paris:20261117T100000\r\nDTEND;TZID=Europe/Paris:20261117T110000\r\nRRULE:FREQ=WEEKLY;COUNT=2\r\nEND:VEVENT\r\nEND:VCALENDAR"
        let result: ICSParseResult = ICSTimetableParser.parse(text, calendar: paris, now: nov(16, 7))
        XCTAssertEqual(result.events, [ICSEvent(title: "Physique", start: nov(16, 8), end: nov(16, 9)),
                                       ICSEvent(title: "Cours", start: nov(17, 10), end: nov(17, 11)),
                                       ICSEvent(title: "Cours", start: nov(24, 10), end: nov(24, 11))])
        XCTAssertEqual(result.skipped, 0)
    }

    // MARK: Budget

    // 168 h - 30 h de cours - 5 x 40 min - 10 h de révision - 7 x (8 h + 4 h) = 40 h 40 = 2440 min.
    func testExamBudgetFromHandComputedWeek() {
        let budget: ExamBudget = ExamBudgetRules.budget(classMinutes: 30 * 60, classDays: 5, settings: ExamBudgetSettings())
        XCTAssertEqual(budget.travelMinutes, 200)
        XCTAssertEqual(budget.workMinutes, 2440)
        XCTAssertEqual(ExamBudgetRules.budget(classMinutes: 100 * 60, classDays: 5, settings: ExamBudgetSettings()).workMinutes, 0)
    }

    /// Dimanche 18 h : 6 h avant minuit, dont 3 h de repos. Il en reste 3, pas les 40 h 40 de la semaine.
    func testWhatIsStillPossibleShrinksWithTheWeek() {
        let week: DateInterval = DateInterval(start: nov(16, 0), end: nov(23, 0))
        let budget: ExamBudget = ExamBudgetRules.budget(classMinutes: 30 * 60, classDays: 5, settings: ExamBudgetSettings())
        func room(_ now: Date, revision: Int = 600, planned: Int = 0) -> Int {
            return ExamBudgetRules.room(classes: [], revisionDone: revision, plannedMinutes: planned, settings: ExamBudgetSettings(), week: week,
                                        now: now, calendar: paris)
        }
        XCTAssertEqual(room(nov(22, 18)), 180)
        XCTAssertEqual(room(nov(22, 18), planned: 60), 120)
        XCTAssertEqual(room(nov(22, 18), revision: 540), 120)
        XCTAssertEqual(ExamBudgetRules.left(budget: budget, workMinutes: 0, room: room(nov(22, 18))), 180)
        XCTAssertEqual(ExamBudgetRules.left(budget: budget, workMinutes: 0, room: room(nov(16, 0))), 2440)
        XCTAssertEqual(ExamBudgetRules.left(budget: budget, workMinutes: 2500, room: 0), -60)
    }

    func testApproachStartsThirtyDaysBefore() {
        let period = ExamPeriod(title: "Bac", startDay: makeDate(paris, 2026, 12, 16, 0, 0), endDay: makeDate(paris, 2026, 12, 20, 0, 0))
        XCTAssertTrue(ExamBudgetRules.isApproaching(period, now: nov(16, 9), calendar: paris))
        XCTAssertFalse(ExamBudgetRules.isApproaching(period, now: nov(15, 9), calendar: paris))
        XCTAssertFalse(ExamBudgetRules.isApproaching(nil, now: nov(16, 9), calendar: paris))
    }

    // MARK: Cours contre travail

    func testConflictCountsOnlyOverlappedClassMinutes() {
        let shift = ShiftFact(start: nov(17, 9), end: nov(17, 13))
        let classes: [ClassSlot] = [ClassSlot(subject: "Maths", start: nov(17, 8), end: nov(17, 10), placeUID: nil),
                                    ClassSlot(subject: "SI", start: nov(17, 13), end: nov(17, 15), placeUID: nil)]
        let found: [ClassWorkConflict] = ClassWorkRules.conflicts(shifts: [shift], classes: classes, now: nov(16, 9))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.missedMinutes, 60)
        XCTAssertEqual(found.first?.classes.map { $0.subject }, ["Maths"])
    }

    // MARK: Accueil

    func testConflictNudgeUrgentWithin48HoursAndHiddenOnceDecided() {
        var facts: AppFacts = AppFacts()
        let shift = ShiftFact(start: nov(17, 9), end: nov(17, 13))
        facts.shifts = [shift, ShiftFact(start: nov(17, 8), end: nov(17, 10), activity: .education)]
        var snapshot: EcoleSnapshot = EcoleSnapshot()
        let active: Set<String> = ["class_work_tradeoff"]
        let nudges: [ModuleNudge] = EcoleNudges.all(facts: facts, snapshot: snapshot, active: active, now: nov(16, 9), calendar: paris)
        XCTAssertEqual(nudges.map { $0.priority }, [100])
        snapshot.decidedConflicts = ["\(shift.id.uuidString)-\(Int(shift.start.timeIntervalSince1970))"]
        XCTAssertTrue(EcoleNudges.all(facts: facts, snapshot: snapshot, active: active, now: nov(16, 9), calendar: paris).isEmpty)
    }

    func testInactiveModulesSayNothing() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: nov(16, 18), end: nov(16, 23)), ShiftFact(start: nov(17, 6, 30), end: nov(17, 12))]
        XCTAssertTrue(EcoleNudges.all(facts: facts, snapshot: EcoleSnapshot(), active: [], now: nov(16, 18), calendar: paris).isEmpty)
        let on: [ModuleNudge] = EcoleNudges.all(facts: facts, snapshot: EcoleSnapshot(), active: ["short_night"],
                                                now: nov(16, 18), calendar: paris)
        XCTAssertEqual(on.map { $0.id }, ["short_night-2026-11-17"])
    }

    // MARK: Moments de révision

    func testStudyDayPartsFollowEachOther() {
        XCTAssertEqual(StudyDayPart.morning.startMinutes, StudyDayPart.all.startMinutes)
        XCTAssertEqual(StudyDayPart.morning.endMinutes, 720)
        XCTAssertEqual(StudyDayPart.afternoon.startMinutes, 720)
        XCTAssertEqual(StudyDayPart.afternoon.endMinutes, 1080)
        XCTAssertEqual(StudyDayPart.evening.startMinutes, 1080)
        XCTAssertEqual(StudyDayPart.evening.endMinutes, StudyDayPart.all.endMinutes)
    }

    func testCopyingADaySkipsCoursesAlreadyThere() {
        let courses = [SchoolCourse(subject: "Maths", weekday: 1, startMinutes: 480, endMinutes: 540),
                       SchoolCourse(subject: "Anglais", weekday: 1, startMinutes: 540, endMinutes: 600),
                       SchoolCourse(subject: "Maths", weekday: 2, startMinutes: 480, endMinutes: 540)]
        let copies = SchoolTimetableRules.copies(of: courses, from: 1, to: 2)
        XCTAssertEqual(copies.map { $0.subject }, ["Anglais"])
        XCTAssertEqual(copies.map { $0.weekday }, [2])
        XCTAssertNotEqual(copies.first?.id, courses[1].id)
        XCTAssertEqual(SchoolTimetableRules.copies(of: courses, from: 1, to: 1).count, 0)
    }

    func testNextCourseFollowsTheLastOneOfTheDay() {
        let courses = [SchoolCourse(subject: "Maths", weekday: 1, startMinutes: 480, endMinutes: 590)]
        let next = SchoolTimetableRules.suggestedSlot(courses, weekday: 1)
        XCTAssertEqual(next.start, 590)
        XCTAssertEqual(next.end, 700)
        XCTAssertEqual(SchoolTimetableRules.suggestedSlot(courses, weekday: 3).start, 480)
    }

    func testTimetableChangeListsRemovedAndAddedCourses() {
        let id = UUID()
        func course(_ hour: Int, cancelled: Bool = false) -> CourseOccurrence {
            let start = makeDate(TestCalendar.utc, 2026, 11, 17, hour, 0)
            return CourseOccurrence(courseID: id, subject: "Maths", start: start, end: start.addingTimeInterval(3600),
                                    placeUID: nil, isCancelled: cancelled)
        }
        let now = makeDate(TestCalendar.utc, 2026, 11, 16, 12, 0)
        let moved = SchoolTimetableRules.changes(before: [course(8)], after: [course(10)], now: now)
        XCTAssertEqual(moved.removed, [course(8)])
        XCTAssertEqual(moved.added, [course(10)])
        let off = SchoolTimetableRules.changes(before: [course(8)], after: [course(8, cancelled: true)], now: now)
        XCTAssertEqual(off.removed, [course(8)])
        XCTAssertEqual(off.added, [])
    }
}
