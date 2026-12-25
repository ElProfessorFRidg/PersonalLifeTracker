import XCTest
@testable import PersonalLifeTracker

/// Décembre 2026 commence un mardi.
final class CityMonthTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, 12, day, hour, minute) }

    private func blocks(_ facts: AppFacts, now: Date) -> [CityBlock] {
        return CityMonth.blocks(facts: facts, month: FactPeriods.month(at(1), calendar: cal), now: now, calendar: cal)
    }

    private var facts: AppFacts {
        var f: AppFacts = AppFacts()
        f.base = .exact
        f.sessions = [SessionFact(activity: .education, start: at(8, 8), end: at(8, 12)), SessionFact(start: at(8, 17), end: at(8, 21)),
                      SessionFact(start: at(10, 10), end: nil)]
        f.shifts = [ShiftFact(start: at(8, 17), end: at(8, 21)), ShiftFact(start: at(10, 10), end: at(10, 14)),
                    ShiftFact(start: at(12, 9), end: at(12, 13)), ShiftFact(start: at(20, 9), end: at(20, 13))]
        f.leaves = [LeaveFact(startDay: at(19), endDay: at(21))]
        return f
    }

    func testEveryDayHasItsPlot() {
        let all: [CityBlock] = blocks(facts, now: at(10, 12))
        XCTAssertEqual(all.count, 31)
        XCTAssertEqual([all[0].column, all[0].row, all[6].column, all[6].row], [1, 0, 0, 1])
        XCTAssertEqual(all[30].row, 4)
        XCTAssertEqual(all[7].study, 240)
        XCTAssertEqual(all[7].work, 240)
        XCTAssertTrue(all[7].isLate)
        XCTAssertEqual(all[7].planned, 0)
        XCTAssertEqual(all[2].ground, .tree)
        XCTAssertEqual(all[14].ground, .empty)
    }

    /// Aujourd'hui : fait en dur, le reste en pointillés. En congé, le créneau prévu ne se construit pas.
    func testTodayGrowsAndLeaveStaysFree() {
        let all: [CityBlock] = blocks(facts, now: at(10, 12))
        XCTAssertTrue(all[9].isRunning && all[9].isToday)
        XCTAssertEqual([all[9].work, all[9].planned], [120, 120])
        XCTAssertEqual(all[11].planned, 240)
        XCTAssertEqual(all[19].ground, .leave)
        XCTAssertFalse(all[19].isBuilding)
    }

    func testMapFitsAndTouchesTheFrontBuilding() {
        let all: [CityBlock] = blocks(facts, now: at(10, 12))
        let map: CityMap = CityMap(width: 320, blocks: all)
        for one in all {
            let c: CityPoint = map.center(one)
            XCTAssertGreaterThanOrEqual(c.x - map.halfWidth, -0.001)
            XCTAssertLessThanOrEqual(c.x + map.halfWidth, 320.001)
            XCTAssertLessThanOrEqual(c.y + map.halfDepth, 320 * CityMap.aspect)
            XCTAssertGreaterThanOrEqual(c.y - map.halfDepth - map.height(minutes: 2000), -0.001)
        }
        let tall: CityPoint = map.center(all[7])
        XCTAssertEqual(map.hit(CityPoint(x: tall.x, y: tall.y - map.height(minutes: 480)), blocks: all)?.number, 8)
        XCTAssertEqual(map.hit(map.center(all[2]), blocks: all)?.number, 3)
        XCTAssertNil(map.hit(CityPoint(x: 1, y: 1), blocks: all))
        XCTAssertEqual(map.height(minutes: 0), 0)
        XCTAssertEqual(CityMap.ordered(all).last.map { $0.column + $0.row }, all.map { $0.column + $0.row }.max())
    }
}
