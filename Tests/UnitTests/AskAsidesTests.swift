import XCTest
@testable import PersonalLifeTracker

final class AskAsidesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027, 10 h.
    private var now: Date { return makeDate(cal, 2027, 1, 12, 10, 0) }

    private func ask(_ question: String, _ shifts: [ShiftFact] = [], school: SchoolBreak? = nil) -> String {
        var facts: AppFacts = AppFacts()
        facts.shifts = shifts
        facts.contracts = [ContractFact(kind: .cdd, start: makeDate(cal, 2026, 9, 1, 0, 0), end: makeDate(cal, 2027, 6, 30, 0, 0), weeklyHours: 12, hourlyGross: 12.5)]
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, school: school, money: { "\($0)" }).text
    }

    private func shift(_ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: makeDate(cal, 2027, 1, day, from, 0), end: makeDate(cal, 2027, 1, day, to, 0))
    }

    func testCalledAtTheLastMinute() {
        let said: String = ask("on peut me faire venir demain au dernier moment ?")
        XCTAssertTrue(said.hasPrefix("Te le demander, oui. Te l'imposer, non"), said)
    }

    func testDinnerGoesAroundTheShift() {
        XCTAssertEqual(ask("à quelle heure je peux manger ce soir ?"), "Quand tu veux, ta soirée est libre.")
        XCTAssertEqual(ask("à quelle heure je peux manger ce soir ?", [shift(12, 14, 20)]), "À partir de 20:00, quand tu finis.")
        XCTAssertEqual(ask("à quelle heure je peux manger ce soir ?", [shift(12, 19, 23)]), "Avant 19:00, quand tu commences.")
        XCTAssertEqual(ask("à quelle heure je peux manger ce soir ?", [shift(12, 17, 23)]), "À ta pause : t'es pris de 17:00 à 23:00.")
    }

    func testDaysThatEndEarly() {
        // Le 14, une coupure : la reprise du soir compte.
        let list: [ShiftFact] = [shift(13, 14, 18), shift(14, 9, 13), shift(14, 18, 22), shift(16, 10, 20)]
        XCTAssertEqual(ask("je finis avant 20h quel jour ?", list), "Mercredi 13 janvier, à 18:00\nSamedi 16 janvier, à 20:00")
        XCTAssertEqual(ask("quels jours je finis après 20h", list), "Jeudi 14 janvier, à 22:00")
        XCTAssertEqual(ask("je finis avant 20h quel jour ?"), "Aucun taf dans les deux semaines qui viennent.")
    }

    func testOtherHours() {
        XCTAssertEqual(ask("je veux moins bosser en janvier"), "Ça se demande par écrit, et ça change ton contrat.")
        XCTAssertEqual(ask("je veux passer à 10h par semaine"), "Ça se demande par écrit, et ça change ton contrat.")
        XCTAssertEqual(ask("je veux passer à 20h par semaine"), "Ça se demande par écrit, et ça change ton contrat. Le message est prêt.")
    }

    func testWrongTimeAndFirstAndLastDay() {
        XCTAssertEqual(ask("je suis arrivé en avance hier"), "Dis-moi l'heure, « j'ai commencé à 13h45 hier ».")
        XCTAssertTrue(ask("c'est quand mon dernier jour ?").contains("30 juin"))
        XCTAssertTrue(ask("j'ai commencé quand ?").contains("1er septembre"))
    }

    func testLongestShiftAndContract() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 5, 14, 0), end: makeDate(cal, 2027, 1, 5, 18, 0)), SessionFact(start: makeDate(cal, 2027, 1, 9, 9, 0), end: makeDate(cal, 2027, 1, 9, 17, 0))]
        let said: AskAnswer = AskRules.answer("c'est quoi mon créneau le plus long ?", facts: facts, now: now, calendar: cal, money: { "\($0)" })
        XCTAssertEqual(said.text, "8 h, le samedi 9 janvier.")
        XCTAssertEqual(said.basis, "De 09:00 à 17:00.")
        XCTAssertFalse(ask("j'ai bossé plus que mon contrat ?").contains("fin"))
    }

    func testFreeDaysLeaveThePastOut() {
        // On est mardi : lundi n'est plus à proposer.
        XCTAssertEqual(ask("je suis dispo quand cette semaine ?", [shift(13, 14, 18), shift(16, 14, 18), shift(17, 14, 18)]), "3 jours libres cette semaine : mardi, jeudi, vendredi.")
        XCTAssertEqual(ask("donne mes dispos"), "Tes créneaux libres sont prêts à envoyer.")
    }

    func testPastWeekendAndEverySunday() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 9, 14, 0), end: makeDate(cal, 2027, 1, 9, 18, 0)), SessionFact(start: makeDate(cal, 2027, 1, 3, 14, 0), end: makeDate(cal, 2027, 1, 3, 18, 0))]
        facts.shifts = [shift(16, 14, 18), shift(17, 14, 18), shift(20, 14, 16)]
        func said(_ question: String) -> String { return AskRules.answer(question, facts: facts, now: now, calendar: cal, money: { "\($0)" }).text }
        XCTAssertEqual(said("j'ai bossé combien d'heures ce week-end ?"), "4 h de taf le week-end dernier.")
        XCTAssertEqual(said("combien de fois j'ai bossé le dimanche ?"), "1 dimanche travaillé cette année.")
        XCTAssertEqual(said("quelle est ma semaine la plus calme ?"), "Celle du lundi 18 janvier : 2 h.")
        XCTAssertTrue(said("je bosse ce week-end ?").contains("16"), "la suite reste devant")
    }

    func testMissingContractAndMissingBreak() {
        XCTAssertTrue(ask("on m'a pas donné mon contrat").contains("2 jours ouvrables"))
        XCTAssertTrue(ask("c'est normal que j'ai pas de pause ?").hasPrefix("20 minutes au moins"))
        XCTAssertTrue(ask("j'ai un nouveau planning").hasPrefix("Une photo"))
    }

    func testDaysBeforeSchoolIsBack() {
        let holidays: SchoolBreak = SchoolBreak(id: "hiver", name: "Vacances d'hiver", zone: "A", startDay: "2027-02-06", endDay: "2027-02-21", note: "", isCustom: false)
        XCTAssertEqual(ask("combien de jours avant la rentrée ?", school: holidays), "41 jours. C'est lundi 22 février.")
    }
}
