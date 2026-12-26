import XCTest
@testable import PersonalLifeTracker

/// Le planning rangé par créneau, le SMS de l'intérim, la légende sur une ligne. Mercredi 13 janvier 2027.
final class PlanningBySlotTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func read(_ text: String, names: [String] = []) -> PlanningMessageParser.Result {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let week: Date = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        return PlanningMessageParser.read(text, week: week, calendar: calendar, now: now, guessesWeek: true, names: names)
    }

    private func days(_ result: PlanningMessageParser.Result) -> [String] {
        return result.entries.sorted { $0.day < $1.day }.map { (entry: PlanningMessageParser.Entry) -> String in
            "\(calendar.component(.day, from: entry.day)) " + entry.ranges.map { "\($0.startMinutes / 60)-\($0.endMinutes / 60)" }.joined(separator: " ")
        }
    }

    private let team: String = "Vendredi 15\n- ouverture (9h-15h) : Léa, Tom\n- fermeture (15h-22h) : Aubin, Karim\nSamedi 16\n- ouverture (9h-15h) : Aubin, Tom\n- fermeture (15h-22h) : Léa, Karim"

    func testEachOneFindsTheirSlots() {
        XCTAssertEqual(days(read(team, names: ["Aubin"])), ["15 15-22", "16 9-15"])
        XCTAssertEqual(days(read(team, names: ["Léa"])), ["15 9-15", "16 15-22"])
        XCTAssertTrue(read(team, names: ["Aubin"]).skippedLines.isEmpty)
    }

    func testAJobIsNotSomeone() {
        XCTAssertEqual(days(read("Lundi 18\n9h-15h : Caisse\nMardi 19\n9h-15h : Rayon", names: ["Aubin"])), ["18 9-15", "19 9-15"])
        XCTAssertEqual(PlanningBySlot.byPerson("Lundi 18\n9h-15h : Caisse"), "Lundi 18\n9h-15h : Caisse")
    }

    func testStartAndEndOnTwoLines() {
        XCTAssertEqual(days(read("Shift confirmé\nDate : 16/01/2027\nHeure de début : 18:00\nHeure de fin : 23:00\nLieu : Entrepôt B")), ["16 18-23"])
        XCTAssertEqual(days(read("Date : 16/01/2027\nPrise de poste : 6h\nFin de poste : 14h")), ["16 6-14"])
    }

    func testALetterAndItsDate() {
        XCTAssertEqual(days(read("L 18 6h-13h\nM 19 6h-13h\nM 20 13h-20h")), ["18 6-13", "19 6-13", "20 13-20"])
        XCTAssertEqual(days(read("L18 6h-13h\nM20 13h-20h")), ["18 6-13", "20 13-20"])
    }

    func testAWordLegend() {
        XCTAssertEqual(days(read("Mon planning\nL 18 : matin\nM 19 : matin\nM 20 : soir\n(matin = 6h-13h, soir = 13h-20h)")), ["18 6-13", "19 6-13", "20 13-20"])
    }

    func testTheSameHoursOnADatedDay() {
        XCTAssertEqual(days(read("Présence le samedi 16 janvier de 7h à 14h ainsi que le dimanche 17 janvier aux mêmes horaires")), ["16 7-14", "17 7-14"])
    }

    /// Le 23 tombe un samedi : c'est la date. Le 18 n'en est pas un : c'est l'heure.
    func testADateThenAnHour() {
        XCTAssertEqual(days(read("samedi 23 à 7h-12h")), ["23 7-12"])
        XCTAssertEqual(days(read("sam. 23 à 7h-12h")), ["23 7-12"])
        XCTAssertEqual(days(read("dimanche 24 à 6h, 5h de taf")), ["24 6-11"])
        XCTAssertEqual(days(read("samedi 18 à 22h")), ["16 18-22"])
        XCTAssertTrue(read("samedi 23 à 7h").entries.isEmpty)
    }

    func testARestDayThenAWorkDay() {
        let moved: PlanningMessageParser.Result = read("je te mets de repos dimanche et tu viens lundi 9h-17h à la place")
        XCTAssertEqual(days(moved), ["18 9-17"])
        XCTAssertEqual(moved.cancelled.map { calendar.component(.day, from: $0) }, [17])
        XCTAssertEqual(read("repos dimanche et lundi").cancelled.count, 2)
    }

    func testOtherRosterShapes() {
        let shapes: [String] = ["VENDREDI 15\n9H-15H : LÉA, AUBIN\n15H-22H : KARIM, TOM", "Vendredi 15\n9h-15h\nLéa\nAubin\n15h-22h\nKarim\nTom",
                                "*Vendredi 15/01*\n☀️ 9h-15h ➡️ Léa + Aubin\n🌙 15h-22h ➡️ Karim + Tom", "Vendredi 15\nMatin : 9h-15h\n- Léa\n- Aubin\nSoir : 15h-22h\n- Tom"]
        for text in shapes { XCTAssertEqual(days(read(text, names: ["Aubin"])), ["15 9-15"], text) }
        XCTAssertEqual(days(read("Vendredi 15 janvier 2027\nMatin 9h-13h : Léa et Aubin\nAprem 13h-19h : Tom\nSoir 19h-23h : Tom et Aubin", names: ["Aubin"])), ["15 9-13 19-23"])
        XCTAssertEqual(days(read("Vendredi 15\n9h-15h\nCaisse\nSamedi 16\n14h-18h\nRayon", names: ["Aubin"])), ["15 9-15", "16 14-18"])
        XCTAssertEqual(days(read("Vendredi 15\n9h-15h : CAISSE, RAYON", names: ["Aubin"])), ["15 9-15"])
    }
}
