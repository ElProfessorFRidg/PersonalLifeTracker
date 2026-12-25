import XCTest
@testable import PersonalLifeTracker

/// La semaine en paysage. Le 16 novembre 2026 est un lundi.
final class WeekReliefTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func relief(_ shifts: [(day: Int, from: Int, to: Int, activity: ActivityType)]) -> WeekRelief {
        let facts: [ShiftFact] = shifts.map { ShiftFact(start: makeDate(cal, 2026, 11, $0.day, $0.from, 0), end: makeDate(cal, 2026, 11, $0.day, $0.to, 0), activity: $0.activity) }
        return WeekRelief(poster: WeekPoster(shifts: facts, weekStart: makeDate(cal, 2026, 11, 16, 0, 0), calendar: cal))
    }

    func testHeightsHoursAndSun() {
        let week: WeekRelief = relief([(16, 18, 21, .work), (17, 8, 12, .education), (17, 13, 16, .education), (17, 18, 21, .work), (21, 9, 12, .work), (21, 14, 23, .work)])
        XCTAssertEqual(week.days.count, 7)
        // Samedi : 12 h, le sommet. Lundi : un quart.
        XCTAssertEqual(week.days[5].work, 1)
        XCTAssertEqual(week.days[0].work, 0.25)
        XCTAssertEqual(week.days[0].hours, ["18-21"])
        XCTAssertEqual(week.days[5].hours, ["9-12", "14-23"])
        XCTAssertEqual(week.days[1].hours, ["18-21"])
        XCTAssertTrue(week.days[2].isFree)
        XCTAssertEqual(week.sunny, 6)
        XCTAssertEqual(relief([(17, 8, 12, .education), (17, 13, 16, .education)]).days[1].hours, ["8-16"])
    }

    func testAQuietWeekStaysLow() {
        XCTAssertEqual(relief([(16, 18, 21, .work)]).days[0].work, 0.5)
        XCTAssertEqual(relief([]).days.filter { $0.isFree }.count, 7)
        XCTAssertEqual(relief([(22, 9, 12, .work)]).sunny, 5)
        XCTAssertEqual(WeekRelief.short(8 * 60 + 30), "8:30")
        XCTAssertEqual(WeekRelief.short(25 * 60), "1")
        XCTAssertEqual([7, 12, 19, 23, 2].map { WeekRelief.scene(hour: $0) }, [.dawn, .day, .dusk, .night, .night])
    }
}
