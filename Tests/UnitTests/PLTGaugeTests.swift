import XCTest
@testable import PersonalLifeTracker

final class PLTGaugeTests: XCTestCase {
    func testScaleIsTheTargetWhileBelowIt() {
        XCTAssertEqual(PLTGauge.scale(done: 6, planned: 3, target: 13), 13)
    }

    func testScaleGrowsPastTheTarget() {
        XCTAssertEqual(PLTGauge.scale(done: 11, planned: 5, target: 13), 16.64, accuracy: 0.001)
    }

    func testScaleNeverDividesByZero() {
        XCTAssertEqual(PLTGauge.scale(done: 0, planned: 0, target: nil), 1)
        XCTAssertEqual(PLTGauge.scale(done: 0, planned: 0, target: 0), 1)
    }
}
