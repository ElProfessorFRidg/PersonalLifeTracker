import XCTest
@testable import PersonalLifeTracker

final class PriceInHoursTests: XCTestCase {
    private let now: Date = Date(timeIntervalSince1970: 1_800_000_000)

    private func shift(_ hoursFromNow: Double, _ hours: Double, _ activity: ActivityType = .work) -> ShiftFact {
        let start: Date = now.addingTimeInterval(hoursFromNow * 3600)
        return ShiftFact(start: start, end: start.addingTimeInterval(hours * 3600), activity: activity)
    }

    func testPlanningPaysThePriceShiftAfterShift() throws {
        // 50 € à 10 € net de l'heure : 5 h. Trois heures demain, puis deux des quatre heures d'après.
        let plan: PriceInHours.Plan = try XCTUnwrap(PriceInHours.plan(cents: 5_000, netHourlyCents: 1_000, shifts: [shift(48, 4), shift(24, 3), shift(30, 2, .education)], now: now))
        XCTAssertEqual(plan.minutes, 300)
        XCTAssertEqual(plan.slices.map { $0.part }, [1, 0.5])
        XCTAssertEqual(plan.slices.map { $0.cents }, [3_000, 2_000])
        XCTAssertEqual(plan.paidAt, now.addingTimeInterval(50 * 3600))
        XCTAssertEqual(plan.missingMinutes, 0)
    }

    func testRunningShiftCountsFromNow() throws {
        let plan: PriceInHours.Plan = try XCTUnwrap(PriceInHours.plan(cents: 1_000, netHourlyCents: 1_000, shifts: [shift(-2, 4)], now: now))
        XCTAssertEqual(plan.paidAt, now.addingTimeInterval(3600))
        XCTAssertEqual(plan.slices.first?.part, 0.5)
    }

    func testShortPlanningSaysWhatIsMissing() throws {
        let plan: PriceInHours.Plan = try XCTUnwrap(PriceInHours.plan(cents: 5_000, netHourlyCents: 1_000, shifts: [shift(-9, 3), shift(24, 3)], now: now))
        XCTAssertNil(plan.paidAt)
        XCTAssertEqual(plan.missingMinutes, 120)
        XCTAssertEqual(plan.slices.count, 1)
        XCTAssertNil(PriceInHours.plan(cents: 0, netHourlyCents: 1_000, shifts: [], now: now))
        XCTAssertNil(PriceInHours.plan(cents: 5_000, netHourlyCents: 0, shifts: [], now: now))
    }

    func testDaysOfWorkAreRoundedToHalves() {
        XCTAssertEqual(PriceInHours.inShifts(minutes: 720, usual: 240), "3 jours de taf")
        XCTAssertEqual(PriceInHours.inShifts(minutes: 360, usual: 240), "Un jour et demi de taf")
        XCTAssertEqual(PriceInHours.inShifts(minutes: 250, usual: 240), "Un jour de taf")
        XCTAssertEqual(PriceInHours.inShifts(minutes: 120, usual: 240), "Une demi-journée de taf")
        XCTAssertEqual(PriceInHours.inShifts(minutes: 20, usual: 240), "Même pas une demi-journée de taf")
        XCTAssertNil(PriceInHours.inShifts(minutes: 20, usual: nil))
    }
}
