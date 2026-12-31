import XCTest
@testable import PersonalLifeTracker

final class WeekShareRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()

    private var shifts: [ShiftFact] {
        return [ShiftFact(start: nov16(18, 0), end: nov16(22, 0), placeID: shop),
                ShiftFact(start: nov16(8, 0), end: nov16(17, 0), activity: .education)]
    }

    private func poster(_ shifts: [ShiftFact]) -> WeekPoster { return WeekPoster(shifts: shifts, weekStart: nov16(0, 0), calendar: calendar) }

    func testSevenDaysWithTheirHoursInOrder() {
        let week: WeekPoster = poster(shifts)
        XCTAssertEqual(week.days.count, 7)
        XCTAssertEqual(week.days.first?.spans, [WeekPosterSpan(activity: .education, start: 480, end: 1020), WeekPosterSpan(activity: .work, start: 1080, end: 1320)])
        XCTAssertEqual(week.days.map { $0.name + $0.number }, ["Lun16", "Mar17", "Mer18", "Jeu19", "Ven20", "Sam21", "Dim22"])
        XCTAssertEqual(week.days.last?.spans, [])
        XCTAssertEqual(week.workMinutes, 240)
        XCTAssertEqual(week.lines, 8)
    }

    func testPosterHoursShowEverything() {
        XCTAssertEqual(poster(shifts).hours, 8...22)
        XCTAssertEqual(poster([]).hours, 8...20)
        XCTAssertNil(poster([]).total)
        // Un seul soir : dix heures de haut, sans dépasser minuit.
        XCTAssertEqual(poster([ShiftFact(start: nov16(18, 0), end: nov16(21, 0))]).hours, 14...24)
        // Fini après minuit : la grille s'arrête à 24 h, l'heure écrite reste la vraie.
        let night: WeekPoster = poster([ShiftFact(start: nov16(22, 0), end: nov17(2, 30))])
        XCTAssertEqual(night.hours, 14...24)
        XCTAssertEqual(night.days[0].spans.map { WeekPoster.clock($0.end) }, ["02:30"])
        XCTAssertEqual(WeekPoster.short(night.days[0].spans[0].end), "2h30")
        XCTAssertEqual(WeekPoster.short(480), "8h")
    }

    func testPosterIsReadOutLoud() {
        XCTAssertTrue(poster(shifts).spoken.contains("Lun 16, Cours de 08:00 à 17:00, Taf de 18:00 à 22:00. Mar 17, repos"))
    }

    /// Une affichette passe par les lettres d'avant et s'arrête sur la bonne.
    func testFlapStopsOnTheRightLetter() {
        XCTAssertEqual(WeekPoster.flap("C", stepsLeft: 2), "A")
        XCTAssertEqual(WeekPoster.flap("C", stepsLeft: 0), "C")
        XCTAssertEqual(WeekPoster.flap(" ", stepsLeft: 1), ":")
        XCTAssertEqual(WeekPoster.flap("é", stepsLeft: 3), "é")
    }

    func testCalendarFileIsReadBackByTheAppItself() {
        let text: String = WeekShareRules.ics(shifts, placeName: { $0 == nil ? nil : "Supérette, centre" }, now: nov16(7, 0))
        XCTAssertTrue(text.contains("DTSTART:20261116T180000Z\r\nDTEND:20261116T220000Z\r\nSUMMARY:Taf\r\nLOCATION:Supérette\\, centre"))
        XCTAssertEqual(text.components(separatedBy: "BEGIN:VEVENT").count - 1, 2)
        let back: ICSReader.Result = ICSReader.read(text, calendar: calendar, now: nov16(7, 0))
        XCTAssertEqual(back.items.map { $0.start }.sorted(), [nov16(8, 0), nov16(18, 0)])
        XCTAssertTrue(text.hasSuffix("END:VCALENDAR\r\n"))
    }
}
