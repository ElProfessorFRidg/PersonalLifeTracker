import XCTest
@testable import PersonalLifeTracker

/// Fichiers .ics : répétitions, exceptions, annulations, heure d'été.
final class ICSReaderTests: XCTestCase {
    private var paris: Calendar {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? calendar.timeZone
        return calendar
    }

    private func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return makeDate(paris, 2026, month, day, hour, minute)
    }

    private func read(_ lines: [String], now: Date) -> ICSReader.Result {
        let text: String = (["BEGIN:VCALENDAR", "BEGIN:VEVENT"] + lines + ["END:VEVENT", "END:VCALENDAR"]).joined(separator: "\r\n")
        return ICSReader.read(text, calendar: paris, now: now)
    }

    func testEveryOtherWeekOnTwoDays() {
        let result: ICSReader.Result = read(["DTSTART;TZID=Europe/Paris:20261102T080000", "DTEND;TZID=Europe/Paris:20261102T100000",
                                             "RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH;COUNT=4", "SUMMARY:Maths\\, TD"], now: at(11, 2, 7))
        XCTAssertEqual(result.items.map { $0.start }, [at(11, 2, 8), at(11, 5, 8), at(11, 16, 8), at(11, 19, 8)])
        XCTAssertEqual(result.items.first?.title, "Maths, TD")
        XCTAssertEqual(result.items.first?.end, at(11, 2, 10))
    }

    func testPastOccurrencesCountButAreNotReturned() {
        let result: ICSReader.Result = read(["DTSTART;TZID=Europe/Paris:20261102T080000", "DTEND;TZID=Europe/Paris:20261102T100000",
                                             "RRULE:FREQ=WEEKLY;COUNT=3"], now: at(11, 12, 7))
        XCTAssertEqual(result.items.map { $0.start }, [at(11, 16, 8)])
    }

    func testLocalHourSurvivesTheClockChangeAndUntilStops() {
        // Passage à l'heure d'hiver le 25 octobre 2026.
        let result: ICSReader.Result = read(["DTSTART;TZID=Europe/Paris:20261019T080000", "DTEND;TZID=Europe/Paris:20261019T090000",
                                             "RRULE:FREQ=WEEKLY;UNTIL=20261102T230000Z"], now: at(10, 19, 7))
        XCTAssertEqual(result.items.map { $0.start }, [at(10, 19, 8), at(10, 26, 8), at(11, 2, 8)])
    }

    func testExceptionMovedOccurrenceAndCancellation() {
        let text: String = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:cours-1
        DTSTART;TZID=Europe/Paris:20261102T080000
        DTEND;TZID=Europe/Paris:20261102T100000
        RRULE:FREQ=WEEKLY;COUNT=4
        EXDATE;TZID=Europe/Paris:20261109T080000
        BEGIN:VALARM
        TRIGGER:-PT15M
        DURATION:PT5M
        END:VALARM
        END:VEVENT
        BEGIN:VEVENT
        UID:cours-1
        RECURRENCE-ID;TZID=Europe/Paris:20261116T080000
        DTSTART;TZID=Europe/Paris:20261117T140000
        DURATION:PT1H30M
        END:VEVENT
        BEGIN:VEVENT
        UID:cours-2
        STATUS:CANCELLED
        DTSTART;TZID=Europe/Paris:20261103T080000
        DTEND;TZID=Europe/Paris:20261103T100000
        END:VEVENT
        END:VCALENDAR
        """
        let result: ICSReader.Result = ICSReader.read(text, calendar: paris, now: at(11, 2, 7))
        XCTAssertEqual(result.items.map { $0.start }, [at(11, 2, 8), at(11, 17, 14), at(11, 23, 8)])
        XCTAssertEqual(result.items[1].end, at(11, 17, 15, 30))
        XCTAssertEqual(result.skipped, 1)
    }

    func testAllDayAndUnreadableRulesAreCounted() {
        XCTAssertEqual(read(["DTSTART;VALUE=DATE:20261102", "DTEND;VALUE=DATE:20261103"], now: at(11, 2, 7)).skipped, 1)
        XCTAssertEqual(read(["DTSTART:20261102T080000Z", "DTEND:20261102T090000Z", "RRULE:FREQ=WEEKLY;BYSETPOS=1"], now: at(11, 2, 7)).skipped, 1)
    }

    /// Pronote écrit la salle à part : elle suit la matière. Une adresse ou une salle déjà dans le titre ne s'ajoute pas.
    func testRoomFollowsTheSubject() {
        let result: ICSReader.Result = read(["DTSTART;TZID=Europe/Paris:20261102T080000", "DTEND;TZID=Europe/Paris:20261102T090000",
                                             "SUMMARY:Maths", "LOCATION:Salle B204"], now: at(11, 2, 7))
        XCTAssertEqual(result.items.first?.title, "Maths, B204")
        XCTAssertEqual(ICSReader.withRoom("Maths - B204", location: "B204"), "Maths - B204")
        XCTAssertEqual(ICSReader.withRoom("CM Droit", location: "Amphi A, bâtiment 3"), "CM Droit, Amphi A")
        XCTAssertEqual(ICSReader.withRoom("Taf", location: "12 rue des Lilas, 37000 Tours"), "Taf")
        XCTAssertEqual(ICSReader.withRoom("Taf", location: nil), "Taf")
    }
}
