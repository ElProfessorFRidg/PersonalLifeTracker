import XCTest
@testable import PersonalLifeTracker

final class AskMomentTests: XCTestCase {
    /// Une étiquette ne finit pas par un point, sauf une abréviation ou deux phrases.
    func testALabelStartingWithADayTakesACapital() {
        XCTAssertEqual(DonneesText.label("jeudi 24 décembre, 18:31"), "Jeudi 24 décembre, 18:31")
        XCTAssertEqual(DonneesText.label("lundi, fin."), "Lundi, fin")
        XCTAssertEqual(DonneesText.label("à 18 m près"), "à 18 m près")
    }

    /// Un signe, un chiffre ou une espace avant le jour : l'app se fermait.
    func testALabelWithADayAfterASignStaysAsItIs() {
        for text in ["14:00 samedi", "« samedi » est pris", " lundi", "16 samedi", "(dimanche)", "+2 vendredi 9h"] { XCTAssertEqual(DonneesText.label(text), text) }
        XCTAssertEqual(DonneesText.label("12, mardi."), "12, mardi")
        XCTAssertEqual(DonneesText.label(""), "")
    }

    func testALabelHasNoFinalStop() {
        XCTAssertEqual(DonneesText.label("Aucun conflit connu."), "Aucun conflit connu")
        XCTAssertEqual(DonneesText.label("Prévu au taf.\nPont : pose le 7 mai."), "Prévu au taf\nPont : pose le 7 mai")
        for kept in ["Fin le 5 janv.", "Hier, dim.", "Rien lu. Réessaie.", "Un instant..", "Déjà noté ? Regarde.", "2,5 h"] { XCTAssertEqual(DonneesText.label(kept), kept) }
    }

    private var cal: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        return c
    }

    private func list(_ day: Int, _ hour: Int, working: Bool = false) -> [String] {
        return AskMoment.suggestions(isWorking: working, now: makeDate(cal, 2026, 11, day, hour, 0), calendar: cal)
    }

    func testTheQuestionOfTheMomentComesFirst() {
        XCTAssertEqual(list(17, 15, working: true).first, "Je finis à quelle heure ?")
        XCTAssertEqual(list(17, 21).first, "J'ai quoi demain ?")
        XCTAssertEqual(list(30, 11).first, "C'est quand la paie ?")
        XCTAssertEqual(list(19, 11).first, "Je suis libre samedi ?")
        XCTAssertEqual(list(17, 11).first, "Combien j'ai bossé cette semaine ?")
    }

    func testOnlyKnownQuestionsOnceEach() {
        for day in 1...30 {
            for hour in [2, 11, 21] {
                for working in [true, false] {
                    let all: [String] = list(day, hour, working: working)
                    XCTAssertEqual(all.count, 6)
                    XCTAssertEqual(Set(all).count, 6)
                    XCTAssertTrue(all.allSatisfy { AskRules.suggestions.contains($0) })
                    XCTAssertEqual(all.contains("Je finis à quelle heure ?"), working)
                }
            }
        }
    }

    /// Une suite proposée a une réponse, et ne répète pas la question.
    func testTheNextQuestionsAreAnswered() {
        XCTAssertEqual(AskMoment.next(after: "Je suis malade, je fais quoi ?").first, "Combien je touche si je suis malade ?")
        XCTAssertTrue(AskMoment.next(after: "Il fait beau ?").isEmpty)
        var known: AppFacts = AppFacts()
        known.contracts = [ContractFact(kind: .cdi, start: makeDate(cal, 2026, 9, 7, 0, 0), weeklyHours: 13, hourlyGross: 12.51)]
        for start in ["malade", "accident", "démission", "chômage", "mutuelle", "smic", "pause", "ma paie", "demain", "samedi", "mes heures"] {
            let next: [String] = AskMoment.next(after: start)
            XCTAssertEqual(next.count, 2, start)
            for question in next {
                XCTAssertTrue(AskRules.answer(question, facts: known, now: makeDate(cal, 2026, 12, 16, 15, 0), calendar: cal, money: { "\($0) €" }).understood, question)
                XCTAssertFalse(AskMoment.next(after: question).contains(question), question)
            }
        }
    }

    /// Touchée dans la recherche des Outils, une question prête a toujours sa réponse sur place.
    func testEveryReadyQuestionIsReadAsAQuestion() {
        XCTAssertTrue(AskRules.suggestions.allSatisfy { AskContext.isQuestion($0) })
        XCTAssertFalse(AskContext.isQuestion("planning"))
    }

    func testSecretWordsAnswerOnlyToTheWholeWord() {
        XCTAssertEqual(SecretWords.reply(to: " Merci ! ")?.text, "Avec plaisir.")
        XCTAssertEqual(SecretWords.reply(to: "café")?.symbol, "cup.and.saucer.fill")
        XCTAssertEqual(SecretWords.reply(to: "Pluie")?.isRain, true)
        XCTAssertNil(SecretWords.reply(to: "cafétéria"))
        XCTAssertNil(SecretWords.reply(to: "paie"))
        XCTAssertNil(SecretWords.reply(to: ""))
    }

    func testAQuestionNotUnderstoodFindsItsNeighbours() {
        XCTAssertEqual(AskMoment.closest(to: "moyene générale svp").first, "C'est quoi ma moyenne ?")
        XCTAssertEqual(AskMoment.closest(to: "les trophés là").first, "Mes trophées")
        XCTAssertTrue(AskMoment.closest(to: "chomaj ou pas").contains("J'ai droit au chômage ?"))
        XCTAssertEqual(AskMoment.closest(to: "xyz qwrt"), [])
        XCTAssertEqual(AskMoment.closest(to: "14"), [])
        XCTAssertLessThanOrEqual(AskMoment.closest(to: "combien d'heures de taf la semaine du férié").count, 3)
    }

    /// Une question proposée doit toujours avoir sa réponse.
    func testEveryKnownQuestionIsUnderstood() {
        var facts: AppFacts = AppFacts()
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 18, 0)
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 20, hourlyGross: 12.5)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 9, 14, 0), end: makeDate(cal, 2027, 1, 9, 18, 0), placeID: nil)]
        for text in Set(AskMoment.known).sorted() {
            XCTAssertTrue(AskRules.answer(text, facts: facts, now: now, calendar: cal, money: { "\($0)" }).understood, text)
        }
    }
}
