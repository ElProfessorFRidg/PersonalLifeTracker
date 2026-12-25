import XCTest
@testable import PersonalLifeTracker

final class AskReadingTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func facts(running: Bool = false) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: nov16(9, 0), end: nov16(13, 0)), SessionFact(activity: .work, start: nov17(14, 0), end: running ? nil : nov17(18, 10))]
        return facts
    }

    private func read(_ text: String, running: Bool = false) -> AskReading {
        return AskReading.read(text, facts: facts(running: running), categories: ["Repas"], subjects: ["Maths"], now: nov17(20, 0), calendar: calendar)
    }

    func testAPastSentenceCorrects() {
        for text in ["j'ai fini à 19h", "J'ai bossé de 9h à 14h hier", "ajoute 30 minutes", "enlève la session d'hier", "c'était des courses", "note : gros rush", "hier 9h-14h"] {
            guard case .correction(let result) = read(text) else { XCTFail("Pas une correction : \(text)"); continue }
            if case .failure = result { XCTFail("Pas lue : \(text)") }
        }
    }

    func testOrdersAndNotesStayWishes() {
        XCTAssertEqual(read("j'ai fini", running: true), .wish(.stop), "Sans heure, c'est maintenant")
        XCTAssertEqual(read("pourboire 14"), .wish(.tip(cents: 1400)))
        XCTAssertEqual(read("repas 8,50"), .wish(.expense(cents: 850, category: "Repas")))
        XCTAssertEqual(read("mitose = division d'une cellule"), .wish(.flashcard(front: "mitose", back: "division d'une cellule")))
        XCTAssertEqual(read("fiche : dog = chien"), .wish(.flashcard(front: "dog", back: "chien")))
        guard case .wish(.slots) = read("samedi 14h 18h") else { return XCTFail("Un créneau à venir va au planning") }
        guard case .wish(.homework) = read("maths ex 12 pour jeudi") else { return XCTFail("Un devoir") }
    }

    func testQuestionsStayQuestions() {
        for text in ["Combien j'ai bossé hier ?", "j'ai bossé combien hier", "J'ai quoi demain ?", "je finis à quelle heure", "mon planning de la semaine prochaine", "C'est quand la paie ?"] {
            XCTAssertEqual(read(text), .question, text)
        }
        for text in AskRules.suggestions { XCTAssertEqual(read(text), .question, text) }
    }

    func testTheRightScreenFollowsTheAnswer() {
        let all: Set<String> = Set(ModuleCatalog.themeByID.keys)
        XCTAssertEqual(AskLinks.module("Je me lève à quelle heure demain ?", active: all), "wake_alarm")
        XCTAssertEqual(AskLinks.module("C'est quand la paie ?", active: all), "pay_date")
        XCTAssertEqual(AskLinks.module("Combien je vais gagner ce mois-ci ?", active: all), "month_forecast")
        XCTAssertEqual(AskLinks.module("Je pose mes congés quand ?", active: all), "leave")
        XCTAssertNil(AskLinks.module("Je pose mes congés quand ?", active: []))
        XCTAssertNil(AskLinks.module("J'ai quoi demain ?", active: all))
    }
}
