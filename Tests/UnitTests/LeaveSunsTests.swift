import XCTest
@testable import PersonalLifeTracker

final class LeaveSunsTests: XCTestCase {
    private func states(_ acquired: Double, _ taken: Double, _ planned: Double) -> [LeaveSun.State] {
        return LeaveSuns.all(acquired: acquired, taken: taken, planned: planned).map { $0.state }
    }

    func testOneSunPerDay() {
        XCTAssertEqual(states(5, 1, 2), [.taken, .planned, .planned, .left, .left])
        XCTAssertEqual(states(3, 0, 0), [.left, .left, .left])
        XCTAssertEqual(states(0, 0, 2), [])
        // Plus de jours posés que d'acquis : aucun soleil en trop.
        XCTAssertEqual(states(2, 1, 5), [.taken, .planned])
    }

    func testTheLastDayCanBePartial() {
        let suns: [LeaveSun] = LeaveSuns.all(acquired: 2.5, taken: 1, planned: 0)
        XCTAssertEqual(suns.map { $0.size }, [1, 1, 0.5])
        XCTAssertEqual(suns.map { $0.state }, [.taken, .left, .left])
        XCTAssertEqual(LeaveSuns.all(acquired: 10, taken: 0, planned: 2).count, 10)
        XCTAssertEqual(LeaveSuns.all(acquired: 60, taken: 0, planned: 0), [])
    }

    func testTenPerRow() {
        XCTAssertEqual([0, 1, 10, 11, 30].map { LeaveSuns.rows($0) }, [0, 1, 1, 2, 3])
    }

    func testAPeriodAlreadyOffAsksNothing() {
        let cal: Calendar = TestCalendar.paris
        let leaves: [LeaveFact] = [LeaveFact(startDay: makeDate(cal, 2027, 1, 6, 0, 0), endDay: makeDate(cal, 2027, 1, 7, 0, 0)),
                                   LeaveFact(startDay: makeDate(cal, 2027, 1, 8, 0, 0), endDay: makeDate(cal, 2027, 1, 8, 0, 0))]
        func covered(_ first: Int, _ last: Int) -> Bool {
            return QuoVacationRules.isCovered(first: makeDate(cal, 2027, 1, first, 10, 0), last: makeDate(cal, 2027, 1, last, 10, 0), leaves: leaves, calendar: cal)
        }
        XCTAssertTrue(covered(6, 7))
        XCTAssertTrue(covered(6, 8))
        XCTAssertFalse(covered(5, 7))
        XCTAssertFalse(covered(6, 9))
    }
}
