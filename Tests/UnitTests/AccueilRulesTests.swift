import XCTest
@testable import PersonalLifeTracker

/// Lundi 16 novembre 2026 en UTC. Toutes les valeurs attendues sont calculées à la main.
final class AccueilRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func work(_ start: Date, _ end: Date) -> AccueilSlot {
        return AccueilSlot(start: start, end: end, activity: .work)
    }

    private func idle(_ slots: [AccueilSlot], _ sessions: [SessionFact], work: Int = 0, study: Int = 0, now: Date) -> AccueilIdle {
        return AccueilRules.idle(slots: slots, sessions: sessions, workSeconds: work, studySeconds: study, now: now, calendar: cal)
    }

    // MARK: Créneaux

    func testPlannedClassIsListedOnceAndKeepsItsShift() {
        let shift: ShiftFact = ShiftFact(start: nov16(8, 0), end: nov16(10, 0), activity: .education)
        let taf: ShiftFact = ShiftFact(start: nov16(18, 0), end: nov16(21, 0))
        let classes: [ClassSlot] = [ClassSlot(subject: "Cours", start: nov16(8, 0), end: nov16(10, 0), placeUID: nil),
                                    ClassSlot(subject: "Maths", start: nov16(13, 0), end: nov16(15, 0), placeUID: nil)]
        let slots: [AccueilSlot] = AccueilRules.slots(shifts: [taf, shift], classes: classes)
        XCTAssertEqual(slots.map { $0.start }, [nov16(8, 0), nov16(13, 0), nov16(18, 0)])
        XCTAssertEqual(slots.map { $0.shiftID }, [shift.id, nil, taf.id])
        XCTAssertEqual(slots.map { $0.label }, ["", "Maths", ""])
    }

    // MARK: Centre du cadran

    func testStartedShiftWithoutSessionIsMissed() {
        let slot: AccueilSlot = work(nov16(18, 0), nov16(21, 0))
        XCTAssertEqual(idle([slot], [], now: nov16(19, 12)), .missed(slot, from: nov16(18, 0)))
    }

    /// Sans lieu de cours ni cours notés, un cours ne demande rien. Le taf, si.
    func testAClassNobodyTracksAsksNothing() {
        let lesson: AccueilSlot = AccueilSlot(start: nov16(8, 0), end: nov16(10, 0), activity: .education, label: "Maths")
        let shift: AccueilSlot = work(nov16(9, 0), nov16(12, 0))
        func seen(_ slots: [AccueilSlot], tracks: Bool) -> AccueilIdle {
            return AccueilRules.idle(slots: slots, sessions: [], workSeconds: 0, studySeconds: 0, tracksClasses: tracks, now: nov16(9, 30), calendar: cal)
        }
        XCTAssertEqual(seen([lesson], tracks: false), .inClass(lesson))
        XCTAssertEqual(seen([lesson], tracks: true), .missed(lesson, from: nov16(8, 0)))
        XCTAssertEqual(seen([lesson, shift], tracks: false), .missed(shift, from: nov16(9, 0)))
        XCTAssertFalse(AccueilRules.tracksClasses(AppFacts(), now: nov16(9, 0)))
        XCTAssertTrue(AccueilRules.tracksClasses(AppFacts(places: [PlaceFact(name: "Lycée", type: .cours)]), now: nov16(9, 0)))
        XCTAssertTrue(AccueilRules.tracksClasses(AppFacts(sessions: [SessionFact(activity: .education, start: nov16(8, 0), end: nov16(9, 0))]), now: nov16(9, 0)))
    }

    /// Une course finie à 18:20 : le taf ne peut pas partir de 18:00 sans compter 20 min deux fois.
    func testMissedShiftStartsAfterTheLastSession() {
        let slot: AccueilSlot = work(nov16(18, 0), nov16(21, 0))
        let errand: SessionFact = SessionFact(activity: .shopping, start: nov16(17, 50), end: nov16(18, 20))
        XCTAssertEqual(idle([slot], [errand], now: nov16(19, 0)), .missed(slot, from: nov16(18, 20)))
    }

    func testStoppedShiftShowsTheDayTotal() {
        let slot: AccueilSlot = work(nov16(18, 0), nov16(21, 0))
        let done: SessionFact = SessionFact(start: nov16(18, 4), end: nov16(19, 12))
        XCTAssertEqual(idle([slot], [done], work: 3600, now: nov16(19, 13)), .total(.work, seconds: 3600))
    }

    func testNextShiftComesBackHalfAnHourAfterTheStop() {
        let evening: AccueilSlot = work(nov16(18, 0), nov16(21, 0))
        let morning: SessionFact = SessionFact(activity: .education, start: nov16(8, 0), end: nov16(12, 0))
        XCTAssertEqual(idle([evening], [morning], study: 14_400, now: nov16(12, 29)), .total(.education, seconds: 14_400))
        XCTAssertEqual(idle([evening], [morning], study: 14_400, now: nov16(12, 30)), .next(evening))
    }

    func testTomorrowNeverHidesTodayTotal() {
        let tomorrow: AccueilSlot = work(nov17(18, 0), nov17(21, 0))
        let done: SessionFact = SessionFact(start: nov16(8, 0), end: nov16(12, 0))
        XCTAssertEqual(idle([tomorrow], [done], work: 14_400, now: nov16(20, 0)), .total(.work, seconds: 14_400))
        XCTAssertEqual(idle([tomorrow], [], now: nov16(20, 0)), .next(tomorrow))
        XCTAssertEqual(idle([], [], now: nov16(20, 0)), .nothing)
    }

    // MARK: Cadran

    func testDialCutsANightSessionAtMidnight() {
        let night: SessionFact = SessionFact(start: nov16(22, 0), end: nov17(2, 0))
        XCTAssertEqual(AccueilRules.dial(sessions: [night], slots: [], now: nov16(23, 30), calendar: cal),
                       [DialSegment(startHour: 22, endHour: 24, tone: .work)])
        XCTAssertEqual(AccueilRules.dial(sessions: [night], slots: [], now: nov17(9, 0), calendar: cal),
                       [DialSegment(startHour: 0, endHour: 2, tone: .work)])
    }

    func testDialShowsOnlyWhatRemainsPlanned() {
        let running: SessionFact = SessionFact(start: nov16(18, 0), end: nil)
        let past: AccueilSlot = AccueilSlot(start: nov16(8, 0), end: nov16(10, 0), activity: .education)
        let current: AccueilSlot = work(nov16(18, 0), nov16(21, 0))
        let tomorrow: AccueilSlot = work(nov17(8, 0), nov17(12, 0))
        XCTAssertEqual(AccueilRules.dial(sessions: [running], slots: [past, current, tomorrow], now: nov16(19, 30), calendar: cal),
                       [DialSegment(startHour: 18, endHour: 19.5, tone: .work),
                        DialSegment(startHour: 19.5, endHour: 21, tone: .work, isPlanned: true)])
    }

    func testDialReadsTheHourUnderTheFinger() {
        let morning: SessionFact = SessionFact(activity: .education, start: nov16(8, 0), end: nov16(12, 0), placeName: "Fac")
        let running: SessionFact = SessionFact(start: nov16(18, 4), end: nil)
        let slot: AccueilSlot = work(nov16(18, 0), nov16(21, 0))
        let late: AccueilSlot = work(nov16(22, 0), nov16(23, 0))
        func read(_ hour: Double) -> DialReading {
            return AccueilRules.reading(hour: hour, sessions: [morning, running], slots: [slot, late], now: nov16(19, 0), calendar: cal,
                                        name: { (_: AccueilSlot) in "Supérette" })
        }
        XCTAssertEqual(read(9.5).clock, "09:30")
        XCTAssertEqual(read(9.5).title, "Fac")
        XCTAssertEqual(read(9.5).caption, "08:00 à 12:00")
        XCTAssertEqual(read(12).title, "Rien de noté")
        XCTAssertEqual(read(18.5).title, "Taf")
        XCTAssertEqual(read(18.5).caption, "depuis 18:04")
        XCTAssertEqual(read(20).title, "Supérette")
        XCTAssertEqual(read(20).caption, "prévu, 18:00 à 21:00")
        XCTAssertEqual(read(21).title, "Libre")
        XCTAssertEqual(read(21).caption, "jusqu'à 22:00")
        XCTAssertEqual(read(23.5).caption, "")
    }

    func testDialSummaryReadsSessionsThenPlanning() {
        let running: SessionFact = SessionFact(start: nov16(18, 4), end: nil)
        let slot: AccueilSlot = work(nov16(18, 0), nov16(21, 0))
        XCTAssertEqual(AccueilRules.dialSummary(sessions: [running], slots: [slot], now: nov16(19, 12), calendar: cal),
                       "Taf de 18:04 à maintenant. Taf prévu de 18:00 à 21:00.")
        XCTAssertEqual(AccueilRules.dialSummary(sessions: [], slots: [], now: nov16(19, 12), calendar: cal), "Rien aujourd'hui.")
    }

    // MARK: Question du haut

    func testYesterdayIsAskedWhileASessionRuns() {
        let running: NowCandidate = NowCandidate(id: UUID(), start: nov17(18, 0), end: nil, hasUnresolvedDoubt: false)
        let doubt: NowCandidate = NowCandidate(id: UUID(), start: nov16(12, 4), end: nov16(12, 29), hasUnresolvedDoubt: true)
        XCTAssertEqual(AccueilRules.question(candidates: [doubt, running], postponed: []), doubt.id)
        XCTAssertNil(AccueilRules.question(candidates: [doubt, running], postponed: [doubt.id]))
        XCTAssertNil(AccueilRules.question(candidates: [], postponed: []))
    }

    func testDetectedArrivalIsAskedBeforeYesterday() {
        let running: NowCandidate = NowCandidate(id: UUID(), start: nov17(18, 0), end: nil, hasUnresolvedDoubt: false, needsConfirmation: true)
        let doubt: NowCandidate = NowCandidate(id: UUID(), start: nov16(12, 4), end: nov16(12, 29), hasUnresolvedDoubt: true)
        XCTAssertEqual(AccueilRules.question(candidates: [doubt, running], postponed: []), running.id)
        XCTAssertEqual(AccueilRules.question(candidates: [doubt, running], postponed: [running.id]), doubt.id)
    }

    // MARK: Semaine

    func testGapIsEitherMoreOrLess() {
        XCTAssertEqual(AccueilWeek(doneMinutes: 649, plannedMinutes: 288, quotaMinutes: 780).gap, .more(157))
        // Fait et prévu : 11 h 49 sur 13 h, il manque 1 h 11 au planning.
        XCTAssertEqual(AccueilWeek(doneMinutes: 649, plannedMinutes: 60, quotaMinutes: 780).gap, .less(71))
        XCTAssertEqual(AccueilWeek(doneMinutes: 649, plannedMinutes: 0, quotaMinutes: 780).gap, .left(131))
        XCTAssertEqual(AccueilWeek(doneMinutes: 780, plannedMinutes: 0, quotaMinutes: 780).gap, .even)
        XCTAssertNil(AccueilWeek(doneMinutes: 649, plannedMinutes: 0, quotaMinutes: nil).gap)
    }

    /// 4 h confirmées lundi, 3 h à confirmer jamais comptées, 3 h prévues mardi, contrat de 13 h.
    func testWeekCountsConfirmedSessionsAndRemainingShifts() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 13)]
        facts.sessions = [SessionFact(start: nov16(8, 0), end: nov16(12, 0)),
                          SessionFact(start: nov16(14, 0), end: nov16(17, 0), isConfirmed: false)]
        facts.shifts = [ShiftFact(start: nov17(18, 0), end: nov17(21, 0))]
        let week: AccueilWeek = AccueilRules.week(facts: facts, confirmed: [], now: nov16(20, 0), calendar: cal)
        XCTAssertEqual(week, AccueilWeek(doneMinutes: 240, plannedMinutes: 180, quotaMinutes: 780))
    }

    /// Congé mardi, posé sur le créneau prévu : il n'est plus à faire, et le contrat attend 10 h. Sans créneau, rien ne « reste ».
    func testLeaveIsNeitherPlannedNorLeftToDo() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 13)]
        facts.sessions = [SessionFact(start: nov16(8, 0), end: nov16(12, 0))]
        facts.leaves = [LeaveFact(startDay: nov17(0, 0), endDay: nov17(0, 0))]
        func week() -> AccueilWeek { return AccueilRules.week(facts: facts, confirmed: [], now: nov16(20, 0), calendar: cal) }
        XCTAssertEqual(week(), AccueilWeek(doneMinutes: 240, plannedMinutes: 0, quotaMinutes: 780, isLackExcused: true))
        XCTAssertNil(week().gap)
        facts.shifts = [ShiftFact(start: nov17(18, 0), end: nov17(21, 0))]
        XCTAssertEqual(week().gap, .left(360))
        XCTAssertEqual(week().quotaMinutes, 600)
    }

    func testWeekWithoutContractIsTheConfirmedTotal() {
        let confirmed: [DaySessionInput] = [DaySessionInput(start: nov16(8, 0), end: nov16(12, 0), activity: .work)]
        let week: AccueilWeek = AccueilRules.week(facts: AppFacts(), confirmed: confirmed, now: nov16(20, 0), calendar: cal)
        XCTAssertEqual(week, AccueilWeek(doneMinutes: 240, plannedMinutes: 0, quotaMinutes: nil))
    }

    /// Sept créneaux de 5 h pour 13 h au contrat : 22 h en plus. Une session qui tourne encore ne compte pas dans la semaine d'après.
    func testNextWeekIsComparedToTheContract() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 13)]
        facts.sessions = [SessionFact(start: nov16(8, 0), end: nil)]
        facts.shifts = (23...29).map { (d: Int) -> ShiftFact in return ShiftFact(start: makeDate(cal, 2026, 11, d, 8, 0), end: makeDate(cal, 2026, 11, d, 13, 0)) }
        let week: AccueilWeek? = AccueilRules.nextWeek(facts: facts, now: nov16(20, 0), calendar: cal)
        XCTAssertEqual(week, AccueilWeek(doneMinutes: 0, plannedMinutes: 2100, quotaMinutes: 780))
        XCTAssertEqual(week?.gap, .more(1320))
        XCTAssertNil(AccueilRules.nextWeek(facts: facts, now: nov16(20, 0).addingTimeInterval(7 * 86_400), calendar: cal))
    }

    /// Un créneau posé un jour de congé n'est pas à faire. Sans contrat, le total prévu reste affiché, sans écart.
    func testNextWeekLeavesOutDaysOffAndWorksWithoutContract() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2026, 11, 24, 18, 0), end: makeDate(cal, 2026, 11, 24, 21, 0)),
                        ShiftFact(start: makeDate(cal, 2026, 11, 26, 18, 0), end: makeDate(cal, 2026, 11, 26, 22, 0)),
                        ShiftFact(start: makeDate(cal, 2026, 11, 27, 8, 0), end: makeDate(cal, 2026, 11, 27, 12, 0), activity: .education)]
        facts.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 11, 24, 0, 0), endDay: makeDate(cal, 2026, 11, 24, 0, 0))]
        let week: AccueilWeek? = AccueilRules.nextWeek(facts: facts, now: nov16(20, 0), calendar: cal)
        XCTAssertEqual(week, AccueilWeek(doneMinutes: 0, plannedMinutes: 240, quotaMinutes: nil))
        XCTAssertNil(week?.gap)
    }

    // MARK: Textes

    /// Au-delà de demain, c'est le jour qui se lit en grand : « 08:00 » passerait pour l'heure d'aujourd'hui.
    func testCenterTextShowsTheDayWhenItIsNotTodayOrTomorrow() {
        let now: Date = nov16(17, 37)
        let tonight = AccueilRules.centerText(work(nov16(18, 0), nov16(21, 0)), name: "Épicerie", now: now, calendar: cal)
        XCTAssertEqual([tonight.title, tonight.figure, tonight.caption], ["Taf aujourd'hui", "18:00", "Épicerie, jusqu'à 21:00"])
        let tomorrow = AccueilRules.centerText(work(nov17(8, 0), nov17(13, 0)), name: "Épicerie", now: now, calendar: cal)
        XCTAssertEqual([tomorrow.title, tomorrow.figure], ["Taf demain", "08:00"])
        let later = AccueilRules.centerText(work(makeDate(cal, 2026, 11, 22, 8, 0), makeDate(cal, 2026, 11, 22, 13, 0)), name: "Épicerie", now: now, calendar: cal)
        XCTAssertEqual([later.title, later.figure, later.caption], ["Prochain taf", "Dim. 22", "08:00 à 13:00"])
    }

    func testStartTitleNamesThePlaceOnlyWhenThereAreSeveral() {
        XCTAssertEqual(AccueilRules.startTitle(.work, placeName: "Épicerie", isOnlyPlace: true), "Démarrer le taf")
        XCTAssertEqual(AccueilRules.startTitle(.work, placeName: "Épicerie", isOnlyPlace: false), "Démarrer, Épicerie")
        XCTAssertEqual(AccueilRules.startTitle(.education, placeName: nil, isOnlyPlace: true), "Démarrer les cours")
    }

    func testNextDayGivesTheMonthOnlyWhenItChanges() {
        let now: Date = makeDate(cal, 2026, 12, 24, 17, 37)
        XCTAssertEqual(PlanningRows.nextDay(makeDate(cal, 2026, 12, 24, 20, 0), now: now, calendar: cal), "Aujourd'hui")
        XCTAssertEqual(PlanningRows.nextDay(makeDate(cal, 2026, 12, 27, 8, 0), now: now, calendar: cal), "Dimanche 27")
        XCTAssertEqual(PlanningRows.nextDay(makeDate(cal, 2027, 1, 1, 8, 0), now: now, calendar: cal), "Vendredi 1er janvier")
    }

    func testDayNames() {
        let now: Date = nov16(12, 0)
        XCTAssertEqual(AccueilRules.dayName(nov16(23, 0), now: now, calendar: cal), "Aujourd'hui")
        XCTAssertEqual(AccueilRules.dayName(nov17(0, 0), now: now, calendar: cal), "Demain")
        XCTAssertEqual(AccueilRules.dayName(nov16(12, 0), now: nov17(1, 0), calendar: cal), "Hier")
        XCTAssertEqual(AccueilRules.title(now, calendar: cal), "Lundi 16")
        XCTAssertEqual(AccueilRules.title(makeDate(cal, 2027, 1, 1, 8, 0), calendar: cal), "Vendredi 1er")
    }

    func testNextSchoolDayIsTheWholeDayWithItsFirstSubjectAndStaysClose() {
        let classes: [ClassSlot] = [ClassSlot(subject: "Maths", start: nov16(8, 0), end: nov16(10, 0), placeUID: nil),
                                    ClassSlot(subject: "Anglais", start: nov16(15, 0), end: nov16(17, 0), placeUID: nil)]
        let evening: Date = nov16(8, 0).addingTimeInterval(-12 * 3600)
        let planned: [ShiftFact] = ClassDayRules.planned([], classes: classes, from: evening, calendar: cal)
        let slots: [AccueilSlot] = AccueilRules.slots(shifts: [], classes: classes)
        let next: AccueilSlot? = AccueilRules.nextSchoolDay(planned: planned, slots: slots, now: evening)
        XCTAssertEqual(next?.start, nov16(8, 0))
        XCTAssertEqual(next?.end, nov16(17, 0))
        XCTAssertEqual(next?.label, "Maths")
        XCTAssertNil(AccueilRules.nextSchoolDay(planned: planned, slots: slots, now: nov16(8, 5)))
        XCTAssertNil(AccueilRules.nextSchoolDay(planned: planned, slots: slots, now: nov16(8, 0).addingTimeInterval(-5 * 86_400)))
    }

    // MARK: Heures du contrat atteintes

    func testTheWeekGoalIsCelebratedOncePerWeek() {
        func reached(_ done: Int, _ quota: Int?, day: Int = 18, last: String = "") -> String? {
            return WeekGoal.reached(AccueilWeek(doneMinutes: done, plannedMinutes: 0, quotaMinutes: quota), now: makeDate(cal, 2026, 11, day, 12, 0),
                                    last: last, calendar: cal)
        }
        XCTAssertNil(reached(779, 780))
        XCTAssertNil(reached(900, nil))
        XCTAssertNil(reached(0, 0))
        guard let id = reached(780, 780) else { return XCTFail("rien à fêter") }
        XCTAssertNil(reached(900, 780, day: 19, last: id))
        XCTAssertNotNil(reached(780, 780, day: 26, last: id))
    }

    /// Ton créneau est fini : « Démarrer le taf » n'est plus le gros bouton.
    func testTheDayIsDoneOnceThePlanIs() {
        let calendar: Calendar = TestCalendar.utc
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: nov17(14, 0), end: nov17(18, 0))]
        XCTAssertFalse(AccueilRules.isDayDone(facts, now: nov17(18, 5), calendar: calendar), "Sans planning, on ne sait pas")
        facts.shifts = [ShiftFact(start: nov17(14, 0), end: nov17(18, 0), activity: .work)]
        XCTAssertTrue(AccueilRules.isDayDone(facts, now: nov17(18, 5), calendar: calendar))
        facts.shifts.append(ShiftFact(start: nov17(19, 0), end: nov17(22, 0), activity: .work))
        XCTAssertFalse(AccueilRules.isDayDone(facts, now: nov17(18, 5), calendar: calendar), "La coupure n'est pas la fin")
    }
}
