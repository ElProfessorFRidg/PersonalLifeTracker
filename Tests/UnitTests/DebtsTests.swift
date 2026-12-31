import XCTest
@testable import PersonalLifeTracker

/// Ce qu'on te doit, ce que tu dois : lu dans une phrase, rendu, relancé.
final class DebtsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 11, 18, 0) }
    private func money(_ cents: Int) -> String { return cents % 100 == 0 ? "\(cents / 100) €" : String(format: "%d,%02d €", cents / 100, cents % 100) }

    private func said(_ line: String, _ data: DebtsData = DebtsData(), isHome: Bool = false) -> String? {
        return Debts.read(line, in: data, isHome: isHome, now: now).map { Debts.title($0, money: money) + " | " + Debts.detail($0, in: data, money: money) }
    }

    func testReadsWhoOwesWhat() {
        XCTAssertEqual(said("Paul me doit 15 €"), "Paul te doit 15 € | Noter")
        XCTAssertEqual(said("paul me doit 15€ pour le resto"), "Paul te doit 15 € | Resto")
        XCTAssertEqual(said("Paul me doit encore 8€50 du ciné d'hier"), "Paul te doit 8,50 € | Ciné d'hier")
        XCTAssertEqual(said("mon frère me doit 20 balles"), "Mon frère te doit 20 € | Noter")
        XCTAssertEqual(said("J'ai prêté 20 à Léa"), "Léa te doit 20 € | Noter")
        XCTAssertEqual(said("j'ai prêté à léa 20 euros pour l'essence"), "Léa te doit 20 € | Essence")
        XCTAssertEqual(said("j'ai avancé 30 pour Paul"), "Paul te doit 30 € | Noter")
        XCTAssertEqual(said("Je dois 10 à Tom"), "Tu dois 10 € à Tom | Noter")
        XCTAssertEqual(said("je dois 12,50 € à ma mère pour les courses"), "Tu dois 12,50 € à ma mère | Courses")
        XCTAssertEqual(said("je dois 40 au patron"), "Tu dois 40 € au patron | Noter")
        XCTAssertEqual(said("Tom m'a avancé 25 € pour le train"), "Tu dois 25 € à Tom | Train")
        XCTAssertEqual(said("Paul et Léa me doivent 30 € pour la pizza"), "Paul et Léa te doivent 15 € chacun | Pizza")
        XCTAssertEqual(said("Paul, Léa et Tom me doivent 5 € chacun"), "Paul, Léa et Tom te doivent 5 € chacun | Noter")
        XCTAssertEqual(said("pizza 45 € à partager avec Paul et Léa"), "Paul et Léa te doivent 15 € chacun | Pizza")
    }

    func testReadsEverydayTurns() {
        XCTAssertEqual(said("Tom doit me rendre 20"), "Tom te doit 20 € | Noter")
        XCTAssertEqual(said("je dois rendre 20 € à Tom"), "Tu dois 20 € à Tom | Noter")
        XCTAssertEqual(said("j'ai prêté 5 euros à Hugo hier"), "Hugo te doit 5 € | Noter")
        XCTAssertEqual(said("Tom me doit 20 depuis lundi"), "Tom te doit 20 € | Noter")
        XCTAssertEqual(said("Tom me doit 1 200 €"), "Tom te doit 1200 € | Noter")
        XCTAssertEqual(said("Je dois 60 € de loyer à Marie"), "Tu dois 60 € à Marie | Loyer")
        XCTAssertEqual(said("Paul m'a filé 10"), "Tu dois 10 € à Paul | Noter")
        let data: DebtsData = DebtsData(items: [Debt(who: "Paul", cents: 1500, date: now)])
        XCTAssertEqual(said("Paul me doit plus rien", data), "Paul t'a remboursé | 15 €, tout est réglé")
        XCTAssertEqual(said("Paul m'a tout remboursé", data), "Paul t'a remboursé | 15 €, tout est réglé")
        for line in ["j'ai passé 10 jours à Paris", "passe 10 minutes à la banque", "je dois rendre 2 livres à la bibli", "avance le dentiste de 30 min", "j'ai passé mon permis"] { XCTAssertNil(said(line, data), line) }
    }

    /// L'écran comprend plus court. Ailleurs, il faut le dire.
    func testShortLinesOnlyAtHome() {
        XCTAssertEqual(said("Paul 15 resto", isHome: true), "Paul te doit 15 € | Resto")
        XCTAssertEqual(said("resto 45 avec Paul et Léa", isHome: true), "Paul et Léa te doivent 15 € chacun | Resto")
        XCTAssertNil(said("Paul 15 resto"))
        XCTAssertNil(said("resto 45 avec Paul et Léa"))
        XCTAssertEqual(said("resto 13 avec Léa elle me doit la moitié"), "Léa te doit 6,50 € | Resto")
        XCTAssertEqual(said("ciné 20 € avec ma sœur, elle me doit la moitié"), "Ma sœur te doit 10 € | Ciné")
        XCTAssertEqual(said("pizza 24 moitié moitié avec la coloc"), "La coloc te doit 12 € | Pizza")
        XCTAssertEqual(said("courses 40 avec Tom je lui dois la moitié"), "Tu dois 20 € à Tom | Courses")
    }

    func testLeavesTheRestAlone() {
        for line in ["Je dois 4h à Paul", "je dois bosser 10 heures", "je dois rendre 2 livres", "J'ai avancé 30 pour l'essence", "j'ai prêté mon livre à Paul", "on me doit 15", "Paul me remplace samedi", "maths 14, anglais 12",
                     "repas 12,50", "samedi 14h 18h", "Paul me doit combien ?", "Paul me doit 2h", "j'ai rendu les clés", "je dois aller à la banque à 15h", "Paul m'a remboursé", "je dois 10", "Dentiste mardi 15h"] {
            XCTAssertNil(said(line), line)
        }
    }

    func testPaysBack() {
        let cal: Calendar = calendar
        func ago(_ days: Int) -> Date { return cal.date(byAdding: .day, value: -days, to: now) ?? now }
        var data: DebtsData = DebtsData(items: [Debt(who: "Paul", cents: 1500, why: "Resto", date: ago(23)), Debt(who: "Tom", cents: -1000, date: ago(2)), Debt(who: "Paul", cents: 500, why: "Ciné", date: ago(3))])
        XCTAssertEqual(Debts.people(data).map { $0.cents }, [2000, -1000])
        XCTAssertEqual(Debts.balance(Debts.people(data)), 1000)
        XCTAssertEqual(said("Paul m'a remboursé", data), "Paul t'a remboursé | 20 €, tout est réglé")
        XCTAssertEqual(said("paul m'a rendu 5 €", data), "Paul t'a remboursé | 5 €, il reste 15 €")
        XCTAssertEqual(said("j'ai remboursé Tom", data), "T'as remboursé Tom | 10 €, tout est réglé")
        XCTAssertEqual(said("j'ai rendu ses sous à Tom", data), "T'as remboursé Tom | 10 €, tout est réglé")
        XCTAssertNil(said("Tom m'a remboursé", data))
        XCTAssertNil(said("Paul m'a rendu mon livre", data))
        let person: Debts.Person? = Debts.people(data).first
        XCTAssertEqual(person.map { Debts.message($0, money: money) }, "Salut Paul, tu me dois encore 20 € (ciné, resto). Tu peux me les envoyer quand t'as un moment ?")
        XCTAssertEqual(person.flatMap { Debts.sinceText($0, now: now, calendar: cal) }, "depuis 3 semaines")
        XCTAssertEqual(Debts.nudge(data, now: now, calendar: cal)?.title, "Paul te doit encore des sous")
        // Une partie, puis le reste : quittes, tout se range.
        data = Debts.applied(.settle(name: "Paul", cents: 500, isMine: false), to: data, now: now)
        XCTAssertEqual(Debts.people(data).first?.cents, 1500)
        data = Debts.applied(.settle(name: "Paul", cents: 1500, isMine: false), to: data, now: now)
        XCTAssertEqual(Debts.people(data).map { $0.name }, ["Tom"])
        data = Debts.applied(.settle(name: "Tom", cents: nil, isMine: true), to: data, now: now)
        XCTAssertTrue(Debts.people(data).isEmpty)
        XCTAssertNil(Debts.nudge(data, now: now, calendar: cal))
    }

    /// La recherche, Siri et « Demande-moi » passent par la même lecture.
    func testGoesThroughTheSamePhraseField() {
        let data: DebtsData = DebtsData(items: [Debt(who: "Paul", cents: 1500, date: now)])
        func wish(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas"], noted: NotedThings(debts: data), isRunning: false, now: now, calendar: calendar) }
        for line in ["Je dois 10 à Tom", "J'ai prêté 20 à Léa", "Paul m'a remboursé", "Paul et Léa me doivent 30 € pour la pizza"] {
            guard case .debt? = wish(line) else { XCTFail(line); continue }
        }
        XCTAssertEqual(SaidNote.read("Paul m'a remboursé", facts: AppFacts(), categories: ["Repas"], subjects: [], noted: NotedThings(debts: data), now: now, calendar: calendar)?.question(facts: AppFacts(), calendar: calendar), "Paul t'a remboursé. Je le note ?")
        XCTAssertEqual(AskRules.answer("Combien Paul me doit ?", facts: AppFacts(), now: now, calendar: calendar, debts: data, money: { "\($0) €" }).moduleID, Debts.moduleID)
        guard case .todo? = wish("je dois rendre les clés vendredi") else { return XCTFail("Une chose à faire devient une dette") }
    }

    func testAnswers() {
        let data: DebtsData = DebtsData(items: [Debt(who: "Paul", cents: 1500, date: now), Debt(who: "Léa", cents: 800, date: now), Debt(who: "Mon frère", cents: -1000, date: now)])
        func ask(_ line: String, _ data: DebtsData) -> String? { return Debts.answer(DonneesText.words(line), data: data, money: money) }
        XCTAssertEqual(ask("Combien Paul me doit ?", data), "Paul te doit 15 €.")
        XCTAssertEqual(ask("Qui me doit des sous ?", data), "Paul te doit 15 €. Léa te doit 8 €. 23 € en tout.")
        XCTAssertEqual(ask("Je dois combien à mon frère ?", data), "Tu dois 10 € à mon frère.")
        XCTAssertEqual(ask("Qui me doit des sous ?", DebtsData()), "Personne ne te doit rien.")
        XCTAssertNil(ask("Combien mon patron me doit ?", data))
        XCTAssertNil(ask("Combien je dois bosser pour 100 € ?", data))
    }
}
