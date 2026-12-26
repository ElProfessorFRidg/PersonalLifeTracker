import XCTest
@testable import PersonalLifeTracker

/// Les SMS d'une agence ou d'un resto, reçus le mercredi 13 janvier 2027.
final class AgencyMessageTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func read(_ text: String) -> [String] {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        let result: PlanningMessageParser.Result = PlanningMessageParser.read(text, week: now, calendar: cal, now: now, guessesWeek: true, names: ["Léa"])
        return result.entries.map { (entry: PlanningMessageParser.Entry) -> String in
            let hours: [String] = entry.ranges.map { "\(Double($0.startMinutes) / 60)-\(Double($0.endMinutes) / 60)" }
            return "\(cal.component(.day, from: entry.day)) " + hours.joined(separator: " ")
        } + result.cancelled.map { "\(cal.component(.day, from: $0)) repos" }
    }

    func testAMissionWithItsAddress() {
        XCTAssertEqual(read("Bonjour, mission confirmée du 18/01 au 22/01 de 13h à 20h chez Logistock, 12 rue des Lilas. Tenue de sécurité obligatoire."),
                       ["18 13.0-20.0", "19 13.0-20.0", "20 13.0-20.0", "21 13.0-20.0", "22 13.0-20.0"])
        XCTAssertEqual(read("Vacation du 19/01/2027 : 21h00 - 06h00, site Gare"), ["19 21.0-30.0"])
    }

    func testAMeetingHourIsNotAShift() {
        XCTAssertEqual(read("RDV lundi 18 à 7h45 à l'accueil, prise de poste 8h fin 16h"), ["18 8.0-16.0"])
        XCTAssertEqual(read("samedi 22 à 6h"), ["16 22.0-30.0"], "Une nuit reste une nuit")
    }

    func testDaysInAList() {
        XCTAssertEqual(read("le 20, 21 et 22 de 9 à 17"), ["20 9.0-17.0", "21 9.0-17.0", "22 9.0-17.0"])
        XCTAssertEqual(read("Horaires : 18/01 08:00-16:00 ; 19/01 08:00-16:00 ; 20/01 repos"), ["18 8.0-16.0", "19 8.0-16.0", "20 repos"])
        XCTAssertEqual(read("Poste du matin toute la semaine prochaine (6h-14h)").count, 5)
    }

    func testHoursBeforeTheirDayAfterARest() {
        XCTAssertEqual(read("tu es off jeudi, et tu fais 12h-20h vendredi à la place"), ["15 12.0-20.0", "14 repos"])
        XCTAssertEqual(read("off jeudi, 12h-20h vendredi, 10h-14h samedi"), ["15 12.0-20.0", "16 10.0-14.0", "14 repos"])
        XCTAssertEqual(read("Merci de venir samedi pour 9h, tu repars à 17h"), ["16 9.0-17.0"])
        XCTAssertEqual(read("Semaine du 18 au 24 janvier : Lu 06:00-13:30 Ma 06:00-13:30 Me RH Je 13:30-21:00 Ve 13:30-21:00 Sa RH Di RH"),
                       ["18 6.0-13.5", "19 6.0-13.5", "21 13.5-21.0", "22 13.5-21.0", "20 repos", "23 repos", "24 repos"])
    }

    func testANameAfterASentenceIsStillAName() {
        XCTAssertEqual(read("Léa samedi 9h-13h. Tom 14h-18h").first, "16 9.0-13.0")
    }
}
