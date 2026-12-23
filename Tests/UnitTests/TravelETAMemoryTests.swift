import XCTest
@testable import PersonalLifeTracker

/// Durée de trajet gardée entre deux reprogrammations des rappels.
final class TravelETAMemoryTests: XCTestCase {
    private var suite: String = ""
    private var memory: TravelETAMemory = TravelETAMemory()
    private let place: UUID = UUID()

    override func setUp() {
        super.setUp()
        let isolated = makeIsolatedDefaults()
        suite = isolated.name
        memory = TravelETAMemory(defaults: isolated.defaults)
    }

    override func tearDown() {
        memory.defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func shift(_ start: Date) -> TravelShift {
        return TravelShift(id: UUID(), start: start, end: start.addingTimeInterval(3600), placeUID: place, activity: .work)
    }

    func testDurationIsKeptUntilTheTransportChanges() {
        let evening: TravelShift = shift(nov16(18, 0))
        memory.remember(seconds: 900, for: evening, mode: .walking, now: nov16(12, 0))
        XCTAssertEqual(memory.known(for: [evening], mode: { _ in .walking }), [nov16(18, 0): 900])
        XCTAssertEqual(memory.known(for: [evening], mode: { _ in .driving }), [:])
    }

    func testNewDurationReplacesTheOldOneAndStartedShiftsAreForgotten() {
        let noon: TravelShift = shift(nov16(12, 30))
        let evening: TravelShift = shift(nov16(18, 0))
        memory.remember(seconds: 600, for: noon, mode: .walking, now: nov16(12, 0))
        memory.remember(seconds: 900, for: evening, mode: .walking, now: nov16(12, 0))
        memory.remember(seconds: 1200, for: evening, mode: .walking, now: nov16(13, 0))
        XCTAssertEqual(memory.known(for: [noon, evening], mode: { _ in .walking }), [nov16(18, 0): 1200])
    }
}
