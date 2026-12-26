import XCTest
@testable import PersonalLifeTracker

/// « 14h-fermeture » : l'heure vient des créneaux déjà notés.
final class ClosingHoursTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mercredi 13 janvier 2027.
    private var now: Date { return makeDate(cal, 2027, 1, 13, 10, 0) }

    private func slot(_ day: Int, _ from: Int, _ fromMinute: Int, _ to: Int, _ toMinute: Int) -> DateInterval {
        return DateInterval(start: makeDate(cal, 2027, 1, day, from, fromMinute), end: makeDate(cal, 2027, 1, day, to, toMinute))
    }

    /// Mardi 5, jeudi 7, samedi 2 et 9, dimanche 3 et 10.
    private var known: [DateInterval] {
        return [slot(5, 14, 0, 20, 30), slot(7, 16, 0, 20, 30), slot(2, 8, 45, 19, 30), slot(9, 8, 45, 19, 30), slot(3, 8, 45, 13, 0), slot(10, 9, 0, 13, 0)]
    }

    private func read(_ text: String, known: [DateInterval]? = nil) -> [String] {
        let result = PlanningMessageParser.read(text, week: now, calendar: cal, now: now, guessesWeek: true, known: known ?? self.known)
        return result.entries.flatMap { (e: PlanningMessageParser.Entry) in
            e.ranges.map { "\(cal.component(.day, from: e.day)) \($0.startMinutes / 60):\($0.startMinutes % 60)-\($0.endMinutes / 60):\($0.endMinutes % 60)\(e.isGuessed ? " ?" : "")" }
        }
    }

    func testTheUsualClosingHour() {
        XCTAssertEqual(read("Vendredi 14h-fermeture"), ["15 14:0-20:30 ?"])
        XCTAssertEqual(read("vendredi 14h jusqu'à la fermeture"), ["15 14:0-20:30 ?"])
        // Le samedi et le dimanche ont leur heure à eux.
        XCTAssertEqual(read("samedi 10h/fermeture, dimanche ouverture-fermeture"), ["16 10:0-19:30 ?", "17 8:45-13:0 ?"])
        XCTAssertEqual(read("samedi ouverture à 14h"), ["16 8:45-14:0 ?"])
    }

    func testWrittenHoursWin() {
        XCTAssertEqual(read("vendredi 17h/fermeture (21h30)"), ["15 17:0-21:30"])
        XCTAssertEqual(read("mercredi de 14h à la fermeture 20h"), ["13 14:0-20:0"])
        XCTAssertEqual(read("samedi ouverture 8h30 jusqu'à 14h"), ["16 8:30-14:0"])
        XCTAssertEqual(read("vendredi 14h-18h fermeture caisse"), ["15 14:0-18:0"])
    }

    /// Dans la recherche aussi, et l'import reçoit les heures écrites en clair.
    func testSaidInTheSearch() {
        var facts: AppFacts = AppFacts()
        facts.shifts = known.map { ShiftFact(start: $0.start, end: $0.end) }
        let line: String = "vendredi 14h fermeture"
        guard case .slots(let slots)? = QuickWish.read(line, categories: [], facts: facts, isRunning: false, now: now, calendar: cal) else { return XCTFail("rien lu") }
        XCTAssertEqual(slots, [slot(15, 14, 0, 20, 30)])
        XCTAssertEqual(QuickWish.message(line, slots: slots, now: now, calendar: cal), "15/01/2027 14:00 - 20:30")
    }

    func testNothingIsInvented() {
        XCTAssertEqual(read("vendredi 14h-fermeture", known: []), [])
        XCTAssertEqual(read("vendredi 14h-fermeture", known: [slot(5, 14, 0, 20, 30)]), [])
    }
}
