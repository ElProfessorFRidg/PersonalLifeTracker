import XCTest
@testable import PersonalLifeTracker

/// Ce que t'as reçu, mois par mois.
final class PaidMonthsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func list(_ received: [String: Int], expected: [Int: Int]) -> [PaidMonth] {
        return PaidMonths.list(received: received, employerKey: "a", last: makeDate(calendar, 2027, 2, 1, 0, 0), calendar: calendar) { expected[self.calendar.component(.month, from: $0)] ?? 0 }
    }

    func testOnlyMonthsWithSomething() {
        let months: [PaidMonth] = list(["a|2026-12": 30_000, "b|2026-11": 10_000], expected: [1: 40_000])
        XCTAssertEqual(months.map { $0.key }, ["a|2026-12", "a|2027-01", "a|2027-02"], "le dernier mois reste, même vide")
        XCTAssertEqual(months.map { $0.receivedCents }, [30_000, nil, nil])
        XCTAssertEqual(PaidMonths.share(30_000, in: months), 0.75, accuracy: 0.001)
        XCTAssertEqual(PaidMonths.share(30_000, in: []), 0)
    }

    func testVerdict() {
        func verdict(_ got: Int?, _ expected: Int) -> PaidMonths.Verdict? { return PaidMonths.verdict(PaidMonth(month: Date(), key: "k", expectedCents: expected, receivedCents: got)) }
        XCTAssertEqual(verdict(39_600, 40_000), .asExpected)
        XCTAssertEqual(verdict(9_600, 10_000), .asExpected, "moins de cinq euros")
        XCTAssertEqual(verdict(30_000, 40_000), .less(10_000))
        XCTAssertEqual(verdict(45_000, 40_000), .more(5_000))
        XCTAssertNil(verdict(nil, 40_000))
        XCTAssertNil(verdict(40_000, 0))
    }

    func testYearTotal() {
        XCTAssertEqual(PaidMonths.yearTotal(received: ["a|2027-01": 100, "a|2027-02": 50, "a|2026-12": 7, "b|2027-01": 9], employerKey: "a", year: 2027), 150)
    }
}
