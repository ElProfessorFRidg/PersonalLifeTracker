import XCTest
@testable import PersonalLifeTracker

final class PLTInstrumentsTests: XCTestCase {

    // MARK: Cadran

    func testDialPutsNoonOnTopAndSixPmOnTheRight() {
        let center: CGPoint = CGPoint(x: 100, y: 100)
        let noon: CGPoint = DialMath.point(hour: 12, radius: 50, center: center)
        XCTAssertEqual(noon.x, 100, accuracy: 0.001)
        XCTAssertEqual(noon.y, 50, accuracy: 0.001)
        let evening: CGPoint = DialMath.point(hour: 18, radius: 50, center: center)
        XCTAssertEqual(evening.x, 150, accuracy: 0.001)
        XCTAssertEqual(evening.y, 100, accuracy: 0.001)
    }

    /// Le doigt retrouve l'heure dessinée, sur tout le tour.
    func testDialReadsBackTheHourUnderTheFinger() {
        let center: CGPoint = CGPoint(x: 100, y: 100)
        for step in 0..<288 {
            let hour: Double = Double(step) / 12
            XCTAssertEqual(DialMath.hour(at: DialMath.point(hour: hour, radius: 90, center: center), center: center), hour, accuracy: 0.0001)
        }
        let size: CGSize = CGSize(width: 200, height: 200)
        XCTAssertTrue(DialMath.isOnRing(CGPoint(x: 100, y: 8), size: size))
        XCTAssertFalse(DialMath.isOnRing(CGPoint(x: 100, y: 60), size: size), "le milieu garde ses boutons")
        XCTAssertFalse(DialMath.isOnRing(CGPoint(x: 2, y: 2), size: size), "un coin défile")
    }

    func testDialSegmentStaysInsideTheDay() {
        let night: (start: Double, end: Double)? = DialMath.clamped(DialSegment(startHour: 22, endHour: 26, tone: .work))
        XCTAssertEqual(night?.start, 22)
        XCTAssertEqual(night?.end, 24)
        XCTAssertNil(DialMath.clamped(DialSegment(startHour: 25, endHour: 27, tone: .work)))
        XCTAssertNil(DialMath.clamped(DialSegment(startHour: 9, endHour: 9, tone: .work)))
    }

    func testDialHourOfDate() throws {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let day: Date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23)))
        let evening: Date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 18, minute: 30)))
        XCTAssertEqual(DialMath.hour(of: evening, day: day, calendar: calendar), 18.5, accuracy: 0.0001)
        XCTAssertEqual(DialMath.hour(of: day.addingTimeInterval(-60), day: day, calendar: calendar), 0)
        XCTAssertEqual(DialMath.hour(of: day.addingTimeInterval(30 * 3600), day: day, calendar: calendar), 24)
    }

    // MARK: Grille de semaine

    private func block(_ day: Int, _ start: Double, _ end: Double) -> WeekBlock {
        return WeekBlock(id: UUID(), day: day, startHour: start, endHour: end, tone: .work, label: "")
    }

    func testOverlappingBlocksShareTheColumn() {
        let course: WeekBlock = block(0, 13, 16)
        let work: WeekBlock = block(0, 14, 17)
        let evening: WeekBlock = block(0, 18, 21)
        let other: WeekBlock = block(1, 14, 17)
        let lanes = WeekGridMath.lanes([evening, work, course, other])
        XCTAssertEqual(lanes[course.id]?.lane, 0)
        XCTAssertEqual(lanes[work.id]?.lane, 1)
        XCTAssertEqual(lanes[course.id]?.count, 2)
        XCTAssertEqual(lanes[evening.id]?.count, 1)
        XCTAssertEqual(lanes[other.id]?.count, 1)
    }

    func testTouchingBlocksDoNotOverlap() {
        let first: WeekBlock = block(0, 8, 12)
        let second: WeekBlock = block(0, 12, 14)
        XCTAssertEqual(WeekGridMath.lanes([first, second])[second.id]?.count, 1)
    }

    func testGridHoursGrowWithTheBlocks() {
        XCTAssertEqual(WeekGridMath.hours(for: []), 8...20)
        XCTAssertEqual(WeekGridMath.hours(for: [block(0, 6.5, 9), block(1, 18, 21.5)]), 6...22)
        XCTAssertEqual(WeekGridMath.hours(for: [block(0, 10, 12)]), 8...20)
    }

    // MARK: Courbe

    func testCurvePositionsRunLeftToRightAndUp() {
        let points: [CGPoint] = PLTAreaCurve.positions([0, 50, 100], from: 0, count: 5, top: 200)
        XCTAssertEqual(points.map { $0.x }, [0, 0.25, 0.5])
        XCTAssertEqual(points.map { $0.y }, [1, 0.75, 0.5])
    }

    func testTouchedHourIsRoundedDownAndStaysInTheGrid() {
        XCTAssertEqual(WeekGridMath.hour(at: 0, in: 8...20), 8)
        XCTAssertEqual(WeekGridMath.hour(at: 9.9, in: 8...20), 17)
        XCTAssertEqual(WeekGridMath.hour(at: 12.5, in: 8...20), 19)
        XCTAssertEqual(WeekGridMath.hour(at: -1, in: 0...24), 0)
        XCTAssertEqual(WeekGridMath.hour(at: 24, in: 0...24), 23)
    }

    /// Jour de paie : moins sur « Dernier du mois » (0) donne le 31, plus sur le 31 revient au début.
    func testStepperGoesAroundItsRange() {
        XCTAssertEqual(PLTStepperRow.wrapped(-1, in: 0...31), 31)
        XCTAssertEqual(PLTStepperRow.wrapped(32, in: 0...31), 0)
        XCTAssertEqual(PLTStepperRow.wrapped(28, in: 0...31), 28)
    }
}
