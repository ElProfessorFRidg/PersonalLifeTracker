import XCTest
@testable import PersonalLifeTracker

/// Les questions posées pendant ou juste après une nuit de taf, et pendant un congé.
final class AskNightShiftTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private func at(_ day: Int, _ hour: Int) -> Date { return makeDate(cal, 2027, 1, day, hour, 0) }

    /// Une nuit de 21 h à 5 h, du 12 au 13, la suivante le 13 au soir.
    private func ask(_ question: String, now: Date) -> String {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 35, hourlyGross: 12.5)]
        facts.shifts = [ShiftFact(start: at(12, 21), end: at(13, 5)), ShiftFact(start: at(13, 21), end: at(14, 5))]
        facts.sessions = [SessionFact(start: at(12, 21), end: now < at(13, 5) ? nil : at(13, 5))]
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" }).text
    }

    func testDuringTheNight() {
        XCTAssertEqual(ask("combien j'ai fait aujourd'hui", now: at(13, 2)), "5 h cette nuit.")
        XCTAssertEqual(ask("j'ai fait combien cette nuit", now: at(13, 2)), "5 h cette nuit.")
        XCTAssertEqual(ask("à quelle heure j'ai commencé", now: at(13, 2)), "21:00.")
        XCTAssertEqual(ask("il me reste combien de temps", now: at(13, 2)), "Encore 3 h, tu finis à 05:00.")
        XCTAssertEqual(ask("combien je gagne cette nuit", now: at(13, 2)), "Environ 62 € brut cette nuit.")
    }

    func testTheMorningAfter() {
        XCTAssertEqual(ask("combien j'ai fait aujourd'hui", now: at(13, 9)), "8 h cette nuit.")
        XCTAssertEqual(ask("j'ai fini à quelle heure", now: at(13, 9)), "05:00.")
        XCTAssertEqual(ask("je peux dormir combien de temps", now: at(13, 9)), "Tu reprends à 21:00, dans 12 h.")
        // La nuit d'avant-hier ne compte plus.
        XCTAssertEqual(ask("combien j'ai fait aujourd'hui", now: at(14, 9)), "J'ai aucune heure de taf notée aujourd'hui.")
    }

    func testALeaveUnderWaySaysWhenItEnds() {
        var facts: AppFacts = AppFacts()
        facts.leaves = [LeaveFact(startDay: at(11, 0), endDay: at(17, 0))]
        facts.shifts = [ShiftFact(start: at(15, 10), end: at(15, 18)), ShiftFact(start: at(19, 17), end: at(19, 20))]
        XCTAssertEqual(AskRules.answer("je suis en congé jusqu'à quand", facts: facts, now: at(13, 10), calendar: cal, money: { "\($0)" }).text,
                       "Jusqu'au dimanche 17 janvier. Tu reprends mardi 19 janvier à 17:00.")
    }
}
