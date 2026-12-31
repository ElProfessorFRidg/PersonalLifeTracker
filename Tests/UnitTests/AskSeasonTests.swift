import XCTest
@testable import PersonalLifeTracker

/// CDD, saison, paie qui n'arrive pas.
final class AskSeasonTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func ask(_ question: String, _ kind: ContractKind = .saisonnier, hours: Double = 35) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(kind: kind, start: makeDate(calendar, 2026, 12, 19, 0, 0), end: kind == .cdi ? nil : makeDate(calendar, 2027, 2, 28, 0, 0), weeklyHours: hours, hourlyGross: 12)]
        return AskRules.answer(question, facts: facts, now: makeDate(calendar, 2027, 1, 13, 18, 0), calendar: calendar) { (value: Double) -> String in "\(Int(value.rounded())) €" }
    }

    func testTheSeason() {
        XCTAssertTrue(ask("Prime de précarité").text.hasPrefix("Non, pas en saisonnier"))
        XCTAssertTrue(ask("Je touche quoi à la fin de ma saison ?").text.hasPrefix("Ta dernière paie et tes congés"))
        XCTAssertTrue(ask("Il doit me reprendre l'an prochain ?").text.hasPrefix("Seulement si"))
        XCTAssertTrue(ask("Je suis logé par mon patron, il peut me faire payer ?").text.hasPrefix("Il peut te le compter"))
        XCTAssertTrue(ask("Période d'essai de combien ?").text.hasPrefix("Un jour par semaine"))
        XCTAssertTrue(ask("Je peux partir avant la fin de mon CDD ?").text.contains("CDI"))
        XCTAssertFalse(ask("Je peux partir avant la fin de mon service ?", .cdi).text.contains("un CDD va au bout"))
    }

    func testThePayThatDoesNotCome() {
        for text in ["J'ai pas eu ma paie", "Mon chèque n'est pas arrivé", "Toujours pas reçu mon virement"] {
            XCTAssertEqual(ask(text, .cdi).message, .pay, text)
        }
        XCTAssertTrue(ask("Combien de temps j'ai pour réclamer des heures ?", .cdi).text.hasPrefix("3 ans"))
        XCTAssertTrue(ask("J'ai été payé au black", .cdi).text.hasPrefix("C'est interdit"))
        XCTAssertTrue(ask("Mon jour de repos a été changé la veille", .cdi).text.contains("7 jours"))
        XCTAssertEqual(ask("Je veux changer mon jour de repos", .cdi).message, .dayOff)
    }

    /// 45 h pour 35 : huit heures à 25 %, deux à 50 %. 20 h pour 15 : 1,5 h à 10 %, le reste à 25 %.
    func testABigWeekIsPaidMore() throws {
        XCTAssertEqual(try XCTUnwrap(AskSeason.extra(done: 45, contract: 35, rate: 10)).euros, 130, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(AskSeason.extra(done: 20, contract: 15, rate: 10)).euros, 16.5 + 43.75, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(AskSeason.extra(done: 45, contract: 39, rate: 10)).euros, 50 + 30, accuracy: 0.001)
        XCTAssertNil(AskSeason.extra(done: 30, contract: 35, rate: 10))
        XCTAssertEqual(ask("J'ai fait 45h cette semaine, combien je suis payé en plus ?").text, "10 h au-dessus de ton contrat, environ 156 € brut.")
    }
}
