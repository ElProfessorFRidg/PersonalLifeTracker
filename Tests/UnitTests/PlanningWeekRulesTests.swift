import XCTest
@testable import PersonalLifeTracker

/// Semaine du lundi 16 novembre 2026 (UTC). Tous les attendus sont calculés à la main.
final class PlanningWeekRulesTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private let school: UUID = UUID()

    private var monday: Date { return nov16(0, 0) }
    private var week: DateInterval { return DateInterval(start: monday, end: makeDate(utc, 2026, 11, 23, 0, 0)) }

    private func work(_ start: Date, _ end: Date, place: UUID? = nil) -> ShiftFact {
        return ShiftFact(start: start, end: end, activity: .work, placeID: place)
    }

    private func lesson(_ start: Date, _ end: Date, place: UUID? = nil) -> ClassSlot {
        return ClassSlot(subject: "Maths", start: start, end: end, placeUID: place)
    }

    private func noTravel(_ from: UUID?, _ to: UUID?) -> Int? { return nil }

    // MARK: Titre

    func testShortTitle() {
        XCTAssertEqual(PlanningWeekRules.shortTitle(weekStart: makeDate(utc, 2027, 1, 4, 0, 0), calendar: utc), "4 au 10 janvier")
        XCTAssertEqual(PlanningWeekRules.shortTitle(weekStart: makeDate(utc, 2026, 12, 28, 0, 0), calendar: utc), "28 déc. au 3 janvier")
        XCTAssertEqual(PlanningWeekRules.shortTitle(weekStart: makeDate(utc, 2027, 3, 1, 0, 0), calendar: utc), "1er au 7 mars")
    }

    // MARK: Occupations

    func testBusySkipsWorkOnLeaveAndDoesNotRepeatClasses() {
        let onLeave: ShiftFact = work(nov16(9, 0), nov16(12, 0))
        let kept: ShiftFact = work(nov17(9, 0), nov17(12, 0))
        let own: ShiftFact = ShiftFact(start: nov17(14, 0), end: nov17(16, 0), activity: .education)
        let leave: LeaveFact = LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0))
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [onLeave, kept, own], classes: [lesson(nov17(14, 0), nov17(16, 0))],
                                                          leaves: [leave], calendar: utc)
        XCTAssertEqual(busy.count, 2)
        XCTAssertEqual(busy[0].shiftID, kept.id)
        XCTAssertEqual(busy[1].shiftID, own.id)
        XCTAssertEqual(busy[1].title, "Maths")
    }

    // MARK: Grille

    func testNightShiftGivesOnePiecePerDay() {
        let night: ShiftFact = work(nov16(22, 0), nov17(2, 0))
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [night], classes: [], leaves: [], calendar: utc)
        let pieces: [PlanningWeekPiece] = PlanningWeekRules.pieces(weekStart: monday, busy: busy, sessions: [], conflictIDs: [night.id],
                                                                   now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(pieces.count, 2)
        XCTAssertEqual(pieces[0].day, 0)
        XCTAssertEqual(pieces[0].startHour, 22)
        XCTAssertEqual(pieces[0].endHour, 24)
        XCTAssertEqual(pieces[1].day, 1)
        XCTAssertEqual(pieces[1].startHour, 0)
        XCTAssertEqual(pieces[1].endHour, 2)
        XCTAssertTrue(pieces[0].isConflict)
        XCTAssertTrue(pieces[1].isPlanned)
    }

    func testDoneSessionReplacesItsPlannedShift() {
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [work(nov16(14, 0), nov16(17, 0))], classes: [], leaves: [], calendar: utc)
        let done: SessionFact = SessionFact(start: nov16(14, 30), end: nov16(17, 30))
        let pieces: [PlanningWeekPiece] = PlanningWeekRules.pieces(weekStart: monday, busy: busy, sessions: [done], conflictIDs: [],
                                                                   now: nov16(20, 0), calendar: utc)
        XCTAssertEqual(pieces.count, 1)
        XCTAssertFalse(pieces[0].isPlanned)
        XCTAssertEqual(pieces[0].startHour, 14.5)
        XCTAssertEqual(pieces[0].endHour, 17.5)
    }

    func testRunningSessionKeepsTheRestPlanned() {
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [work(nov16(14, 0), nov16(18, 0))], classes: [], leaves: [], calendar: utc)
        let running: SessionFact = SessionFact(start: nov16(14, 0), end: nil)
        let pieces: [PlanningWeekPiece] = PlanningWeekRules.pieces(weekStart: monday, busy: busy, sessions: [running], conflictIDs: [],
                                                                   now: nov16(16, 0), calendar: utc)
        XCTAssertEqual(pieces.map { $0.startHour }, [14, 16])
        XCTAssertEqual(pieces.map { $0.endHour }, [16, 18])
        XCTAssertEqual(pieces.map { $0.isPlanned }, [false, true])
    }

    func testUnconfirmedSessionStaysLight() {
        let waiting: SessionFact = SessionFact(start: nov16(9, 0), end: nov16(10, 0), isConfirmed: false)
        let pieces: [PlanningWeekPiece] = PlanningWeekRules.pieces(weekStart: monday, busy: [], sessions: [waiting], conflictIDs: [],
                                                                   now: nov16(20, 0), calendar: utc)
        XCTAssertEqual(pieces.map { $0.isPlanned }, [true])
    }

    // MARK: Conflits

    func testClassAndWorkClash() {
        let shift: ShiftFact = work(nov17(14, 0), nov17(17, 0))
        let clashes: [PlanningClash] = PlanningWeekRules.clashes(shifts: [shift], classes: [lesson(nov17(13, 0), nov17(16, 0))], leaves: [],
                                                                 now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(clashes.count, 1)
        XCTAssertEqual(clashes[0].shift.id, shift.id)
        XCTAssertEqual(clashes[0].minutes, 120)
        XCTAssertTrue(clashes[0].withClass)
    }

    func testTwoWorkShiftsClashOnTheSecond() {
        let first: ShiftFact = work(nov17(8, 0), nov17(12, 0))
        let second: ShiftFact = work(nov17(11, 0), nov17(15, 0))
        let clashes: [PlanningClash] = PlanningWeekRules.clashes(shifts: [second, first], classes: [], leaves: [],
                                                                 now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(clashes.map { $0.shift.id }, [second.id])
        XCTAssertEqual(clashes[0].minutes, 60)
        XCTAssertFalse(clashes[0].withClass)
    }

    func testClassAndWorkOverTheSameTimeCountOnce() {
        // Taf 11 à 15. Autre taf 8 à 12, cours 11 à 13 : de 11 à 13, 2 h en double.
        let first: ShiftFact = work(nov17(8, 0), nov17(12, 0))
        let second: ShiftFact = work(nov17(11, 0), nov17(15, 0))
        let clashes: [PlanningClash] = PlanningWeekRules.clashes(shifts: [first, second], classes: [lesson(nov17(11, 0), nov17(13, 0))],
                                                                 leaves: [], now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(clashes.first(where: { $0.shift.id == second.id })?.minutes, 120)
        XCTAssertEqual(clashes.first(where: { $0.shift.id == first.id })?.minutes, 60)
    }

    func testNoClashWhenTouchingPastOnLeaveOrSettled() {
        let shift: ShiftFact = work(nov17(16, 0), nov17(19, 0))
        XCTAssertTrue(PlanningWeekRules.clashes(shifts: [shift], classes: [lesson(nov17(13, 0), nov17(16, 0))], leaves: [],
                                                now: nov16(8, 0), calendar: utc).isEmpty)

        let hit: ShiftFact = work(nov17(14, 0), nov17(17, 0))
        let classes: [ClassSlot] = [lesson(nov17(13, 0), nov17(16, 0))]
        XCTAssertTrue(PlanningWeekRules.clashes(shifts: [hit], classes: classes, leaves: [], now: nov17(20, 0), calendar: utc).isEmpty)
        let leave: LeaveFact = LeaveFact(startDay: nov17(0, 0), endDay: nov17(0, 0))
        XCTAssertTrue(PlanningWeekRules.clashes(shifts: [hit], classes: classes, leaves: [leave], now: nov16(8, 0), calendar: utc).isEmpty)
        let settled: String = "\(hit.id.uuidString)-\(Int(hit.start.timeIntervalSince1970))"
        XCTAssertTrue(PlanningWeekRules.clashes(shifts: [hit], classes: classes, leaves: [], ignored: [settled],
                                                now: nov16(8, 0), calendar: utc).isEmpty)
    }

    // MARK: Horaires proposés

    func testMovesWithUnknownTravel() {
        // Cours 13 à 16, taf 14 à 17 : décaler 16 à 19, avancer 10 à 13.
        let shift: ShiftFact = work(nov17(14, 0), nov17(17, 0), place: shop)
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [shift], classes: [lesson(nov17(13, 0), nov17(16, 0), place: school)],
                                                          leaves: [], calendar: utc)
        let moves: [PlanningMove] = PlanningWeekRules.moves(for: shift, busy: busy, travel: noTravel, now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(moves.map { $0.direction }, [.later, .earlier])
        XCTAssertEqual(moves[0].start, nov17(16, 0))
        XCTAssertEqual(moves[0].end, nov17(19, 0))
        XCTAssertEqual(moves[1].start, nov17(10, 0))
        XCTAssertEqual(moves[1].end, nov17(13, 0))
        XCTAssertEqual(moves[0].travelMinutes, 0)
        XCTAssertFalse(moves[0].isTravelKnown)
    }

    func testMovesLeaveTheKnownTravel() {
        // École vers magasin 28 min, magasin vers école 30 min : 16:28 arrondi à 16:30, et fin à 12:30 au plus tard.
        let shift: ShiftFact = work(nov17(14, 0), nov17(17, 0), place: shop)
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [shift], classes: [lesson(nov17(13, 0), nov17(16, 0), place: school)],
                                                          leaves: [], calendar: utc)
        let routes: [QuoRoute] = [QuoRoute(fromID: school, toID: shop, minutes: [26, 28, 40]),
                                  QuoRoute(fromID: shop, toID: school, minutes: [30])]
        let moves: [PlanningMove] = PlanningWeekRules.moves(for: shift, busy: busy, travel: { (from: UUID?, to: UUID?) -> Int? in
            PlanningWeekRules.knownTravel(from: from, to: to, routes: routes)
        }, now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(moves.count, 2)
        XCTAssertEqual(moves[0].start, nov17(16, 30))
        XCTAssertEqual(moves[0].end, nov17(19, 30))
        XCTAssertEqual(moves[0].travelMinutes, 28)
        XCTAssertTrue(moves[0].isTravelKnown)
        XCTAssertEqual(moves[1].start, nov17(9, 30))
        XCTAssertEqual(moves[1].end, nov17(12, 30))
    }

    func testMovesJumpOverTheNextShift() {
        // Cours 13 à 16, autre taf 17 à 19 : le créneau de 3 h ne tient qu'après 19 h. Matin pris de 8 à 12 : rien avant.
        let shift: ShiftFact = work(nov17(14, 0), nov17(17, 0))
        let busy: [PlanningBusy] = PlanningWeekRules.busy(
            shifts: [shift, work(nov17(17, 0), nov17(19, 0)), work(nov17(8, 0), nov17(12, 0))],
            classes: [lesson(nov17(13, 0), nov17(16, 0))], leaves: [], calendar: utc)
        let moves: [PlanningMove] = PlanningWeekRules.moves(for: shift, busy: busy, travel: noTravel, now: nov16(8, 0), calendar: utc)
        XCTAssertEqual(moves.map { $0.direction }, [.later])
        XCTAssertEqual(moves[0].start, nov17(19, 0))
        XCTAssertEqual(moves[0].end, nov17(22, 0))
    }

    func testNoMovePastMidnightNorInThePast() {
        // Cours 14 à 22, taf de 3 h : après, il finirait à 1 h. Avant, 11 à 14, mais il est déjà 12 h.
        let shift: ShiftFact = work(nov17(18, 0), nov17(21, 0))
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [shift], classes: [lesson(nov17(14, 0), nov17(22, 0))], leaves: [], calendar: utc)
        XCTAssertTrue(PlanningWeekRules.moves(for: shift, busy: busy, travel: noTravel, now: nov17(12, 0), calendar: utc).isEmpty)
        XCTAssertEqual(PlanningWeekRules.moves(for: shift, busy: busy, travel: noTravel, now: nov17(8, 0), calendar: utc).map { $0.start },
                       [nov17(11, 0)])
    }

    func testKnownTravel() {
        let routes: [QuoRoute] = [QuoRoute(fromID: school, toID: shop, minutes: [20])]
        XCTAssertEqual(PlanningWeekRules.knownTravel(from: school, to: shop, routes: routes), 20)
        XCTAssertNil(PlanningWeekRules.knownTravel(from: shop, to: school, routes: routes))
        XCTAssertEqual(PlanningWeekRules.knownTravel(from: shop, to: shop, routes: []), 0)
        XCTAssertNil(PlanningWeekRules.knownTravel(from: nil, to: shop, routes: routes))
    }

    // MARK: Totaux

    func testContractGapIsEitherRemainingOrOver() {
        // 13 h au contrat, 8 h faites.
        XCTAssertEqual(PlanningContractBalance(doneMinutes: 480, plannedMinutes: 180, contractMinutes: 780).gap, .remaining(300))
        XCTAssertEqual(PlanningContractBalance(doneMinutes: 480, plannedMinutes: 300, contractMinutes: 780).gap, .remaining(300))
        XCTAssertEqual(PlanningContractBalance(doneMinutes: 480, plannedMinutes: 457, contractMinutes: 780).gap, .over(157))
        XCTAssertNil(PlanningContractBalance(doneMinutes: 240, plannedMinutes: 0, contractMinutes: 780, isLackExcused: true).gap)
    }

    /// La semaine prochaine attend déjà ses 13 h, moins le créneau posé en congé. Une semaine finie sans rien de noté n'attend rien.
    func testExpectedHoursOfAnotherWeek() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(utc, 2026, 9, 1, 0, 0), weeklyHours: 13)]
        func target(_ offset: Int) -> HoursWeekTarget? {
            return ContractHoursInputs.target(facts: facts, week: FactPeriods.week(nov17(12, 0), calendar: utc, offset: offset), now: nov17(12, 0), calendar: utc)
        }
        XCTAssertEqual(target(1)?.minutes, 780)
        XCTAssertEqual(target(0)?.minutes, 780)
        XCTAssertNil(target(-1))
        facts.shifts = [ShiftFact(start: makeDate(utc, 2026, 11, 28, 9, 0), end: makeDate(utc, 2026, 11, 28, 14, 0))]
        facts.leaves = [LeaveFact(startDay: makeDate(utc, 2026, 11, 28, 0, 0), endDay: makeDate(utc, 2026, 11, 28, 0, 0))]
        XCTAssertEqual(target(1)?.minutes, 480)
    }

    func testUpcomingAndPlannedMinutes() {
        let busy: [PlanningBusy] = PlanningWeekRules.busy(
            shifts: [work(nov16(9, 0), nov16(12, 0)), work(nov17(9, 0), nov17(13, 0)),
                     work(makeDate(utc, 2026, 11, 23, 9, 0), makeDate(utc, 2026, 11, 23, 12, 0))],
            classes: [lesson(nov17(14, 0), nov17(16, 0))], leaves: [], calendar: utc)
        // 10:00, créneau de 9:00 à 12:00 commencé : il en reste 2 h, plus les 4 h du lendemain.
        XCTAssertEqual(PlanningWeekRules.upcomingMinutes(.work, busy: busy, week: week, now: nov16(10, 0)), 360)
        XCTAssertEqual(PlanningWeekRules.upcomingMinutes(.work, busy: busy, week: week, now: nov16(12, 0)), 240)
        XCTAssertEqual(PlanningWeekRules.plannedMinutes(.work, busy: busy, week: week), 420)
        XCTAssertEqual(PlanningWeekRules.plannedMinutes(.education, busy: busy, week: week), 120)
    }

    /// Dimanche 22 h à lundi 2 h : deux heures chaque semaine, comme dans Mon contrat.
    func testASundayNightIsSharedBetweenTwoWeeks() {
        let paris: Calendar = TestCalendar.paris
        let monday: Date = makeDate(paris, 2026, 12, 14, 0, 0)
        let week: DateInterval = FactPeriods.week(monday, calendar: paris)
        let next: DateInterval = FactPeriods.week(monday, calendar: paris, offset: 1)
        let night: ShiftFact = ShiftFact(start: makeDate(paris, 2026, 12, 20, 22, 0), end: makeDate(paris, 2026, 12, 21, 2, 0), activity: .work)
        let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: [night], classes: [], leaves: [], calendar: paris)
        XCTAssertEqual(PlanningWeekRules.upcomingMinutes(.work, busy: busy, week: week, now: monday), 120)
        XCTAssertEqual(PlanningWeekRules.upcomingMinutes(.work, busy: busy, week: next, now: monday), 120)
    }
}
