import XCTest
@testable import PersonalLifeTracker

final class OpeningMonthTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    /// Le 1er janvier sans taf encore : décembre. Dès la première session, janvier.
    func testAnEmptyMonthGivesWayToTheFinishedOne() {
        let now: Date = makeDate(cal, 2027, 1, 2, 9, 0)
        let december: Date = makeDate(cal, 2026, 12, 28, 10, 0)
        let january: Date = makeDate(cal, 2027, 1, 1, 0, 0)
        XCTAssertEqual(OpeningMonth.start(workStarts: [december], now: now, calendar: cal), makeDate(cal, 2026, 12, 1, 0, 0))
        XCTAssertEqual(OpeningMonth.start(workStarts: [december, makeDate(cal, 2027, 1, 1, 10, 0)], now: now, calendar: cal), january)
        XCTAssertEqual(OpeningMonth.start(workStarts: [], now: now, calendar: cal), january)
        XCTAssertEqual(OpeningMonth.start(workStarts: [makeDate(cal, 2026, 11, 10, 9, 0)], now: now, calendar: cal), january)
    }

    /// Paie du 21 au 20 : le 25 décembre, sans taf depuis le 21, on ouvre sur la paie de décembre. Dès le premier taf, sur celle de janvier.
    func testAPeriodOpensOnTheMonthThatCloses() {
        let now: Date = makeDate(cal, 2026, 12, 25, 12, 0)
        let worked: Date = makeDate(cal, 2026, 12, 10, 9, 0)
        XCTAssertEqual(OpeningMonth.start(workStarts: [worked], closingDay: 20, now: now, calendar: cal), makeDate(cal, 2026, 12, 1, 0, 0))
        XCTAssertEqual(OpeningMonth.start(workStarts: [worked, makeDate(cal, 2026, 12, 22, 9, 0)], closingDay: 20, now: now, calendar: cal), makeDate(cal, 2027, 1, 1, 0, 0))
    }

    /// Les heures du 21 au 20 : celle du 21 novembre compte, celle du 21 décembre attend le mois d'après.
    func testAPeriodReplacesTheMonthInThePay() {
        let sessions: [PaySessionInput] = [(11, 20), (11, 21), (12, 20), (12, 21), (12, 22)].map { (month: Int, day: Int) -> PaySessionInput in
            PaySessionInput(id: UUID(), start: makeDate(cal, 2026, month, day, 9, 0), end: makeDate(cal, 2026, month, day, 13, 0), isConfirmed: true)
        }
        func seconds(_ period: DateInterval?) -> Int {
            return PayCalculator.month(year: 2026, month: 12, sessions: sessions, rates: [], base: .exact, netRatio: 78, period: period,
                                       now: makeDate(cal, 2027, 1, 5, 9, 0), calendar: cal).exactSeconds
        }
        let december: DateInterval = ArgentPeriod.interval(closingMonth: makeDate(cal, 2026, 12, 1, 0, 0), closingDay: 20, calendar: cal)
        XCTAssertEqual(seconds(december), 8 * 3600)
        XCTAssertEqual(seconds(nil), 12 * 3600)
        XCTAssertEqual(december.start, makeDate(cal, 2026, 11, 21, 0, 0))
    }

    /// Lundi 28 décembre 2026 : la semaine qui vient de finir, tant que la nouvelle n'a rien à vérifier.
    func testTheReviewOpensWhereSomethingWaits() {
        let now: Date = makeDate(cal, 2026, 12, 28, 14, 0)
        let last: Date = makeDate(cal, 2026, 12, 21, 0, 0)
        let current: Date = makeDate(cal, 2026, 12, 28, 0, 0)
        func session(_ day: Int, confirmed: Bool) -> SessionFact {
            return SessionFact(start: makeDate(cal, 2026, 12, day, 8, 0), end: makeDate(cal, 2026, 12, day, 12, 0), isConfirmed: confirmed)
        }
        func opening(_ sessions: [SessionFact], shifts: [ShiftFact] = []) -> Date {
            var facts: AppFacts = AppFacts()
            facts.sessions = sessions
            facts.shifts = shifts
            return OpeningWeek.start(facts: facts, now: now, calendar: cal)
        }
        XCTAssertEqual(opening([]), current)
        XCTAssertEqual(opening([session(22, confirmed: true)]), last)
        XCTAssertEqual(opening([session(22, confirmed: false), session(28, confirmed: true)]), last)
        XCTAssertEqual(opening([session(22, confirmed: true), session(28, confirmed: true)]), current)
        XCTAssertEqual(opening([session(22, confirmed: false), session(28, confirmed: false)]), current)
        let missed: ShiftFact = ShiftFact(start: makeDate(cal, 2026, 12, 28, 8, 0), end: makeDate(cal, 2026, 12, 28, 12, 0))
        XCTAssertEqual(opening([session(22, confirmed: false)], shifts: [missed]), current)
    }
}
