import XCTest
@testable import PersonalLifeTracker

/// Scénario BN : arrivée vue à 17:38, 18:00 choisi trois fois de suite, 18:00 est proposé.
final class UsualHoursTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func past(_ daysAgo: Int, _ minute: Int, chosen hour: Int) -> PastHours {
        let shift: TimeInterval = TimeInterval(-daysAgo * 86_400)
        return PastHours(start: nov16(17, minute).addingTimeInterval(shift), end: nov16(22, 2).addingTimeInterval(shift),
                         chosenStart: nov16(hour, 0).addingTimeInterval(shift), chosenEnd: nil)
    }

    private func slot(_ history: [PastHours]) -> ShiftFact? {
        return UsualHours.slot(start: nov16(17, 38), end: nov16(22, 3), history: history, calendar: calendar)
    }

    func testThreeIdenticalAnswersAreProposedAgain() {
        let found: ShiftFact? = slot([past(1, 36, chosen: 18), past(3, 40, chosen: 18), past(7, 33, chosen: 18), past(20, 35, chosen: 17)])
        XCTAssertEqual(found?.start, nov16(18, 0))
        XCTAssertEqual(found?.end, nov16(22, 0))
    }

    func testTwoAnswersOrMixedAnswersProposeNothing() {
        XCTAssertNil(slot([past(1, 36, chosen: 18), past(3, 40, chosen: 18)]))
        XCTAssertNil(slot([past(1, 36, chosen: 18), past(3, 40, chosen: 17), past(7, 33, chosen: 18)]))
        XCTAssertNil(slot([]))
    }

    func testAClearHourNeedsNoHabit() {
        let clear: ShiftFact? = UsualHours.slot(start: nov16(17, 57), end: nov16(22, 3),
                                                history: [past(1, 36, chosen: 18), past(3, 40, chosen: 18), past(7, 33, chosen: 18)], calendar: calendar)
        XCTAssertNil(clear)
    }

    func testTheUsualHoursComeFirstAndCountFourHours() {
        let usual: ShiftFact = ShiftFact(start: nov16(17, 0), end: nov16(22, 0))
        let choices: [SessionChoice] = SessionChoiceRules.choices(start: nov16(17, 38), end: nov16(22, 3), base: .fullHours, unpaid: [],
                                                                  usual: usual, calendar: calendar)
        XCTAssertEqual(choices.first?.answer.kind, .usual)
        XCTAssertEqual(choices.first?.countedSeconds, 5 * 3600)
    }
}
