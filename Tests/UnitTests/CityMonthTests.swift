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

    func testTheYearHasTwelveDistricts() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2026, 2, 3, 9, 0), end: makeDate(cal, 2026, 2, 3, 12, 0)),
                          SessionFact(activity: .education, start: makeDate(cal, 2026, 12, 31, 9, 0), end: makeDate(cal, 2026, 12, 31, 11, 0)),
                          SessionFact(activity: .work, start: makeDate(cal, 2025, 12, 31, 9, 0), end: makeDate(cal, 2025, 12, 31, 11, 0))]
        let now: Date = makeDate(cal, 2026, 12, 31, 20, 0)
        let year: [CityDistrict] = CityMonth.districts(facts: facts, year: FactPeriods.year(now, calendar: cal), now: now, calendar: cal)
        XCTAssertEqual(year.map { $0.blocks.count }, [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
        XCTAssertEqual(year.map { $0.work }, [0, 180, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(year.map { $0.study }.last, 120)
    }

    func testReplayBuildsTheMonthDayByDay() {
        let blocks: [CityBlock] = (0..<30).map { (i: Int) -> CityBlock in
            var one: CityBlock = CityBlock(day: makeDate(cal, 2026, 11, i + 1, 0, 0), number: i + 1, column: i % 7, row: i / 7)
            one.work = 60
            return one
        }
        let start: (block: CityBlock?, minutes: Int) = CityReplay.state(blocks, progress: 0), end: (block: CityBlock?, minutes: Int) = CityReplay.state(blocks, progress: 1)
        XCTAssertEqual([start.block?.number, start.minutes, end.block?.number, end.minutes], [1, 60, 30, 1800])
        XCTAssertEqual(blocks.map { CityReplay.share($0, of: 30, progress: 0) }.max(), 0)
        XCTAssertEqual(blocks.map { CityReplay.share($0, of: 30, progress: 1) }.min(), 1)
        XCTAssertEqual(CityReplay.progress(elapsed: 99, days: 30), 1)
        XCTAssertEqual(CityReplay.state([], progress: 0.5).minutes, 0)
    }

    func testTheWidgetCityFollowsTheClock() {
        let month: Date = makeDate(cal, 2026, 12, 1, 0, 0), written: Date = makeDate(cal, 2026, 12, 10, 14, 0)
        let blocks: [CityBlock] = (0..<31).map { (i: Int) -> CityBlock in
            var one: CityBlock = CityBlock(day: cal.date(byAdding: .day, value: i, to: month)!, number: i + 1, column: (i + 1) % 7, row: (i + 1) / 7)
            if i == 9 { (one.work, one.planned) = (30, 121) }
            if i == 11 { one.ground = .leave }
            return one
        }
        var snapshot: WidgetSnapshot = WidgetSnapshot(generatedAt: written, moduleEnabled: true, running: nil, weekStart: month, weekEnd: month, days: [], upcoming: [])
        XCTAssertEqual(snapshot.cityBlocks(at: written, calendar: cal), [])
        snapshot.city = WidgetSnapshot.City(month: month, blocks: blocks)
        snapshot.running = WidgetSnapshot.Running(id: UUID(), activityRaw: ActivityType.work.rawValue, placeName: nil, start: makeDate(cal, 2026, 12, 10, 13, 30), plannedEnd: nil)
        // Une heure après l'écriture : 1 h 30 de session, une heure de moins à faire.
        let today: CityBlock = snapshot.cityBlocks(at: makeDate(cal, 2026, 12, 10, 15, 0), calendar: cal)[9]
        XCTAssertEqual([today.work, today.planned], [120, 75])
        XCTAssertTrue(today.isToday && today.isRunning)
        XCTAssertEqual([today.column, today.row], [blocks[9].column, blocks[9].row])
        snapshot.running = nil
        // Le lendemain, sans rouvrir l'app : le prévu d'hier n'attend plus.
        let next: [CityBlock] = snapshot.cityBlocks(at: makeDate(cal, 2026, 12, 11, 9, 0), calendar: cal)
        XCTAssertEqual([next[9].planned, next[9].work], [0, 30])
        XCTAssertTrue(next[10].isToday)
        XCTAssertEqual([next[8].ground, next[11].ground, next[12].ground], [.tree, .leave, .empty])
        XCTAssertEqual(snapshot.cityBlocks(at: makeDate(cal, 2027, 1, 1, 0, 0), calendar: cal), [])
    }
}
