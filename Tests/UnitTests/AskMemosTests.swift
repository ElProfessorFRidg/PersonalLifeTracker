import XCTest
@testable import PersonalLifeTracker

/// Un code noté se redonne quand on le demande.
final class AskMemosTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 11, 0) }

    private func memos(_ texts: [String]) -> [BLMemo] { return texts.map { BLMemo(placeID: UUID(), text: $0) } }

    private func ask(_ question: String, _ texts: [String], vague: AskAnswer? = nil) -> AskAnswer {
        let answer: AskAnswer = vague ?? AskRules.answer(question, facts: AppFacts(), now: now, calendar: cal, money: { "\(Int($0)) €" })
        return AskMemos.better(than: answer, question: question, memos: memos(texts), now: now, calendar: cal)
    }

    func testTheNotedCodeComesBack() {
        let noted: [String] = ["Code du casier 4512", "Matricule 88123", "Wifi du taf : azerty12", "Prendre les gants"]
        for question in ["c'est quoi le code du casier ?", "code casier", "mon code de vestiaire"] { XCTAssertEqual(ask(question, noted).text, "Code du casier 4512", question) }
        XCTAssertEqual(ask("c'est quoi mon matricule ?", noted).text, "Matricule 88123")
        XCTAssertEqual(ask("c'est quoi mon numéro de badge ?", noted).text, "Matricule 88123")
        XCTAssertEqual(ask("c'est quoi le code wifi ?", noted).text, "Wifi du taf : azerty12")
        // Le mot exact d'abord.
        XCTAssertEqual(ask("c'est quoi mon matricule ?", ["Badge 12", "Matricule 88123"]).text, "Matricule 88123")
    }

    func testNothingNotedKeepsTheAnswer() {
        XCTAssertEqual(ask("c'est quoi mon matricule ?", ["Prendre les gants"]).text, "Il est dans tes mémos, si tu l'as noté.")
        XCTAssertFalse(ask("où est ma mère", ["Code du casier 4512"]).understood)
        // Une vraie réponse n'est jamais remplacée.
        let known: AskAnswer = AskAnswer(text: "4 h de taf.", basis: nil, understood: true)
        XCTAssertEqual(ask("casier", ["Code du casier 4512"], vague: known).text, "4 h de taf.")
    }

    func testAnOldMemoStaysAway() {
        var old: BLMemo = BLMemo(placeID: UUID(), text: "Code du casier 1111")
        old.archived = true
        let vague: AskAnswer = AskAnswer(text: "?", basis: nil, understood: false)
        XCTAssertEqual(AskMemos.better(than: vague, question: "code du casier", memos: [old], now: now, calendar: cal).text, "?")
    }
}
