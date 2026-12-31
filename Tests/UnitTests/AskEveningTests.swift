import XCTest
@testable import PersonalLifeTracker

/// Ce soir, cette nuit, la fin du mois : la réponse parle du bon moment.
final class AskEveningTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func facts() -> AppFacts {
        var facts: AppFacts = AppFacts()
        for day in [13, 16, 18, 21] { facts.shifts.append(ShiftFact(start: makeDate(cal, 2027, 1, day, 16, 0), end: makeDate(cal, 2027, 1, day, 20, 0))) }
        facts.shifts.append(ShiftFact(start: makeDate(cal, 2027, 1, 14, 7, 0), end: makeDate(cal, 2027, 1, 14, 11, 0)))
        return facts
    }

    private func answer(_ question: String, _ facts: AppFacts, hour: Int = 15) -> AskAnswer {
        return AskRules.answer(question, facts: facts, now: makeDate(cal, 2027, 1, 13, hour, 0), calendar: cal, money: { "\(Int($0.rounded())) €" })
    }

    func testTheNightStartsAfterTheEveningShift() {
        XCTAssertEqual(answer("je peux dormir combien cette nuit ?", facts()).text, "11 h entre 20:00 et ta reprise à 07:00.")
        var free: AppFacts = facts()
        free.shifts.removeAll { cal.component(.day, from: $0.start) == 14 }
        XCTAssertTrue(answer("je peux dormir combien cette nuit ?", free).text.hasPrefix("Dors tant que tu veux. Tu reprends samedi 16"))
        XCTAssertEqual(answer("je peux dormir combien cette nuit ?", AppFacts()).text, "Rien de prévu après, dors tant que tu veux.")
    }

    func testTonight() {
        XCTAssertEqual(answer("je mange quand ce soir ?", facts()).text, "À partir de 20:00, quand tu finis.")
        XCTAssertEqual(answer("je suis libre à partir de quelle heure ce soir ?", facts()).text, "À partir de 20:00.")
        XCTAssertEqual(answer("je peux faire une sieste ?", facts(), hour: 13).text, "Oui, tu reprends à 16:00, dans 3 h.")
        XCTAssertEqual(answer("je peux faire une sieste ?", facts(), hour: 17).text, "Tu bosses jusqu'à 20:00.")
        XCTAssertEqual(answer("j'ai pointé ?", facts()).text, "Non, rien en cours.")
    }

    func testTheEndOfTheMonthIsNotTheEndOfTheDay() {
        XCTAssertEqual(answer("il me reste combien d'heures avant la fin du mois ?", facts()).text, "Encore 20 h prévues ce mois-ci.")
        XCTAssertEqual(answer("combien de jours avant la fin du mois ?", facts()).text, "18 jours.")
    }

    func testLessPayAndLastSummer() {
        var worked: AppFacts = facts()
        worked.contracts = [ContractFact(kind: .cdd, start: makeDate(cal, 2026, 6, 1, 0, 0), weeklyHours: 15, hourlyGross: 10)]
        func add(_ month: Int, _ days: [Int]) {
            for day in days { worked.sessions.append(SessionFact(activity: .work, start: makeDate(cal, 2026, month, day, 16, 0), end: makeDate(cal, 2026, month, day, 20, 0))) }
        }
        add(7, [1, 2, 3]); add(11, [2, 3, 4]); add(12, [2])
        XCTAssertEqual(answer("pourquoi j'ai touché moins ?", worked).text, "8 h de taf en moins en décembre qu'en novembre.")
        XCTAssertEqual(answer("combien j'ai gagné cet été ?", worked).text, "Environ 120 € brut à l'été 2026, pour 12 h.")
        XCTAssertEqual(answer("combien j'ai gagné cet été ?", facts()).text, "Rien de noté à l'été 2026.")
        XCTAssertTrue(answer("combien je vais gagner cet été ?", worked).text.hasPrefix("Trop tôt"))
        XCTAssertEqual(answer("pourquoi j'ai touché moins ?", facts()).moduleID, "payslip_check")
    }

    /// Un CDD qui finit le 26 février : ce qu'il reste à gagner, et rien après.
    func testTheEndOfTheContract() {
        var ending: AppFacts = AppFacts()
        ending.contracts = [ContractFact(kind: .cdd, start: makeDate(cal, 2026, 9, 1, 0, 0), end: makeDate(cal, 2027, 2, 26, 0, 0), weeklyHours: 14, hourlyGross: 10)]
        // 45 jours du 13 janvier au 26 février, à 2 h par jour en moyenne.
        XCTAssertEqual(answer("combien je vais gagner jusqu'à la fin de mon contrat ?", ending).text, "Environ 900 € brut d'ici le vendredi 26 février.")
        XCTAssertEqual(answer("combien d'heures il me reste avant la fin du contrat ?", ending).text, "Environ 90 h, jusqu'au vendredi 26 février.")
        // Février : 26 jours sur 28.
        XCTAssertEqual(answer("combien je gagnerai en février ?", ending).text, "Environ 563 € brut en février 2027, avec les 14 h de ton contrat.")
        XCTAssertEqual(answer("je bosse en avril ?", ending).basis, "Ton contrat finit le vendredi 26 février.")
        XCTAssertTrue(answer("mon cdd est renouvelé", ending).text.hasPrefix("Bien joué"))
        XCTAssertEqual(answer("mon cdd est pas renouvelé", ending).moduleID, "leaving_job")
        XCTAssertTrue(answer("je touche combien à la fin de mon cdd ?", ending).text.hasPrefix("10 %"))
    }

    /// Le réveillon n'est pas le réveil, et « le premier » est une date.
    func testNewYearsEveIsNotTheAlarm() {
        var party: AppFacts = AppFacts()
        party.shifts = [ShiftFact(start: makeDate(cal, 2026, 12, 31, 18, 0), end: makeDate(cal, 2026, 12, 31, 22, 0)), ShiftFact(start: makeDate(cal, 2026, 12, 30, 9, 0), end: makeDate(cal, 2026, 12, 30, 12, 0))]
        func said(_ question: String) -> String { return AskRules.answer(question, facts: party, now: makeDate(cal, 2026, 12, 28, 11, 0), calendar: cal, money: { "\($0)" }).text }
        XCTAssertTrue(said("je bosse au réveillon ?").contains("31 décembre"))
        XCTAssertTrue(said("je bosse au réveillon ?").contains("18:00"))
        XCTAssertEqual(said("je bosse le premier ?"), said("je bosse le 1er ?"))
        XCTAssertEqual(said("mercredi je suis de quelle heure à quelle heure ?"), said("je bosse mercredi ?"))
        XCTAssertTrue(said("mercredi je suis de quelle heure à quelle heure ?").contains("09:00"))
    }
}
