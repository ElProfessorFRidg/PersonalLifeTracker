import XCTest
@testable import PersonalLifeTracker

final class WeekLettersTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mercredi 13 janvier 2027, semaine 2.
    private var now: Date { return makeDate(cal, 2027, 1, 13, 18, 0) }

    private func ask(_ text: String, _ letters: WeekLetters = WeekLetters()) -> AskAnswer {
        return AskRules.answer(text, facts: AppFacts(), now: now, calendar: cal, letters: letters) { "\($0)" }
    }

    func testTheLetterThenTheNumber() {
        let change: Date = makeDate(cal, 2027, 1, 18, 0, 0)
        let school: WeekLetters = WeekLetters(classes: { $0 < change ? "B" : "A" })
        XCTAssertEqual(ask("On est en semaine A ou B ?", school).text, "Semaine B.")
        XCTAssertEqual(ask("On est en semaine A ou B ?", school).basis, "Semaine 2, paire")
        XCTAssertEqual(ask("La semaine prochaine c'est semaine A ?", school).text, "Semaine A.")
        XCTAssertEqual(ask("Semaine paire ou impaire ?", school).text, "Semaine 2, paire.")
        XCTAssertEqual(ask("C'est quelle semaine ?", WeekLetters(classes: { _ in "A" }, work: { _ in "B" })).text, "Semaine A en cours, semaine B au taf.")
        XCTAssertEqual(ask("C'est quelle semaine ?", WeekLetters(work: { _ in "B" })).moduleID, "schedule_rotation")
    }

    func testWithoutACycle() {
        XCTAssertEqual(ask("On est en semaine A ou B ?").text, "Semaine 2, paire.")
        XCTAssertEqual(ask("On est en semaine A ou B ?").moduleID, "school_timetable")
        XCTAssertNil(ask("La semaine prochaine elle est paire ?").moduleID)
        for one in ["J'ai quoi la semaine prochaine ?", "Combien j'ai bossé cette semaine ?", "la semaine a été longue"] { XCTAssertFalse(WeekLetters.asks(DonneesText.words(one)), one) }
    }
}
