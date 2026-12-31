import XCTest
@testable import PersonalLifeTracker

final class BusyTimesTests: XCTestCase {
    /// Rangées d'avance ou relues une par une, les plages donnent la même réponse.
    func testSameAnswerAsReadingEveryTime() {
        var seed: UInt64 = 42
        func random(_ limit: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(limit))
        }
        func date(_ minutes: Int) -> Date { return Date(timeIntervalSinceReferenceDate: Double(minutes) * 60) }
        for _ in 0..<60 {
            let list: [(start: Date, end: Date)] = (0..<random(25)).map { (_: Int) -> (start: Date, end: Date) in
                let start: Int = random(500)
                return (date(start), date(start + random(60)))
            }
            let times: BusyTimes = BusyTimes(list)
            for _ in 0..<60 {
                let from: Date = date(random(560))
                let to: Date = from.addingTimeInterval(Double(random(50)) * 60)
                XCTAssertEqual(times.touches(start: from, end: to), list.contains { $0.start < to && $0.end > from })
            }
        }
    }

    func testNothingTouchesAnEmptyList() {
        XCTAssertFalse(BusyTimes([]).touches(start: Date(), end: Date().addingTimeInterval(60)))
    }

    /// Lue une fois, la règle des jours sans cours dit la même chose que jour par jour.
    func testDaysOffReadOnceSayTheSame() {
        let cal: Calendar = TestCalendar.paris
        let breaks: [SchoolBreak] = [
            SchoolBreak(id: "toussaint", name: "Toussaint", zone: "all", startDay: "2026-10-17", endDay: "2026-11-01"),
            SchoolBreak(id: "a", name: "Hiver", zone: "A", startDay: "2027-02-13", endDay: "2027-02-28"),
            SchoolBreak(id: "c", name: "Hiver", zone: "C", startDay: "2027-02-06", endDay: "2027-02-21"),
            SchoolBreak(id: "faux", name: "Illisible", zone: "all", startDay: "2027-02-31", endDay: "2027-03-05")
        ]
        for zone in SchoolZone.allCases {
            let isBreak: (Date) -> Bool = SchoolCalendarRules.breakTest(in: breaks, zone: zone, calendar: cal)
            for offset in 0..<400 {
                let day: Date = makeDate(cal, 2026, 9, 1, 15, 0).addingTimeInterval(Double(offset) * 86_400)
                XCTAssertEqual(isBreak(day), SchoolCalendarRules.isSchoolBreak(day, in: breaks, zone: zone, calendar: cal))
            }
        }
    }
}
