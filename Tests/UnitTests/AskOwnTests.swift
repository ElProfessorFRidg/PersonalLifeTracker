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

    func testRulesSaidAnotherWay() {
        XCTAssertEqual(ask("je peux bosser 12h ?").text, "Non, 10 h par jour au plus.")
        XCTAssertEqual(ask("c'est légal de bosser 9h").text, "Oui, la limite est à 10 h par jour.")
        XCTAssertEqual(ask("pause obligatoire après 6h").text, "20 minutes au moins, dès 6 h de taf.")
        XCTAssertEqual(ask("prouve mes heures").moduleID, "proof_pack")
        XCTAssertEqual(ask("où est mon contrat").page, .employment)
        XCTAssertEqual(ask("combien de congés j'ai gagné").moduleID, "leave")
    }

    func testRevisingOnTheAskedDay() {
        XCTAssertTrue(ask("quand réviser demain ?").text.hasPrefix("Demain, de "), ask("quand réviser demain ?").text)
        XCTAssertTrue(ask("j'ai le temps de réviser samedi").text.hasPrefix("Samedi 16 janvier, de "), ask("j'ai le temps de réviser samedi").text)
    }

    func testANoteForADayIsAReminder() {
        guard case .todo(let todo)? = QuickWish.read("mets une note samedi : prendre la clé", categories: [], isRunning: false, now: now, calendar: cal) else { return XCTFail("un rappel") }
        XCTAssertEqual(todo.text, "Prendre la clé")
        XCTAssertEqual(todo.day, makeDate(cal, 2027, 1, 16, 0, 0))
    }

    func testHoursOnADayAreCountedInMoney() {
        var facts: AppFacts = AppFacts()
        let job: UUID = UUID()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(cal, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 12, trialEnd: nil, employerID: job, employerName: "Supérette", placeIDs: [])]
        for line in ["si je fais 5h samedi ça fait combien", "combien pour 5h dimanche", "5h samedi ça fait combien"] {
            XCTAssertEqual(AskReading.read(line, facts: facts, categories: [], subjects: [], noted: NotedThings(), now: now, calendar: cal), .question, line)
            let answer: AskAnswer = AskRules.answer(line, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" })
            XCTAssertTrue(answer.text.hasPrefix("5 h, environ 60 €"), "\(line) : \(answer.text)")
        }
    }

    func testWhatIsMissing() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 9, 14, 0), end: makeDate(cal, 2027, 1, 9, 18, 0), activity: .work), ShiftFact(start: makeDate(cal, 2027, 1, 16, 14, 0), end: makeDate(cal, 2027, 1, 16, 18, 0), activity: .work)]
        func answer() -> AskAnswer { return AskRules.answer("Qu'est-ce que j'ai oublié de noter ?", facts: facts, now: now, calendar: cal, money: { "\($0)" }) }
        XCTAssertEqual(answer().text, "Samedi 9 janvier : prévu au planning, aucune session.")
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 9, 14, 5), end: makeDate(cal, 2027, 1, 9, 18, 0))]
        XCTAssertEqual(answer().text, "Rien, tout est noté depuis deux semaines.")
    }

    func testMonthHours() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(cal, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 12, trialEnd: nil, employerID: UUID(), employerName: "Supérette", placeIDs: [])]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 9, 10, 0), end: makeDate(cal, 2027, 1, 9, 20, 0))]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 16, 14, 0), end: makeDate(cal, 2027, 1, 16, 18, 0), activity: .work)]
        func answer(_ line: String) -> AskAnswer { return AskRules.answer(line, facts: facts, now: now, calendar: cal, money: { "\($0)" }) }
        XCTAssertEqual(answer("j'aurai fait combien d'heures fin janvier").text, "14 h en janvier 2027.")
        XCTAssertEqual(answer("j'aurai fait combien d'heures fin janvier").basis, "10 h faites, 4 h prévues.")
        XCTAssertEqual(answer("combien d'heures il me manque ce mois").text, "38 h pas encore au planning ce mois-ci.")
    }

    func testRightsKeepTheirSource() {
        for (line, text, sheet) in [("j'ai 17 ans je peux finir à minuit", "Non, pas entre 22 h et 6 h.", "F1688"),
                                    ("j'ai 17 ans j'ai le droit de fermer", "Oui, si t'as fini avant 22 h.", "F1688"),
                                    ("j'ai droit à quoi si je bosse la nuit", "Du repos en plus, et souvent une majoration selon ta convention.", "F2212"),
                                    ("le trajet entre deux magasins est payé ?", "Oui. Aller d'un lieu de taf à l'autre, c'est du temps de taf.", "F20712"),
                                    ("mon trajet est payé ?", "Non, venir au taf ne compte pas comme du taf.", "F20712"),
                                    ("je suis payé si je suis en retard", "Pas les minutes ratées. Mais on peut pas te retirer plus que ça.", "F2234"),
                                    ("quand je dois poser mes congés", "Souvent avant le 31 mai. Ta boîte peut fixer une autre date.", "F2258")] {
            let answer: AskAnswer = ask(line)
            XCTAssertEqual(answer.text, text, line)
            XCTAssertEqual(answer.source?.url.hasSuffix(sheet), true, line)
            XCTAssertEqual(answer.basis?.contains("À vérifier"), true, line)
        }
    }
}
