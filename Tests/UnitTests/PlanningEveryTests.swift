import XCTest
@testable import PersonalLifeTracker

/// « Tous les samedis 10h-18h jusqu'à Noël ». Mercredi 18 novembre 2026.
final class PlanningEveryTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func read(_ text: String) -> (days: [String], guessed: Bool) {
        let now: Date = makeDate(calendar, 2026, 11, 18, 11, 0)
        let entries: [PlanningMessageParser.Entry] = PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true).entries
        let days: [String] = entries.map { (e: PlanningMessageParser.Entry) -> String in
            let c: DateComponents = calendar.dateComponents([.day, .month], from: e.day)
            return "\(c.day ?? 0)/\(c.month ?? 0) " + e.ranges.map { "\($0.startMinutes)-\($0.endMinutes)" }.joined(separator: "+")
        }
        return (days, entries.contains { $0.isGuessed })
    }

    func testRepeatsUntilTheWrittenDate() {
        let christmas = read("Tous les samedis 10h-18h jusqu'à Noël")
        XCTAssertEqual(christmas.days, ["21/11 600-1080", "28/11 600-1080", "5/12 600-1080", "12/12 600-1080", "19/12 600-1080"])
        XCTAssertFalse(christmas.guessed)
        XCTAssertEqual(read("chaque samedi 10h-18h jusqu'au 5 décembre").days.count, 3)
        XCTAssertEqual(read("tous les samedis 10h-18h jusqu'au 28/11").days.count, 2)
        XCTAssertEqual(read("tous les samedis 10h-18h jusqu'à fin novembre").days.count, 2)
    }

    /// Sans date de fin : quatre semaines, marquées à vérifier.
    func testWithoutAnEndDateItAsksToCheck() {
        // « De décembre » : ni avant, ni après.
        XCTAssertEqual(read("tous les samedis de décembre 10h-18h").days.count, 4)
        XCTAssertFalse(read("tous les samedis de décembre 10h-18h").guessed)
        XCTAssertEqual(read("tous les samedis 10h-18h jusqu'en novembre").days.count, read("tous les samedis 10h-18h jusqu'à fin novembre").days.count)
        let open = read("Tu bosses tous les samedis 10h-18h")
        XCTAssertEqual(open.days, ["21/11 600-1080", "28/11 600-1080", "5/12 600-1080", "12/12 600-1080"])
        XCTAssertTrue(open.guessed)
        XCTAssertFalse(read("tous les samedis 10h-18h jusqu'à Noël").guessed)
    }

    func testSeveralDays() {
        XCTAssertEqual(read("tous les mercredis 14h-18h et samedis 10h-18h jusqu'au 28 novembre").days,
                       ["18/11 840-1080", "21/11 600-1080", "25/11 840-1080", "28/11 600-1080"])
    }

    func testOneOffDayIsNotRepeated() {
        XCTAssertEqual(read("tous les samedis 10h-18h jusqu'au 28 novembre et ce dimanche 9h-13h").days,
                       ["21/11 600-1080", "22/11 540-780", "28/11 600-1080"])
    }

    func testOneShiftStaysOneShift() {
        XCTAssertEqual(read("samedi 10h-18h").days, ["21/11 600-1080"])
        XCTAssertEqual(read("samedi de 10h jusqu'à 18h").days, ["21/11 600-1080"])
    }
}
