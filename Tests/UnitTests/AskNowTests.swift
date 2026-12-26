import XCTest
@testable import PersonalLifeTracker

/// Mercredi 13 janvier 2027, 18:30 : service de 17:00 à 21:00 que rien n'a pointé, à 12 € de l'heure.
final class AskNowTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func ask(_ question: String, hour: Int = 18, minute: Int = 30) -> String {
        var facts: AppFacts = AppFacts()
        facts.shifts = [
            ShiftFact(start: makeDate(calendar, 2027, 1, 13, 17, 0), end: makeDate(calendar, 2027, 1, 13, 21, 0), activity: .work),
            ShiftFact(start: makeDate(calendar, 2027, 1, 16, 14, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0), activity: .work)
        ]
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 11, 1, 0, 0), weeklyHours: 10, hourlyGross: 12)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 9, 14, 0), end: makeDate(calendar, 2027, 1, 9, 18, 0))]
        let now: Date = makeDate(calendar, 2027, 1, 13, hour, minute)
        return AskRules.answer(question, facts: facts, now: now, calendar: calendar) { (value: Double) -> String in "\(Int(value.rounded())) €" }.text
    }

    func testDuringAnUnclockedShift() {
        for question in ["je commence à quelle heure", "je suis au taf là", "je bosse quand"] {
            XCTAssertEqual(ask(question), "T'es dessus : 17:00 à 21:00.", question)
        }
        XCTAssertEqual(ask("je pars dans combien de temps"), "Dans 2 h 30, à 21:00.")
        XCTAssertEqual(ask("j'ai bossé combien aujourd'hui"), "1 h 30 depuis 17:00.")
        XCTAssertEqual(ask("j'ai gagné combien aujourd'hui"), "Environ 18 € brut depuis 17:00.")
    }

    /// Avant ou après, et pour un autre jour, les réponses d'avant.
    func testOtherMomentsAreUntouched() {
        XCTAssertTrue(ask("je bosse quand", hour: 12).contains("mercredi 13 janvier"))
        XCTAssertTrue(ask("je commence à quelle heure samedi").contains("14:00"))
        XCTAssertTrue(ask("c'est quand le prochain").contains("16 janvier"))
    }

    func testTonightsPay() {
        XCTAssertEqual(ask("combien je gagne ce soir", hour: 12), "Environ 48 € brut ce soir, pour 4 h.")
        XCTAssertEqual(ask("combien je vais gagner aujourd'hui", hour: 12), "Environ 48 € brut aujourd'hui, pour 4 h.")
        XCTAssertEqual(ask("combien je gagne ce matin", hour: 8), "Rien de prévu en taf ce matin.")
    }

    func testWhenIsTheBreak() {
        XCTAssertTrue(ask("c'est quand ma pause").contains("6 h de suite"))
    }
}
