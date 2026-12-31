import XCTest
@testable import PersonalLifeTracker

/// Un contrat sans heures : l'app dit ce que tu fais en vrai.
final class LivedWeekTests: XCTestCase {
    private let cal: Calendar = {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        return c
    }()

    private func at(_ month: Int, _ day: Int, _ hour: Int) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)) ?? Date()
    }

    /// Des lundis de novembre 2026 : 2, 9, 16 et 23.
    private func facts(_ days: [(Int, Int)]) -> (AppFacts, ContractFact) {
        let contract: ContractFact = ContractFact(start: at(10, 1, 0), weeklyHours: 0, hourlyGross: 12)
        var f: AppFacts = AppFacts()
        f.base = .exact
        f.contracts = [contract]
        f.sessions = days.map { SessionFact(activity: .work, start: at(11, $0.0, 8), end: at(11, $0.0, 8 + $0.1)) }
        return (f, contract)
    }

    func testTheMiddleWeekWins() {
        let (f, c) = facts([(2, 5), (9, 8), (16, 6)])
        XCTAssertEqual(LivedWeek.usual(facts: f, contract: c, now: at(11, 25, 12), calendar: cal), LivedWeek.Found(minutes: 360, weeks: 3))
    }

    func testTwoWeeksAreNotEnough() {
        let (f, c) = facts([(9, 8), (16, 6)])
        XCTAssertNil(LivedWeek.usual(facts: f, contract: c, now: at(11, 25, 12), calendar: cal))
    }

    func testTheWeekInProgressDoesNotCount() {
        let (f, c) = facts([(9, 8), (16, 6), (23, 9)])
        XCTAssertNil(LivedWeek.usual(facts: f, contract: c, now: at(11, 25, 12), calendar: cal))
    }
}
