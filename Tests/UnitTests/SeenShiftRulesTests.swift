import XCTest
@testable import PersonalLifeTracker

/// Mardi 17 novembre 2026, 12:00 (UTC). Taf le lundi 16 de 14 à 18 h.
final class SeenShiftRulesTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private let now: Date = nov17(12, 0)

    private var shift: ShiftFact { return ShiftFact(id: shiftID, start: nov16(14, 0), end: nov16(18, 0), activity: .work, placeID: shop) }
    private let shiftID: UUID = UUID()

    private func facts(sessions: [SessionFact] = [], leaves: [LeaveFact] = []) -> AppFacts {
        var f: AppFacts = AppFacts()
        f.shifts = [shift]
        f.sessions = sessions
        f.leaves = leaves
        return f
    }

    private func found(_ facts: AppFacts, from: Date, to: Date, handled: Set<UUID> = [], refused: Set<String> = [], now: Date? = nil) -> [DateInterval] {
        let visit: PlaceVisitObservation = PlaceVisitObservation(arrival: from, departure: to, accuracy: 30)
        return SeenShiftRules.found(facts: facts, visits: { [shop] in $0 == shop ? [visit] : [] }, handled: handled, refused: refused,
                                    now: now ?? self.now, calendar: utc).map { $0.hours }
    }

    func testSeenAtWorkIsDoneWithTheRealHours() {
        XCTAssertEqual(found(facts(), from: nov16(13, 40), to: nov16(18, 50)), [DateInterval(start: nov16(13, 40), end: nov16(18, 50))])
    }

    /// Parti deux heures plus tôt, ou venu seulement le soir : la question reste posée.
    func testPartialPresenceIsAsked() {
        XCTAssertEqual(found(facts(), from: nov16(14, 0), to: nov16(16, 30)), [])
        XCTAssertEqual(found(facts(), from: nov16(17, 0), to: nov16(19, 0)), [])
    }

    func testAnswersLeavesAndSessionsWin() {
        let session: SessionFact = SessionFact(start: nov16(14, 5), end: nov16(17, 0))
        XCTAssertEqual(found(facts(sessions: [session]), from: nov16(13, 40), to: nov16(18, 50)), [])
        let sick: LeaveFact = LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0), kind: "sick")
        XCTAssertEqual(found(facts(leaves: [sick]), from: nov16(13, 40), to: nov16(18, 50)), [])
        let key: String = PlannedWorkDismissals.id(shift: shiftID, start: shift.start, end: shift.end)
        XCTAssertEqual(found(facts(), from: nov16(13, 40), to: nov16(18, 50), refused: [key]), [])
    }

    /// Une session supprimée à la main ne revient pas.
    func testHandledShiftNeverComesBack() {
        let session: SessionFact = SessionFact(start: nov16(14, 5), end: nov16(17, 0))
        XCTAssertEqual(SeenShiftRules.covered(facts: facts(sessions: [session]), now: now), [shiftID])
        XCTAssertEqual(found(facts(), from: nov16(13, 40), to: nov16(18, 50), handled: [shiftID]), [])
    }

    /// Vu partir il y a cinq minutes : on attend un peu.
    func testWaitsForTheDepartureToSettle() {
        XCTAssertEqual(found(facts(), from: nov16(13, 40), to: nov16(18, 5), now: nov16(18, 10)), [])
        XCTAssertEqual(found(facts(), from: nov16(13, 40), to: nov16(18, 5), now: nov16(18, 20)).count, 1)
    }

    func testDoneHoursPreferWhatWasSeen() {
        var line: PlanningWeekLine = PlanningWeekLine(id: "p", activity: .work, start: nov16(14, 0), end: nov16(18, 0), state: .missed, minutes: 240)
        XCTAssertEqual(line.doneHours, DateInterval(start: nov16(14, 0), end: nov16(18, 0)))
        line.seen = DateInterval(start: nov16(13, 55), end: nov16(18, 6))
        XCTAssertEqual(line.doneHours, line.seen)
        line.seen = DateInterval(start: nov16(15, 30), end: nov16(18, 6))
        XCTAssertEqual(line.doneHours, DateInterval(start: nov16(14, 0), end: nov16(18, 0)))
    }
}
