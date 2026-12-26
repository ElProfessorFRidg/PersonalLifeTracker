import XCTest
@testable import PersonalLifeTracker

final class ClassWorkGridTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    func testFourWeeksFromMonday() {
        let now: Date = makeDate(cal, 2027, 1, 13, 18, 0)
        let shift: ShiftFact = ShiftFact(start: makeDate(cal, 2027, 1, 18, 9, 0), end: makeDate(cal, 2027, 1, 18, 13, 0), activity: .work)
        let lesson: ClassSlot = ClassSlot(subject: "Maths", start: makeDate(cal, 2027, 1, 18, 10, 0), end: makeDate(cal, 2027, 1, 18, 12, 0), placeUID: nil)
        let clashes: [ClassWorkConflict] = ClassWorkRules.conflicts(shifts: [shift], classes: [lesson], now: now)
        let grid: [[ClassWorkDay]] = ClassWorkGrid.days(shifts: [shift], classes: [lesson], clashes: clashes, now: now, calendar: cal)
        XCTAssertEqual(grid.map { $0.count }, [7, 7, 7, 7])
        XCTAssertEqual(grid[0][0].day, makeDate(cal, 2027, 1, 11, 0, 0))
        XCTAssertTrue(grid[0][1].isPast)
        XCTAssertFalse(grid[0][2].isPast, "Aujourd'hui n'est pas passé")
        XCTAssertTrue(grid[1][0].hasClass && grid[1][0].hasWork && grid[1][0].isClash)
        XCTAssertEqual(grid.flatMap { $0 }.filter { $0.isClash }.count, 1)
        XCTAssertEqual(ClassWorkGrid.summary(grid), "1 jour de cours, 1 jour de taf, 1 avec les deux")
    }

    func testTheClockChangeKeepsSevenDays() {
        let now: Date = makeDate(cal, 2027, 3, 20, 12, 0)
        let grid: [[ClassWorkDay]] = ClassWorkGrid.days(shifts: [], classes: [], clashes: [], now: now, calendar: cal)
        XCTAssertEqual(Set(grid.flatMap { $0 }.map { $0.day }).count, 28)
        XCTAssertEqual(grid[3][6].day, makeDate(cal, 2027, 4, 11, 0, 0))
    }
}
