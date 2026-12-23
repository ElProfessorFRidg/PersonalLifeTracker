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

    // MARK: Textes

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
}
