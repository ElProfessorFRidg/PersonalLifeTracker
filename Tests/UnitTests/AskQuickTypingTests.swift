import XCTest
@testable import PersonalLifeTracker

/// Ce qu'on tape vite, un mercredi 13 janvier 2027 à midi, avec du taf samedi.
final class AskQuickTypingTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func ask(_ question: String, rent: Bool = false) -> AskAnswer {
        let now: Date = makeDate(calendar, 2027, 1, 13, 12, 0)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 16, 14, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0), activity: .work)]
        return AskRules.answer(QuickTyping.fixed(question), facts: facts, now: now, calendar: calendar) { (value: Double) -> String in "\(Int(value)) €" }
    }

    func testTheNextShift() {
        for one in ["c koi mon prochain shift", "c'est quoi mon prochain shift ?", "prochain taf", "mon prochain créneau"] {
            XCTAssertEqual(ask(one).text, "Samedi 16 janvier, de 14:00 à 18:00.", one)
        }
    }

    func testABadDay() {
        for one in ["je me suis fait engueuler", "mon chef m'a mal parlé"] { XCTAssertEqual(ask(one).moduleID, "rough_day", one) }
        for one in ["g pas envie dy aller", "jen peux plus de ce taf"] { XCTAssertEqual(ask(one).moduleID, "rest_alert", one) }
    }

    func testShortQuestions() {
        XCTAssertEqual(ask("j'ai droit à quoi ?").moduleID, "job_perks")
        XCTAssertEqual(ask("c'est quoi mes droits").moduleID, "job_perks")
        XCTAssertEqual(ask("mon jour de paie").moduleID, "pay_date")
        XCTAssertTrue(ask("c'est quoi ma paie").understood)
        XCTAssertTrue(ask("c koi mon salaire ce moi").understood)
    }

    func testRentInShifts() {
        XCTAssertEqual(ask("combien de shifts pour payer mon loyer").moduleID, "subscriptions")
    }

    func testGluedWords() {
        XCTAssertEqual(QuickTyping.fixed("g fé combien dheures"), "j'ai fait combien d'heures")
        XCTAssertEqual(QuickTyping.fixed("c quand la paie"), "c'est quand la paie")
    }
}
