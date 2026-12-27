import XCTest
@testable import PersonalLifeTracker

/// Des questions sur tes objectifs et tes contacts notés.
final class AskOwnTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 11, 0) }

    private func ask(_ line: String, goals: [ArgentGoal] = [], contacts: [CTContact] = []) -> AskAnswer {
        return AskRules.answer(line, facts: AppFacts(), now: now, calendar: cal, goals: goals, contacts: contacts, money: { "\(Int($0)) €" })
    }

    func testOneGoal() {
        let permit: ArgentGoal = ArgentGoal(name: "Permis", targetCents: 50_000, savedCents: 15_000, targetDate: makeDate(cal, 2027, 6, 1, 0, 0))
        for line in ["où en est mon objectif", "combien j'ai mis de côté", "combien il me manque pour le permis ?", "il me reste combien à mettre de côté pour mon permis"] {
            let answer: AskAnswer = ask(line, goals: [permit])
            XCTAssertEqual(answer.text, "Permis : 150 € sur 500 €. Encore 350 €.", line)
            XCTAssertEqual(answer.basis, "70 € par mois et t'y es le 1er juin.", line)
        }
        let slow: ArgentGoal = ArgentGoal(name: "Vélo", targetCents: 30_000, savedCents: 10_000, monthlyCents: 5_000)
        XCTAssertEqual(ask("j'ai assez pour le vélo ?", goals: [slow]).basis, "À 50 € par mois, c'est bon en mai 2027.")
        let done: ArgentGoal = ArgentGoal(name: "Vélo", targetCents: 30_000, savedCents: 30_000)
        XCTAssertEqual(ask("où en est mon objectif", goals: [done]).text, "Vélo : c'est bon, 300 € de côté.")
    }

    func testSeveralGoalsAreDrawn() {
        let goals: [ArgentGoal] = [ArgentGoal(name: "Permis", targetCents: 50_000, savedCents: 15_000), ArgentGoal(name: "Vélo", targetCents: 30_000, savedCents: 5_000)]
        let all: AskAnswer = ask("combien j'ai mis de côté", goals: goals)
        XCTAssertEqual(all.text, "200 € de côté, pour 2 objectifs.")
        XCTAssertEqual(all.bars.map { $0.label }, ["Permis", "Vélo"])
        XCTAssertEqual(ask("combien il me manque pour le vélo", goals: goals).text, "Vélo : 50 € sur 300 €. Encore 250 €.")
    }

    func testAPaceWithoutAnyGoal() {
        XCTAssertEqual(ask("combien par mois pour 1000€ en juin").text, "200 € par mois.")
        XCTAssertEqual(ask("je dois mettre combien par mois pour avoir 600 € d'ici juillet ?").basis, "Pour 600 € le 1er juillet.")
        XCTAssertNil(QuickWish.read("combien par mois pour 1000€ en juin", categories: [], isRunning: false, now: now, calendar: cal))
    }

    func testContacts() {
        let contacts: [CTContact] = [CTContact(name: "Karim", role: "Responsable", phone: "06 12 34 56 78"), CTContact(name: "Léa", role: "Collègue")]
        XCTAssertEqual(ask("le numéro de Karim", contacts: contacts).text, "Karim : 06 12 34 56 78")
        XCTAssertEqual(ask("appelle mon chef", contacts: contacts).phone, "0612345678")
        XCTAssertEqual(ask("qui est mon chef ?", contacts: contacts).text, "Karim : 06 12 34 56 78")
        XCTAssertEqual(ask("comment s'appelle ma manager", contacts: contacts).text, "Karim : 06 12 34 56 78")
        XCTAssertTrue(ask("le numéro de Léa", contacts: contacts).text.hasPrefix("J'ai pas son numéro"))
        XCTAssertFalse(ask("le numéro de l'inspection du travail", contacts: contacts).text.contains("Karim"))
        XCTAssertFalse(ask("mon chef me demande de rester", contacts: contacts).text.contains("Karim"))
    }

    func testTheNextPayment() {
        var data: SubscriptionsData = SubscriptionsData()
        data.items = [Subscription(id: "a", name: "Spotify", cents: 599, rhythm: .month, anchor: makeDate(cal, 2027, 1, 20, 0, 0), isTrial: false, made: now),
                      Subscription(id: "b", name: "Salle", cents: 2999, rhythm: .month, anchor: makeDate(cal, 2027, 1, 14, 0, 0), isTrial: false, made: now)]
        let text: String? = Subscriptions.answer(DonneesText.words("c'est quand mon prochain prélèvement"), data: data, now: now, calendar: cal, money: { "\($0 / 100) €" })
        XCTAssertEqual(text, "Salle, 29 €. Part demain.")
    }
}
