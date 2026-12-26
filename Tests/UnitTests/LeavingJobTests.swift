import XCTest
@testable import PersonalLifeTracker

/// Quitter un job : ce qu'on te doit.
final class LeavingJobTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private func at(_ m: Int, _ d: Int) -> Date { return makeDate(cal, 2026, m, d, 0, 0) }

    /// L'exemple officiel : 10 mois, 18 300 € brut, 1 830 € de prime, 2 013 € de congés.
    func testTheOfficialExample() {
        let pay: LeavingPay = LeavingJob.pay(wageCents: 183_000, grossCents: 1_830_000, bonusPercent: 10, acquired: 25, left: 25)
        XCTAssertEqual(pay.bonusCents, 183_000)
        XCTAssertEqual(pay.leaveCents, 201_300)
        XCTAssertEqual(pay.totalCents, 567_300)
        XCTAssertEqual(LeavingJob.pay(wageCents: 0, grossCents: 1_830_000, bonusPercent: 10, acquired: 25, left: 5).leaveCents, 40_260)
        XCTAssertEqual(LeavingJob.pay(wageCents: 0, grossCents: 1_000, bonusPercent: 0, acquired: 0, left: 3).leaveCents, 0)
    }

    func testTheBonusIsNotAlwaysDue() {
        XCTAssertEqual(LeavingJob.bonusPercent(kind: .cdd, choice: LeavingChoice(), isHolidayJob: false), 10)
        XCTAssertEqual(LeavingJob.bonusPercent(kind: .interim, choice: LeavingChoice(), isHolidayJob: true), 10)
        XCTAssertEqual(LeavingJob.bonusPercent(kind: .cdd, choice: LeavingChoice(), isHolidayJob: true), 0)
        XCTAssertEqual(LeavingJob.bonusPercent(kind: .cdd, choice: LeavingChoice(leavesEarly: true), isHolidayJob: false), 0)
        for kind in [ContractKind.cdi, .saisonnier, .stage, .apprentissage] {
            XCTAssertEqual(LeavingJob.bonusPercent(kind: kind, choice: LeavingChoice(), isHolidayJob: false), 0)
        }
        XCTAssertTrue(LeavingJob.looksLikeHolidayJob(start: at(7, 1), end: at(8, 31), calendar: cal))
        XCTAssertFalse(LeavingJob.looksLikeHolidayJob(start: at(3, 1), end: at(8, 31), calendar: cal))
        XCTAssertFalse(LeavingJob.looksLikeHolidayJob(start: at(10, 1), end: at(11, 30), calendar: cal))
    }

    func testLeaveDaysOverTwoReferencePeriods() {
        let contract: ContractFact = ContractFact(kind: .cdd, start: at(1, 1), end: at(10, 31))
        let params: LeaveParameters = LeaveParameters.defaults(unit: .ouvrable)
        let none = LeavingJob.leaveDays(contract: contract, lastDay: at(10, 31), leaves: [], params: params, calendar: cal)
        // Janvier à mai : 12,5 donc 13. Juin à octobre : 13 aussi.
        XCTAssertEqual(none.acquired, 26)
        XCTAssertEqual(none.left, 26)
        let week: LeaveFact = LeaveFact(startDay: at(8, 3), endDay: at(8, 8))
        let sick: LeaveFact = LeaveFact(startDay: at(9, 1), endDay: at(9, 4), kind: "sick")
        XCTAssertEqual(LeavingJob.leaveDays(contract: contract, lastDay: at(10, 31), leaves: [week, sick], params: params, calendar: cal).left, 20)
    }

    func testHoursTheAppNeverSaw() {
        // Contrat du 1er janvier, première session le 1er mars, on est le 1er juin, fin le 30 juin.
        XCTAssertEqual(LeavingJob.unknownDays(from: at(1, 1), to: at(7, 1), firstKnown: at(3, 1), now: at(6, 1), calendar: cal), 59 + 30)
        XCTAssertEqual(LeavingJob.unknownDays(from: at(1, 1), to: at(7, 1), firstKnown: at(1, 4), now: at(6, 1), calendar: cal), 30)
        XCTAssertEqual(LeavingJob.unknownDays(from: at(1, 1), to: at(2, 1), firstKnown: nil, now: at(6, 1), calendar: cal), 31)
        XCTAssertEqual(LeavingJob.unknownDays(from: at(1, 1), to: at(5, 1), firstKnown: at(1, 4), now: at(6, 1), calendar: cal), 0)
        XCTAssertEqual(LeavingJob.grossCents(known: 10_000, unknownDays: 14, weeklyHours: 10, hourlyGross: 12.5), 35_000)
    }

    func testNoticeAndLetter() {
        XCTAssertEqual(LeavingJob.noticeDays(start: at(1, 1), end: at(2, 25), calendar: cal), 8)
        XCTAssertEqual(LeavingJob.noticeDays(start: at(1, 1), end: at(12, 31), calendar: cal), 10)
        XCTAssertNil(LeavingJob.letter(kind: .cdd, choice: LeavingChoice(), lastDay: at(6, 30), name: "Léa", calendar: cal))
        XCTAssertTrue(LeavingJob.letter(kind: .cdd, choice: LeavingChoice(leavesEarly: true), lastDay: at(6, 30), name: "", calendar: cal)?.contains("CDI") ?? false)
        let resign: String = LeavingJob.letter(kind: .cdi, choice: LeavingChoice(), lastDay: at(6, 30), name: "Léa", calendar: cal) ?? ""
        XCTAssertTrue(resign.contains("mardi 30 juin"))
        XCTAssertTrue(resign.hasSuffix("Léa"))
    }
}
