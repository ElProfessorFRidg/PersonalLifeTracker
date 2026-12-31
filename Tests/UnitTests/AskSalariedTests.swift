import XCTest
@testable import PersonalLifeTracker

/// Les questions d'un salarié à temps plein, et celles d'un parent.
final class AskSalariedTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 6, 17, 30) }

    private func facts(weekly: Double = 35, studies: Bool = false) -> AppFacts {
        var facts: AppFacts = AppFacts()
        let shop: PlaceFact = PlaceFact(id: UUID(), name: "Boutique", type: .taf, latitude: 48, longitude: 2)
        facts.places = [shop] + (studies ? [PlaceFact(id: UUID(), name: "Fac", type: .cours, latitude: 48.1, longitude: 2)] : [])
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2023, 3, 1, 0, 0), weeklyHours: weekly, hourlyGross: 13.2, placeIDs: [shop.id])]
        return facts
    }

    private func ask(_ question: String, _ facts: AppFacts, birth: Date? = nil) -> AskAnswer {
        return AskRules.answer(question, facts: facts, now: now, calendar: calendar, birth: birth) { (amount: Double) -> String in "\(amount) €" }
    }

    /// Le seuil des étudiants ne concerne pas un temps plein qui n'étudie pas.
    func testTaxForAFullTimeEmployee() {
        for question in ["impôts", "je suis imposable ?", "je vais payer des impôts ?"] {
            XCTAssertEqual(ask(question, facts()).text, "Ça se calcule sur ton année entière et ton foyer.", question)
            XCTAssertEqual(ask(question, facts(weekly: 12, studies: true)).moduleID, "tax_threshold", question)
        }
        XCTAssertEqual(ask("impôts", facts(studies: true), birth: makeDate(calendar, 1990, 5, 1, 0, 0)).source?.title, "impots.gouv.fr")
        XCTAssertEqual(ask("impôts", facts(studies: true), birth: makeDate(calendar, 2006, 5, 1, 0, 0)).moduleID, "tax_threshold")
        XCTAssertNotEqual(ask("prélèvement à la source", facts()).source?.title, "impots.gouv.fr")
    }

    func testParentsAndFamily() {
        for (question, start) in [("congé paternité", "25 jours"), ("congé maternité combien de temps", "16 semaines"), ("enfant malade", "3 jours par an"), ("ma fille est malade", "3 jours par an"),
                                  ("mariage jour de congé", "4 jours"), ("jour de congé pour le mariage de ma fille", "Un jour"), ("je me marie", "Félicitations")] {
            let answer: AskAnswer = ask(question, facts())
            XCTAssertTrue(answer.text.hasPrefix(start), "\(question) : \(answer.text)")
            XCTAssertTrue(answer.basis?.contains("À vérifier") == true && answer.source != nil, question)
        }
        XCTAssertFalse(ask("je suis malade", facts()).text.hasPrefix("3 jours par an"))
        XCTAssertTrue(ask("je suis enceinte", facts()).text.hasPrefix("Rien ne t'oblige"))
    }

    func testWorkQuestions() {
        for (question, start) in [("je suis augmenté quand", "Payé au SMIC"), ("prime d'ancienneté", "Pas obligatoire"), ("participation intéressement", "La participation est obligatoire"), ("entretien annuel", "Un entretien sur ton parcours"),
                                  ("clause de non concurrence", "Elle ne vaut que"), ("convention collective c'est laquelle", "Son numéro est sur ta fiche"), ("ma boîte ferme", "Garde tes heures"),
                                  ("changement de planning délai", "7 jours avant"), ("on me force à venir", "Des heures sup")] {
            let answer: AskAnswer = ask(question, facts())
            XCTAssertTrue(answer.understood && answer.text.hasPrefix(start), "\(question) : \(answer.text)")
        }
        XCTAssertTrue(ask("on me force à venir", facts(weekly: 12)).text.hasPrefix("Prévenu moins de 3 jours"))
        XCTAssertTrue(ask("changement de planning délai", facts(weekly: 12)).text.hasPrefix("7 jours ouvrés"))
        XCTAssertEqual(ask("mon ancienneté", facts()).moduleID, "employment")
    }
}
