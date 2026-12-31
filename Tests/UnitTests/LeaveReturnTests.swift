import XCTest
@testable import PersonalLifeTracker

/// Taf du lundi au vendredi en janvier 2027, arrêt ou congés du 12 au 20 : la reprise est le jeudi 21.
final class LeaveReturnTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private func at(_ day: Int, _ hour: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, 0) }

    private func back(_ now: Date, _ kind: String = "sick", from: Int = 12, to: Int = 20, worked: [Int] = [4, 5, 6, 7, 8, 11]) -> LeaveReturn? {
        let days: [Int] = [4, 5, 6, 7, 8, 11, 12, 13, 14, 15, 18, 19, 20, 21, 22, 25]
        let facts: AppFacts = AppFacts(sessions: worked.map { SessionFact(start: at($0, 9), end: at($0, 16)) }, shifts: days.map { ShiftFact(start: at($0, 9), end: at($0, 16)) },
                                       leaves: [LeaveFact(startDay: at(from), endDay: at(to), kind: kind)])
        return LeaveReturn.of(facts, now: now, calendar: cal)
    }

    func testTheDayYouGoBack() {
        XCTAssertNil(back(at(20, 18)), "Encore en arrêt : l'Accueil parle de l'arrêt")
        XCTAssertEqual(back(at(21, 8)), .today(at: "09:00", minutes: 60, wasIll: true))
        XCTAssertEqual(back(at(21, 18), worked: [11, 21]), .done(wasIll: true))
        XCTAssertNil(back(at(22, 8), worked: [11, 21]), "Le lendemain est un jour comme un autre")
    }

    func testAWeekendBeforeGoingBack() {
        XCTAssertEqual(back(at(24, 11), "paid", from: 18, to: 22), .eve(at: "09:00", wasIll: false))
        XCTAssertNil(back(at(23, 11), "paid", from: 18, to: 22))
    }

    func testShortOrDelicateAbsencesSayNothing() {
        XCTAssertNil(back(at(21, 8), "paid", from: 19, to: 20))
        XCTAssertNil(back(at(21, 8), "family"))
    }
}
