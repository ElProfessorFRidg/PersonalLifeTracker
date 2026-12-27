import XCTest
@testable import PersonalLifeTracker

/// « Si je fais 25 h » : on compte la supposition, pas le planning.
final class AskIfTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func ask(_ text: String) -> String {
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: 12, hourlyGross: 12)]
        facts.sessions = [2, 9].map { SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, $0, 14, 0), end: makeDate(calendar, 2027, 1, $0, 19, 0)) }
        facts.shifts = [ShiftFact(id: UUID(), start: makeDate(calendar, 2027, 1, 16, 14, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0), activity: .work)]
        return AskRules.answer(text, facts: facts, now: now, calendar: calendar, money: { String(format: "%.0f €", $0) }).text
    }

    func testMadeUpHours() {
        XCTAssertEqual(ask("si je fais 25h cette semaine je touche combien ?"), "Environ 300 € brut.")
        XCTAssertEqual(ask("si j'ai 20h par semaine je gagne combien"), "Environ 1040 € brut par mois.")
    }

    func testDaysForMoney() {
        XCTAssertEqual(ask("il me faut combien de samedis pour 300€"), "5 samedis de 5 h.")
        XCTAssertEqual(ask("combien de samedis pour 40 €"), "1 samedi de 5 h.")
    }

    func testBedtime() {
        XCTAssertEqual(ask("je dors combien si je me lève à 6h"), "Dors à 22:00 pour 8 h, à 23:00 pour 7 h.")
        XCTAssertEqual(ask("je me couche à quelle heure si je me lève à 7h30"), "Dors à 23:30 pour 8 h, à 00:30 pour 7 h.")
    }
}
