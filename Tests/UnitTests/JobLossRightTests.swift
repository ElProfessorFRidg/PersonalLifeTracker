import XCTest
@testable import PersonalLifeTracker

final class JobLossRightTests: XCTestCase {

    private let cal: Calendar = TestCalendar.paris

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { return makeDate(cal, y, m, d, 0, 0) }

    private func right(_ list: [ContractFact], last: Date, early: Bool = false) throws -> JobLossRight {
        return try XCTUnwrap(JobLossRight.of(contracts: list, leaving: try XCTUnwrap(list.last), lastDay: last, leavesEarly: early, calendar: cal))
    }

    /// Les exemples du règlement : deux semaines font dix jours, du mercredi au samedi quatre, du lundi au samedi cinq.
    func testDaysAreCountedByCivilWeek() throws {
        func count(_ from: Date, _ to: Date) throws -> Int {
            return try right([ContractFact(kind: .cdd, start: from, end: to, weeklyHours: 10)], last: to).days
        }
        XCTAssertEqual(try count(day(2026, 11, 2), day(2026, 11, 15)), 10)
        XCTAssertEqual(try count(day(2026, 11, 4), day(2026, 11, 7)), 4)
        XCTAssertEqual(try count(day(2026, 11, 2), day(2026, 11, 7)), 5)
        XCTAssertEqual(try count(day(2026, 11, 2), day(2026, 11, 4)), 3)
    }

    /// 13 h par semaine : cinq mois de contrat suffisent, et le jour où le compte y est se connaît.
    func testFiveMonthsAreEnoughEvenPartTime() throws {
        let start: Date = day(2026, 9, 7)
        let job: ContractFact = ContractFact(kind: .cdd, start: start, end: day(2027, 2, 28), weeklyHours: 13)
        let full: JobLossRight = try right([job], last: day(2027, 2, 28))
        XCTAssertTrue(full.isEnough)
        XCTAssertFalse(full.isResignation)
        // 21 semaines entières puis trois jours.
        XCTAssertEqual(full.reached, cal.date(byAdding: .day, value: 21 * 7 + 2, to: start))
        let short: JobLossRight = try right([job], last: day(2026, 12, 31))
        XCTAssertFalse(short.isEnough)
        XCTAssertNil(short.reached)
        XCTAssertEqual(short.days + short.missingDays, 108)
    }

    /// Deux jobs en même temps ne comptent qu'une fois, un ancien s'ajoute, un stage jamais, et rien au-delà de deux ans.
    func testContractsAddUpWithoutCountingADayTwice() throws {
        let main: ContractFact = ContractFact(kind: .cdd, start: day(2026, 11, 2), end: day(2026, 11, 29), weeklyHours: 13)
        let twin: ContractFact = ContractFact(kind: .cdi, start: day(2026, 11, 2), weeklyHours: 5)
        XCTAssertEqual(try right([twin, main], last: day(2026, 11, 29)).days, 20)
        let summer: ContractFact = ContractFact(kind: .saisonnier, start: day(2026, 7, 6), end: day(2026, 8, 2), weeklyHours: 35)
        XCTAssertEqual(try right([summer, main], last: day(2026, 11, 29)).days, 40)
        let stage: ContractFact = ContractFact(kind: .stage, start: day(2026, 1, 5), end: day(2026, 6, 28), weeklyHours: 35)
        XCTAssertEqual(try right([stage, main], last: day(2026, 11, 29)).days, 20)
        let old: ContractFact = ContractFact(kind: .cdd, start: day(2023, 1, 2), end: day(2024, 6, 30), weeklyHours: 35)
        XCTAssertEqual(try right([old, main], last: day(2026, 11, 29)).days, 20)
        XCTAssertNil(JobLossRight.of(contracts: [stage], leaving: stage, lastDay: day(2026, 6, 28), leavesEarly: false, calendar: cal))
    }

    func testLeavingByYourselfIsAResignation() throws {
        let cdi: ContractFact = ContractFact(kind: .cdi, start: day(2025, 9, 1), weeklyHours: 13)
        XCTAssertTrue(try right([cdi], last: day(2026, 12, 31)).isResignation)
        let cdd: ContractFact = ContractFact(kind: .cdd, start: day(2026, 1, 5), end: day(2027, 1, 31), weeklyHours: 13)
        XCTAssertTrue(try right([cdd], last: day(2026, 12, 31), early: true).isResignation)
    }
}
