import XCTest
@testable import PersonalLifeTracker

/// Une arrivée et un départ du lycée comparés à l'emploi du temps.
final class ClassDayRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private let day: [ClassSlot] = [
        ClassSlot(subject: "Maths", start: nov16(8, 0), end: nov16(10, 0), placeUID: nil),
        ClassSlot(subject: "Anglais", start: nov16(10, 15), end: nov16(12, 0), placeUID: nil),
        ClassSlot(subject: "Physique", start: nov16(13, 30), end: nov16(17, 0), placeUID: nil)
    ]

    private func slot(_ arrival: Date, _ leaving: Date?, place: UUID? = nil, classes: [ClassSlot]? = nil) -> ShiftFact? {
        return ClassDayRules.slot(arrival: arrival, leaving: leaving, placeID: place, classes: classes ?? day, calendar: calendar)
    }

    private func follows(_ arrival: Date, _ leaving: Date) -> Bool {
        guard let planned = slot(arrival, leaving) else { return false }
        return DetectionPlanning.follows(start: arrival, end: leaving, slot: planned)
    }

    func testWholeDayMorningAndAfternoonFollowTheTimetable() {
        XCTAssertTrue(follows(nov16(7, 52), nov16(17, 6)))
        XCTAssertTrue(follows(nov16(7, 52), nov16(12, 4)))
        XCTAssertTrue(follows(nov16(13, 25), nov16(17, 3)))
    }

    func testLeavingInTheMiddleOfAClassIsAsked() {
        XCTAssertFalse(follows(nov16(7, 52), nov16(15, 0)))
        XCTAssertFalse(follows(nov16(8, 40), nov16(17, 0)))
    }

    func testARunningDayEndsWithTheLastClass() {
        XCTAssertEqual(slot(nov16(7, 55), nil)?.end, nov16(17, 0))
        XCTAssertEqual(slot(nov16(7, 55), nil)?.start, nov16(8, 0))
    }

    func testOtherSchoolOtherDayAndTooEarlyDoNotMatch() {
        let here: UUID = UUID()
        let elsewhere: [ClassSlot] = [ClassSlot(subject: "Sport", start: nov16(8, 0), end: nov16(10, 0), placeUID: UUID())]
        XCTAssertNil(slot(nov16(7, 55), nil, place: here, classes: elsewhere))
        XCTAssertNil(slot(nov16(6, 0), nil))
        XCTAssertNil(slot(nov16(7, 55).addingTimeInterval(86_400), nil))
    }

    func testAPlannedSchoolDayIsOneBlockUntilTheLastClass() {
        let classes: [ClassSlot] = [ClassSlot(subject: "Maths", start: nov16(8, 0), end: nov16(10, 0), placeUID: nil),
                                    ClassSlot(subject: "Anglais", start: nov16(16, 0), end: nov16(17, 0), placeUID: nil)]
        let work: ShiftFact = ShiftFact(start: nov16(18, 0), end: nov16(22, 0), activity: .work)
        let oneClass: ShiftFact = ShiftFact(start: nov16(8, 0), end: nov16(10, 0), activity: .education)
        let midnight: Date = calendar.startOfDay(for: nov16(8, 0))
        let planned: [ShiftFact] = ClassDayRules.planned([oneClass, work], classes: classes, from: midnight, calendar: calendar)
        XCTAssertEqual(planned.count, 2)
        XCTAssertEqual(planned.first?.start, nov16(8, 0))
        XCTAssertEqual(planned.first?.end, nov16(17, 0))
        XCTAssertEqual(planned.last, work)
        let again: [ShiftFact] = ClassDayRules.planned([work], classes: classes, from: midnight, calendar: calendar)
        XCTAssertEqual(planned.first?.id, again.first?.id)
        XCTAssertEqual(DaySummary.plannedEnd(sessionStart: nov16(7, 55), activity: .education, shifts: planned), nov16(17, 0))
    }
}
