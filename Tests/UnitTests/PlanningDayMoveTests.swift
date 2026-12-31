import XCTest
@testable import PersonalLifeTracker

/// Mercredi 13 janvier 2027, 11 h. Déjà notés : jeudi 9h-13h, vendredi 17h-21h, samedi 10h-18h.
final class PlanningDayMoveTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func read(_ text: String) -> String {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        let known: [DateInterval] = [(14, 9, 4), (15, 17, 4), (16, 10, 8)].map { (day: Int, hour: Int, length: Int) -> DateInterval in
            DateInterval(start: makeDate(calendar, 2027, 1, day, hour, 0), duration: Double(length) * 3600)
        }
        let found: PlanningMessageParser.Result = PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true, known: known)
        let added: [String] = found.entries.map { (entry: PlanningMessageParser.Entry) -> String in
            "\(calendar.component(.day, from: entry.day)) " + entry.ranges.map { "\($0.startMinutes)-\($0.endMinutes)" }.joined(separator: " ")
        }
        return (added + found.cancelled.map { "sans \(calendar.component(.day, from: $0))" }).joined(separator: ", ")
    }

    func testAShiftChangesDay() {
        for text in ["Finalement tu viens pas vendredi, viens dimanche à la place mêmes horaires", "Tu viens dimanche au lieu de vendredi", "Vendredi devient dimanche",
                     "Vendredi annulé, tu viens dimanche à la place", "Tu peux échanger ton vendredi avec dimanche ?"] {
            XCTAssertEqual(read(text), "17 1020-1260, sans 15", text)
        }
        XCTAssertEqual(read("Ton samedi passe à dimanche"), "17 600-1080, sans 16")
    }

    /// Un jour déjà pris, une question, trois jours : rien n'est deviné.
    func testNothingIsMovedWithoutAClearSentence() {
        for text in ["Vendredi devient samedi", "Tu préfères bosser dimanche ou vendredi ?", "Vendredi ou samedi au lieu de dimanche ?"] {
            XCTAssertEqual(read(text), "", text)
        }
    }

    func testTheRestOfTheMessageIsStillRead() {
        XCTAssertEqual(read("Vendredi devient dimanche\nLundi 9h-13h"), "18 540-780, 17 1020-1260, sans 15")
    }

    func testAWholeShiftSlides() {
        XCTAssertEqual(read("On décale ton service de samedi d'une heure"), "16 660-1140")
        XCTAssertEqual(read("on avance samedi de 30 min"), "16 570-1050")
        XCTAssertEqual(read("Je décale samedi de 10h à 12h"), "16 720-1200")
        XCTAssertEqual(read("Je décale samedi de 14h à 18h"), "16 840-1080")
    }

    func testOneEndMoves() {
        XCTAssertEqual(read("tu commences 1/2h plus tôt demain"), "14 510-780")
        XCTAssertEqual(read("Rajoute 1h samedi"), "16 600-1140")
        XCTAssertEqual(read("Enlève 1h samedi"), "16 600-1020")
        XCTAssertEqual(read("Viens 15 min avant samedi pour la compta"), "16 585-1080")
    }

    func testRemovedDaysAndExpectedHours() {
        XCTAssertEqual(read("On garde vendredi mais on enlève samedi"), "sans 16")
        XCTAssertEqual(read("Bonsoir, lundi vous êtes attendu à 7h45 au dépôt, fin de mission 15h"), "18 465-900")
    }

    func testSomeoneTakesTheDay() {
        XCTAssertEqual(read("Tom te remplace samedi"), "sans 16")
        XCTAssertEqual(read("Prends ton samedi, y a personne"), "sans 16")
        XCTAssertEqual(read("Tom te remplace samedi 14h-18h et toi tu fais dimanche 10h-14h"), "17 600-840, sans 16")
        XCTAssertEqual(read("En plus de samedi, tu peux faire dimanche 10h-14h ?"), "17 600-840")
        XCTAssertEqual(read("Vendredi c'est toi qui fermes à 23h"), "15 1020-1380")
        XCTAssertEqual(read("Prends ton service samedi à 9h"), "16 540-1080")
    }
}
