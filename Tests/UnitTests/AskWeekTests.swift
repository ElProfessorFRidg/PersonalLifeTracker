import XCTest
@testable import PersonalLifeTracker

/// Reste du contrat, jour le plus chargé, jours de la semaine. Mercredi 18 novembre 2026, midi.
final class AskWeekTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ day: Int, _ hour: Int) -> Date { return makeDate(cal, 2026, 11, day, hour, 0) }

    private func ask(_ question: String) -> String {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: at(1, 0), weeklyHours: 12, hourlyGross: 13, employerName: "Épicerie")]
        facts.sessions = [SessionFact(start: at(7, 10), end: at(7, 18)), SessionFact(start: at(17, 14), end: at(17, 18))]
        facts.shifts = [ShiftFact(start: at(18, 17), end: at(18, 21)), ShiftFact(start: at(20, 14), end: at(20, 18)), ShiftFact(start: at(25, 9), end: at(25, 13))]
        facts.leaves = [LeaveFact(startDay: at(28, 0), endDay: at(30, 0))]
        return AskRules.answer(question, facts: facts, now: at(18, 12), calendar: cal, money: { "\($0)" }).text
    }

    func testWhatIsLeftInTheContract() {
        XCTAssertEqual(ask("il me reste combien d'heures dans mon contrat cette semaine"), "Encore 8 h 00 sur 12 h 00 cette semaine.")
        XCTAssertEqual(ask("combien d'heures dans mon contrat"), "12 h 00 par semaine dans ton contrat.")
    }

    func testTheBusiestDay() {
        XCTAssertEqual(ask("quel jour j'ai le plus bossé"), "Samedi 7 novembre, 8 h 00.")
    }

    func testDaysOfTheWeekCountTheOnesAhead() {
        XCTAssertEqual(ask("je bosse combien de jours cette semaine"), "3 jours de taf cette semaine.")
        XCTAssertEqual(ask("j'ai bossé combien de jours cette semaine"), "1 jour de taf cette semaine.")
    }

    func testHoursAndDaysBefore() {
        XCTAssertEqual(ask("combien d'heures avant vendredi"), "4 h 00 prévues avant vendredi 20 novembre.")
        XCTAssertEqual(ask("combien de jours avant mes congés"), "Dans 10 jours : du samedi 28 novembre au lundi 30 novembre.")
    }
}
