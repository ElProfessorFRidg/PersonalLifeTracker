import XCTest
@testable import PersonalLifeTracker

/// Questions d'un mineur, d'un animateur, d'un baby-sitter ou d'un livreur. Le 6 janvier 2027 est un mercredi.
final class AskYoungTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 6, 17, 30) }

    private func ask(_ question: String, birthYear: Int? = 2010) -> AskAnswer {
        let birth: Date? = birthYear.map { makeDate(cal, $0, 5, 3, 0, 0) }
        return AskRules.answer(question, facts: AppFacts(), now: now, calendar: cal, birth: birth) { String(format: "%.2f €", $0) }
    }

    func testRulesFollowTheAge() {
        XCTAssertEqual(ask("Ma pause c'est combien ?").text, "30 minutes au moins, dès 4 h 30 de taf.")
        XCTAssertEqual(ask("Ma pause c'est combien ?", birthYear: 2000).text, "20 minutes au moins, dès 6 h de taf.")
        XCTAssertTrue(ask("Je peux bosser le dimanche ?").text.hasPrefix("Seulement dans certains métiers"))
        XCTAssertTrue(ask("Je peux bosser le dimanche ?", birthYear: 2000).text.hasPrefix("Oui, si ta boîte"))
        XCTAssertTrue(ask("Je peux bosser un jour férié ?").text.hasPrefix("Non, sauf"))
        XCTAssertTrue(ask("Je peux porter des charges lourdes ?").text.hasPrefix("20 kg"))
        XCTAssertTrue(ask("Je peux porter des charges lourdes ?", birthYear: 2000).text.hasPrefix("55 kg"))
        XCTAssertEqual(ask("Je peux servir de l'alcool ?").text, "Pas au service du bar.")
        XCTAssertEqual(ask("Je peux faire un job d'été ?").text, "Oui, dès 16 ans, avec l'accord de tes parents.")
    }

    func testParentsAndTheMoney() {
        XCTAssertEqual(ask("Mes parents doivent signer ?").text, "Oui, avant 18 ans il faut leur accord.")
        XCTAssertEqual(ask("Mes parents doivent signer ?", birthYear: 2000).text, "Non, à 18 ans tu signes seul ton contrat.")
        XCTAssertEqual(ask("Mon salaire va à mes parents ?").text, "Il est à toi, même avant 18 ans.")
        XCTAssertEqual(ask("Tout ce qu'ils me doivent").text, "Tout ce qu'on te doit est réuni dans Paie.")
    }

    /// 4,3 fois le SMIC : 53,79 €, le montant de service-public.
    func testCampIsPaidByTheDay() {
        XCTAssertEqual(ask("Je suis animateur, combien je gagne ?").text, "En colo ou en centre : au moins 53,79 € brut par jour.".replacingOccurrences(of: "79 €", with: "79\u{00A0}€"))
        XCTAssertTrue(ask("Le Cesu c'est quoi ?").text.hasPrefix("Un particulier"))
        XCTAssertTrue(ask("Je déclare à l'Urssaf quand ?").understood)
    }

    func testTheVerbOfTheJobIsWork() {
        XCTAssertEqual(WorkVerbs.plain("j'ai livré de 19h à 22h30"), "j'ai bossé de 19h à 22h30")
        XCTAssertEqual(WorkVerbs.plain("je garde Léo mercredi 14h 18h"), "je bosse mercredi 14h 18h")
        XCTAssertEqual(WorkVerbs.plain("j'ai gardé les petits de 18h à minuit"), "j'ai bossé de 18h à minuit")
        for same in ["je garde la voiture samedi de 14h à 18h", "je garde Léo mercredi", "je garde Léo mercredi 14h 18h ?", "j'ai livré 3 colis"] {
            XCTAssertEqual(WorkVerbs.plain(same), same)
        }
    }

    /// À 17 h 30, « de 19h à 22h30 » parle d'hier. « Ce soir » ne se devine pas.
    func testHoursStillAheadAreYesterdays() {
        guard case .change(let change)? = AskReading.correction("j'ai livré de 19h à 22h30", facts: AppFacts(), now: now, calendar: cal) else { return XCTFail("rien de lu") }
        XCTAssertEqual(change.action, .create(start: makeDate(cal, 2027, 1, 5, 19, 0), end: makeDate(cal, 2027, 1, 5, 22, 30), activity: .work))
        XCTAssertNil(AskReading.correction("j'ai bossé de 19h à 22h30 ce soir", facts: AppFacts(), now: now, calendar: cal))
        XCTAssertNil(AskReading.correction("j'ai bossé de 14h à 18h", facts: AppFacts(), now: now, calendar: cal))
    }

    func testSittingGoesToThePlanning() {
        guard case .slots(let slots)? = QuickWish.read("je garde Léo mercredi prochain 14h 18h", categories: [], isRunning: false, now: now, calendar: cal) else { return XCTFail("rien de noté") }
        XCTAssertEqual(slots.map { $0.start }, [makeDate(cal, 2027, 1, 13, 14, 0)])
        XCTAssertEqual(slots.first?.end, makeDate(cal, 2027, 1, 13, 18, 0))
    }
}
