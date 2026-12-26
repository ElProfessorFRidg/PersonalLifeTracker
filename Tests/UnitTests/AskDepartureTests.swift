import XCTest
@testable import PersonalLifeTracker

final class AskDepartureTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let place: UUID = UUID()

    private var now: Date { return makeDate(cal, 2026, 12, 23, 9, 0) }

    private func shift(_ day: Int, _ from: Int, _ to: Int, _ activity: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: makeDate(cal, 2026, 12, day, from, 0), end: makeDate(cal, 2026, 12, day, to, 0), activity: activity, placeID: place)
    }

    private func ask(_ question: String) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.shifts = [shift(23, 14, 20), shift(24, 9, 13), shift(28, 10, 18)]
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, wake: WakeAlarmSettings(prepMinutes: 45), travel: { _ in 30 }, money: { "\($0)" })
    }

    func testWakeUpTimeCountsTheTripAndTheMorning() {
        let answer: AskAnswer = ask("je me lève à quelle heure demain ?")
        XCTAssertEqual(answer.text, "Debout à 07:45 jeudi 24 décembre.")
        XCTAssertEqual(answer.basis, "Taf à 09:00, 30 min pour y aller, 45 min pour te préparer.")
        XCTAssertEqual(ask("mon réveil lundi").text, "Debout à 08:45 lundi 28 décembre.")
        XCTAssertEqual(ask("je dois me lever quand samedi").text, "Rien de prévu samedi 26 décembre.")
    }

    func testBedtimeCountsBackFromTomorrow() {
        // Taf à 9 h, 30 min de trajet, 45 min pour se préparer : debout à 7 h 45.
        let answer: AskAnswer = ask("je me couche à quelle heure ?")
        XCTAssertEqual(answer.text, "Au lit à 23:45 pour dormir 8 h.")
        XCTAssertEqual(answer.basis, "Taf à 09:00, debout à 07:45.")
        func night(_ now: Date, _ shifts: [ShiftFact]) -> String {
            var facts: AppFacts = AppFacts()
            facts.shifts = shifts
            return AskRules.answer("à quelle heure je dois dormir", facts: facts, now: now, calendar: cal, wake: WakeAlarmSettings(prepMinutes: 45), travel: { _ in 30 }, money: { "\($0)" }).text
        }
        XCTAssertEqual(night(now, []), "Rien de prévu demain, dors tant que tu veux.")
        XCTAssertEqual(night(now, [shift(24, 14, 18)]), "Taf à 14:00 seulement, dors tant que tu veux.")
        XCTAssertEqual(night(makeDate(cal, 2026, 12, 24, 1, 45), [shift(24, 9, 13)]), "Dès que tu peux : 6 h de sommeil au plus.")
    }

    func testLeavingTime() {
        XCTAssertEqual(ask("je pars à quelle heure ?").text, "Pars à 13:30 mercredi 23 décembre.")
        XCTAssertFalse(ask("je pars en vacances quand").text.contains("Pars à"))
        XCTAssertFalse(ask("à partir de quelle heure je bosse demain").text.contains("Pars à"))
    }

    /// La marge n'est pas du trajet : elle est dite à part.
    func testMarginIsNotCalledTravel() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [shift(24, 9, 13)]
        let answer: AskAnswer = AskRules.answer("je pars à quelle heure demain", facts: facts, now: now, calendar: cal,
                                                travel: { _ in 25 }, marginMinutes: 10, money: { "\($0)" })
        XCTAssertEqual(answer.text, "Pars à 08:35 jeudi 24 décembre.")
        XCTAssertEqual(answer.basis, "Taf à 09:00, 15 min pour y aller, 10 min de marge.")
    }

    func testOnlyTheAskedHour() {
        XCTAssertEqual(ask("je finis à quelle heure ce soir").text, "Tu finis à 20:00 mercredi 23 décembre.")
        XCTAssertEqual(ask("je commence à quelle heure demain").text, "Tu commences à 09:00 jeudi 24 décembre.")
        XCTAssertEqual(ask("je bosse à quelle heure lundi").text, "Lundi 28 décembre : de 10:00 à 18:00.")
        XCTAssertEqual(ask("combien de dimanches j'ai bossé").text, "Aucun dimanche travaillé cette année.")
    }

    func testWorkAndClassesTogether() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2026, 12, 21, 9, 0), end: makeDate(cal, 2026, 12, 21, 13, 0)),
                          SessionFact(activity: .education, start: makeDate(cal, 2026, 12, 22, 8, 0), end: makeDate(cal, 2026, 12, 22, 10, 0))]
        let answer: AskAnswer = AskRules.answer("combien d'heures cette semaine en tout avec les cours", facts: facts, now: now, calendar: cal, money: { "\($0)" })
        XCTAssertEqual(answer.text, "6 h en tout cette semaine.")
        XCTAssertEqual(answer.basis, "4 h de taf, 2 h de cours.")
    }
}
