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
        XCTAssertEqual(ask("il me reste combien d'heures dans mon contrat cette semaine"), "Encore 8 h sur 12 h cette semaine.")
        XCTAssertEqual(ask("combien d'heures dans mon contrat"), "12 h par semaine dans ton contrat.")
    }

    /// 13 € brut de l'heure. Prévu : 4 h ce soir, 4 h vendredi, 4 h le 25.
    func testAPriceIsAnsweredInHoursAndWithThePlanning() {
        XCTAssertEqual(ask("Je dois bosser combien pour 65 € ?"), "65.0, c'est 5 h de taf. Avec ton planning, c'est fait vendredi 20 novembre à 15:00.")
        XCTAssertEqual(ask("faut combien d'heures pour 1 300 euros"), "1300.0, c'est 100 h de taf. Ton planning en couvre 12 h.")
        XCTAssertEqual(AskPrice.cents(in: "combien d'heures pour 89,9 €"), 8_990)
        XCTAssertNil(AskPrice.cents(in: "combien entre 10 € et 20 €"))
        XCTAssertNil(AskPrice.cents(in: "combien d'heures le 25"))
    }

    func testADayIsToldInOrder() {
        XCTAssertEqual(ask("j'ai fait quoi hier ?"), "Taf de 14:00 à 18:00.")
        XCTAssertEqual(ask("raconte-moi ma journée"), "Rien de noté aujourd'hui.")
    }

    /// 4 h de congé jeudi, posées sur un créneau : 8 h attendues au lieu de 12. Une semaine entière de congé n'attend rien.
    func testLeaveIsNotLeftToDo() {
        func ask(_ from: Date, _ to: Date) -> String {
            var facts: AppFacts = AppFacts()
            facts.contracts = [ContractFact(start: at(1, 0), weeklyHours: 12)]
            facts.sessions = [SessionFact(start: at(17, 14), end: at(17, 18))]
            facts.shifts = [ShiftFact(start: at(19, 9), end: at(19, 13))]
            facts.leaves = [LeaveFact(startDay: from, endDay: to)]
            return AskRules.answer("il me reste combien d'heures dans mon contrat cette semaine", facts: facts, now: at(18, 12), calendar: cal, money: { "\($0)" }).text
        }
        XCTAssertEqual(ask(at(19, 0), at(19, 0)), "Encore 4 h sur 8 h cette semaine.")
        XCTAssertEqual(ask(at(20, 0), at(20, 0)), "4 h faites sur 12 h cette semaine, mais elle est incomplète.")
    }

    /// 8 h et 4 h sur deux semaines notées : 6 h par semaine. Les six semaines vides et celle en congé ne font pas baisser la moyenne.
    func testAverageOnlyCountsNotedWeeks() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: at(7, 10), end: at(7, 18)), SessionFact(start: at(14, 14), end: at(14, 18))]
        func answer() -> AskAnswer { return AskRules.answer("je bosse combien en moyenne par semaine", facts: facts, now: at(18, 12), calendar: cal, money: { "\($0)" }) }
        XCTAssertEqual(answer().text, "6 h par semaine en moyenne.")
        XCTAssertEqual(answer().basis, "Sur 2 semaines notées, deux mois au plus.")
        facts.leaves = [LeaveFact(startDay: at(12, 0), endDay: at(12, 0))]
        XCTAssertEqual(answer().text, "8 h par semaine en moyenne.")
        XCTAssertEqual(answer().basis, "Sur une seule semaine notée.")
    }

    /// « Demande-moi » donne le montant de l'écran Paie, avec le planning seulement quand la question regarde devant.
    func testEarningsComeFromThePayScreen() {
        var asked: [Bool] = []
        func answer(_ question: String) -> AskAnswer {
            return AskRules.answer(question, facts: AppFacts(), now: at(18, 12), calendar: cal, pay: { (_: AppFacts, _: DateInterval, withPlanning: Bool) -> ArgentEstimate? in
                asked.append(withPlanning)
                return ArgentEstimate(grossCents: 45_000, netCents: withPlanning ? 40_000 : 35_550)
            }, money: { "\($0)" })
        }
        XCTAssertEqual(answer("combien j'ai gagné ce mois-ci").text, "Environ 355.5 net (450.0 brut) ce mois-ci.")
        XCTAssertEqual(answer("combien je vais gagner ce mois-ci").text, "Environ 400.0 net (450.0 brut) ce mois-ci, avec ton planning.")
        XCTAssertEqual(asked, [false, true])
    }

    /// Un planning qui s'arrête au milieu du mois : la suite d'après tes jours habituels, et seulement pour un mois entier à venir.
    func testAHalfPlannedMonthIsCompleted() {
        func answer(_ question: String) -> AskAnswer {
            return AskRules.answer(question, facts: AppFacts(), now: at(18, 12), calendar: cal, kept: AskKeptData(usualNet: { (_: AppFacts, _: DateInterval) -> Int in 20_000 }),
                                   pay: { (_: AppFacts, _: DateInterval, _: Bool) -> ArgentEstimate? in ArgentEstimate(grossCents: 50_000, netCents: 40_000) }, money: { "\($0)" })
        }
        XCTAssertEqual(answer("combien je vais gagner en décembre").text, "Environ 600.0 net (750.0 brut) en décembre 2026, avec ton planning et tes jours habituels.")
        XCTAssertEqual(answer("combien je vais gagner en décembre").moduleID, "month_forecast")
        XCTAssertFalse(answer("combien je vais gagner samedi").text.contains("habituels"))
        XCTAssertFalse(answer("combien j'ai gagné en octobre").text.contains("habituels"))
    }

    func testTheBusiestDay() {
        XCTAssertEqual(ask("quel jour j'ai le plus bossé"), "Samedi 7 novembre, 8 h.")
    }

    func testDaysOfTheWeekCountTheOnesAhead() {
        XCTAssertEqual(ask("je bosse combien de jours cette semaine"), "3 jours de taf cette semaine.")
        XCTAssertEqual(ask("j'ai bossé combien de jours cette semaine"), "1 jour de taf cette semaine.")
    }

    func testHoursAndDaysBefore() {
        XCTAssertEqual(ask("combien d'heures avant vendredi"), "4 h prévues avant vendredi 20 novembre.")
        XCTAssertEqual(ask("combien de jours avant mes congés"), "Dans 10 jours : du samedi 28 novembre au lundi 30 novembre.")
    }
}
