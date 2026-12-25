import XCTest
@testable import PersonalLifeTracker

final class NightPlanTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { return makeDate(TestCalendar.utc, 2026, 11, d, h, m) }

    private func night(_ end: Date, _ start: Date) -> ShortNightResult {
        return ShortNightResult(lastEnd: end, nextStart: start, restMinutes: Int(start.timeIntervalSince(end)) / 60, thresholdMinutes: 480)
    }

    func testBedtimeLeavesEightHours() {
        // Reprise à 8 h, 1 h 15 pour se préparer et y aller : lever 6 h 45, coucher 22 h 45.
        XCTAssertEqual(ShortNightRules.plan(night(at(3, 20), at(4, 8)), readyMinutes: 75, calendar: cal), NightPlan(bed: at(3, 22, 45), wake: at(4, 6, 45), sleepMinutes: 480))
    }

    func testAShortNightStartsRightAfterWork() {
        XCTAssertEqual(ShortNightRules.plan(night(at(3, 23), at(4, 6)), readyMinutes: 60, calendar: cal), NightPlan(bed: at(3, 23), wake: at(4, 5), sleepMinutes: 360))
    }

    func testALateStartAsksNothing() {
        XCTAssertNil(ShortNightRules.plan(night(at(3, 21), at(4, 18)), readyMinutes: 60, calendar: cal))
        XCTAssertNil(ShortNightRules.plan(night(at(3, 21), at(4, 11)), readyMinutes: 60, calendar: cal))
        // Se préparer prend plus que la nuit : aucun plan absurde.
        XCTAssertNil(ShortNightRules.plan(night(at(4, 2), at(4, 4)), readyMinutes: 180, calendar: cal))
    }
}
