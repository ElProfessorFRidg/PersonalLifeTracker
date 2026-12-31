import XCTest
@testable import PersonalLifeTracker

/// Quand ça coince au taf : ce que « Demande-moi » répond, et ce qu'il laisse aux autres réponses.
final class AskTroubleTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2026, 12, 26, 12, 0) }

    private func ask(_ question: String, _ kind: ContractKind = .cdi, since month: Int = 9) -> AskAnswer {
        let one: ContractFact = ContractFact(kind: kind, start: makeDate(cal, 2026, month, 1, 0, 0), weeklyHours: 13)
        return AskRules.answer(question, facts: AppFacts(contracts: [one]), now: now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testHurtAtWorkOrOnTheWay() {
        XCTAssertEqual(ask("je me suis coupé au taf").message, .accident)
        XCTAssertTrue(ask("j'ai glissé en allant au taf").text.contains("le trajet compte"))
        XCTAssertFalse(ask("mon taf tombe pendant mon exam").text.contains("Soigne-toi"))
        XCTAssertFalse(ask("mon téléphone est tombé au taf en panne").text.contains("Soigne-toi"))
    }

    func testMoneyAndPapers() {
        XCTAssertTrue(ask("mon patron me paye en liquide").text.contains("1500 €"))
        XCTAssertTrue(ask("j'ai signé mon contrat mais on m'a rien donné", .cdd).text.contains("2 jours ouvrables"))
        XCTAssertTrue(ask("j'ai signé mais on m'a rien donné").text.contains("7 jours"))
        XCTAssertTrue(ask("je dois laver ma tenue moi-même").text.contains("lavage"))
        XCTAssertTrue(ask("on me fait venir 15 min avant sans payer").text.contains("c'est payé"))
        XCTAssertEqual(ask("on m'a pas donné mon solde").message, .pay)
        XCTAssertTrue(ask("le temps d'habillage est payé").text.contains("te changes sur place"))
    }

    /// L'indemnité de licenciement dépend de l'ancienneté et du contrat.
    func testSeverance() {
        XCTAssertEqual(ask("je touche quoi si on me licencie").basis, "T'y es depuis 3 mois. À vérifier")
        XCTAssertTrue(ask("je touche quoi si on me licencie", since: 1).text.contains("quart de mois"))
        XCTAssertTrue(ask("je touche quoi si on me licencie", .cdd).text.contains("dernière paie"))
        XCTAssertTrue(ask("faute grave ça veut dire quoi").text.contains("un jour de plus"))
        XCTAssertTrue(ask("abandon de poste").text.contains("15 jours"))
        XCTAssertFalse(ask("abandon de poste", .cdd).text.contains("démission"), "La présomption ne vaut pas pour un CDD")
    }

    func testNoticeAndResigning() {
        XCTAssertTrue(ask("combien de temps de préavis").text.contains("convention"))
        XCTAssertTrue(ask("je veux partir plus tôt que mon préavis").text.contains("pas payés"))
        XCTAssertTrue(ask("je peux démissionner par sms").text.contains("Ça compte"))
        XCTAssertNil(Todos.typed("je dois laver ma tenue moi-même", now: now, calendar: cal))
        XCTAssertNil(Todos.typed("je dois déclarer mon job aux impôts", now: now, calendar: cal))
        XCTAssertNotNil(Todos.typed("je dois laver ma tenue demain", now: now, calendar: cal))
    }

    func testHoursGoToTheReadyMessage() {
        for question in ["envoie mes heures à mon patron", "écris mes heures du mois avec les horaires", "partage mes heures de la semaine"] {
            XCTAssertEqual(ask(question).moduleID, "share_summary", question)
        }
        XCTAssertEqual(ask("je veux travailler que le week-end").moduleID, "availability")
        XCTAssertEqual(ask("je veux passer à temps plein").message, .moreHours)
    }
}
