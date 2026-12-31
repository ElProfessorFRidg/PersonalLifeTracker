import XCTest
@testable import PersonalLifeTracker

final class CoinJarTests: XCTestCase {
    func testEveryCoinFitsInTheJar() {
        XCTAssertEqual(CoinJar.spots.count, CoinJar.capacity)
        for spot in CoinJar.spots {
            XCTAssertGreaterThanOrEqual(spot.x - CoinJar.radius, 0)
            XCTAssertLessThanOrEqual(spot.x + CoinJar.radius, 1)
            XCTAssertGreaterThanOrEqual(spot.y - CoinJar.radius, 0)
            XCTAssertLessThanOrEqual(spot.y + CoinJar.radius, CoinJar.height)
        }
    }

    func testTheJarIsFullOnlyWhenTheGoalIsReached() {
        XCTAssertEqual(CoinJar.count(savedCents: 0, targetCents: 400_00), 0)
        XCTAssertEqual(CoinJar.count(savedCents: 1_00, targetCents: 400_00), 1)
        XCTAssertEqual(CoinJar.count(savedCents: 200_00, targetCents: 400_00), 20)
        XCTAssertEqual(CoinJar.count(savedCents: 399_99, targetCents: 400_00), 40)
        XCTAssertEqual(CoinJar.count(savedCents: 400_00, targetCents: 400_00), 41)
        XCTAssertEqual(CoinJar.count(savedCents: 500_00, targetCents: 400_00), 41)
        XCTAssertEqual(CoinJar.count(savedCents: 10_00, targetCents: 0), 0)
    }

    func testACoinFallsThenBouncesThenRests() {
        XCTAssertEqual(CoinJar.drop(0), 1)
        XCTAssertEqual(CoinJar.drop(0.55), 0, accuracy: 0.0001)
        XCTAssertEqual(CoinJar.drop(0.69), 0.12, accuracy: 0.0001)
        XCTAssertEqual(CoinJar.drop(1), 0, accuracy: 0.0001)
        XCTAssertEqual(CoinJar.drop(9), 0, accuracy: 0.0001)
    }

    func testAmountsNeverGoPastTheGoal() {
        XCTAssertEqual(CoinJar.amounts(targetCents: 400_00, remainingCents: 300_00), [10_00, 20_00, 50_00])
        XCTAssertEqual(CoinJar.amounts(targetCents: 400_00, remainingCents: 34_50), [10_00, 20_00, 34_50])
        XCTAssertEqual(CoinJar.amounts(targetCents: 400_00, remainingCents: 10_00), [10_00])
        XCTAssertEqual(CoinJar.amounts(targetCents: 60_00, remainingCents: 60_00), [2_00, 5_00, 10_00])
        XCTAssertEqual(CoinJar.amounts(targetCents: 1500_00, remainingCents: 900_00), [20_00, 50_00, 100_00])
        XCTAssertEqual(CoinJar.amounts(targetCents: 400_00, remainingCents: 0), [])
    }
}
