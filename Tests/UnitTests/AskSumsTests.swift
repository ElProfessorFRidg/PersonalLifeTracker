import XCTest
@testable import PersonalLifeTracker

/// La calculette de Demande-moi.
final class AskSumsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 18, 0) }

    private func ask(_ text: String) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 20, hourlyGross: 12)]
        facts.sessions = [5, 7, 12].map { SessionFact(activity: .work, start: makeDate(cal, 2027, 1, $0, 14, 0), end: makeDate(cal, 2027, 1, $0, 18, 0), placeID: nil) }
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 16, 14, 0), end: makeDate(cal, 2027, 1, 16, 18, 0), activity: .work),
                        ShiftFact(start: makeDate(cal, 2027, 1, 26, 9, 0), end: makeDate(cal, 2027, 1, 26, 18, 0), activity: .work)]
        return AskRules.answer(text, facts: facts, now: now, calendar: cal) { $0 == $0.rounded() ? "\(Int($0)) €" : String(format: "%.2f €", $0) }
    }

    func testHoursTimesARate() {
        XCTAssertEqual(ask("12 h à 13 euros").text, "156 € brut.")
        XCTAssertEqual(ask("Combien font 7h30 à 12,50 € ?").text, "93.75 € brut.")
        XCTAssertEqual(ask("ça fait combien 8h à 15€").basis, "8 h à 15 €, sans majoration.")
        XCTAssertNotEqual(ask("Je bosse de 12h à 13h ?").moduleID, "simulator")
    }

    func testDecimalHours() {
        XCTAssertEqual(ask("Combien font 7h30 en décimal ?").text, "7,5 h.")
        XCTAssertEqual(ask("7h45 en centièmes").text, "7,75 h.")
        XCTAssertEqual(ask("8h03 en décimal").text, "8,05 h.")
        XCTAssertEqual(ask("7,25 h en heures").text, "7 h 15.")
        XCTAssertEqual(ask("7,5 h ça fait combien ?").text, "7 h 30, environ 90 € brut.")
    }

    func testByTheMinuteAndByTheYear() {
        XCTAssertEqual(ask("Combien je gagne à la minute ?").text, "0.20 € brut.")
        XCTAssertEqual(ask("Combien je gagne par an ?").text, "Environ 12480 € brut.")
        XCTAssertNotEqual(ask("Combien j'ai gagné cette année ?").moduleID, "simulator")
    }

    func testWeeks() {
        XCTAssertEqual(ask("Combien de semaines j'ai bossé ?").text, "2 semaines.")
        XCTAssertEqual(ask("C'est quand ma prochaine grosse semaine ?").text, "Celle du lundi 25 janvier : 9 h.")
        XCTAssertNotEqual(ask("J'ai quoi la semaine prochaine ?").moduleID, "load_forecast")
        XCTAssertEqual(ask("ma journée").understood, true)
        XCTAssertNotEqual(ask("ma journée").moduleID, "rough_day")
    }
}
