import XCTest
@testable import PersonalLifeTracker

final class AskMomentTests: XCTestCase {
    /// Une étiquette ne finit pas par un point, sauf une abréviation ou deux phrases.
    func testALabelStartingWithADayTakesACapital() {
        XCTAssertEqual(DonneesText.label("jeudi 24 décembre, 18:31"), "Jeudi 24 décembre, 18:31")
        XCTAssertEqual(DonneesText.label("lundi, fin."), "Lundi, fin")
        XCTAssertEqual(DonneesText.label("à 18 m près"), "à 18 m près")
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
}
