import XCTest
@testable import PersonalLifeTracker

/// Glisser, secouer : les règles, sans écran.
@MainActor
final class GestesTests: XCTestCase {
    func testAScrollIsNotASwipe() {
        XCTAssertTrue(SwipeRules.isSideways(CGPoint(x: 300, y: 100)))
        XCTAssertFalse(SwipeRules.isSideways(CGPoint(x: 100, y: 100)))
        XCTAssertFalse(SwipeRules.isSideways(CGPoint(x: 20, y: -300)))
    }

    func testLeftIsNextRightIsPrevious() {
        XCTAssertEqual(SwipeRules.step(distance: -60, velocity: 0), 1)
        XCTAssertEqual(SwipeRules.step(distance: 60, velocity: 0), -1)
        XCTAssertNil(SwipeRules.step(distance: 20, velocity: 50))
        XCTAssertEqual(SwipeRules.step(distance: -20, velocity: -600), 1)
        // Revenu en arrière avant de lever le doigt.
        XCTAssertNil(SwipeRules.step(distance: -80, velocity: 600))
    }

    func testGoingBackNeedsAThirdOfTheScreenOrAFlick() {
        XCTAssertTrue(SwipeRules.goesBack(distance: 150, velocity: 40, width: 393))
        XCTAssertFalse(SwipeRules.goesBack(distance: 90, velocity: 40, width: 393))
        XCTAssertTrue(SwipeRules.goesBack(distance: 60, velocity: 700, width: 393))
        // Revenu en arrière avant de lever le doigt.
        XCTAssertFalse(SwipeRules.goesBack(distance: 250, velocity: -400, width: 393))
    }

    func testARowNeverGoesRightAndResistsPastItsButtons() {
        XCTAssertEqual(SwipeRules.offset(base: 0, distance: 40, width: 168), 0)
        XCTAssertEqual(SwipeRules.offset(base: 0, distance: -100, width: 168), -100)
        XCTAssertEqual(SwipeRules.offset(base: -168, distance: -100, width: 168), -203, accuracy: 0.001)
        XCTAssertTrue(SwipeRules.staysOpen(x: -90, velocity: 0, width: 168))
        XCTAssertFalse(SwipeRules.staysOpen(x: -70, velocity: 0, width: 168))
        XCTAssertTrue(SwipeRules.staysOpen(x: -10, velocity: -500, width: 168))
        XCTAssertFalse(SwipeRules.staysOpen(x: -160, velocity: 500, width: 168))
    }

    func testShakeUndoesTheLastActionForAMinute() {
        var clock: Date = Date(timeIntervalSince1970: 1_000_000)
        let center: UndoCenter = UndoCenter(toastDuration: 60, now: { clock })
        var count: Int = 0
        XCTAssertFalse(center.undoLatest(within: 60))
        center.register(message: "A") { count += 1 }
        clock = clock.addingTimeInterval(30)
        XCTAssertTrue(center.undoLatest(within: 60))
        XCTAssertFalse(center.undoLatest(within: 60))
        center.register(message: "B") { count += 1 }
        clock = clock.addingTimeInterval(61)
        XCTAssertFalse(center.undoLatest(within: 60))
        XCTAssertEqual(count, 1)
    }

    func testTheRainFollowsTheWeek() {
        XCTAssertEqual(Set(PluieRules.pieces([])).count, 3)
        let week: [ActivityType] = PluieRules.pieces([(.work, 600), (.education, 300), (.shopping, 0)])
        XCTAssertEqual(week.filter { $0 == .work }.count, 10)
        XCTAssertEqual(week.filter { $0 == .education }.count, 5)
        XCTAssertFalse(week.contains(.shopping))
        XCTAssertLessThanOrEqual(PluieRules.pieces([(.work, 4000), (.education, 1), (.shopping, 1)]).count, PluieRules.limit + 2)
    }
}
