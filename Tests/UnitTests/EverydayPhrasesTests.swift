import XCTest
@testable import PersonalLifeTracker

/// Argent, devoirs et habitudes, dits comme on les écrit. Le 6 janvier 2027 est un mercredi.
final class EverydayPhrasesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 6, 12, 0) }

    private func wish(_ text: String) -> QuickWish? {
        return QuickWish.read(text, categories: ["Repas", "Transport"], isRunning: false, now: now, calendar: cal)
    }

    private func ask(_ question: String, facts: AppFacts = AppFacts()) -> AskAnswer {
        return AskRules.answer(question, facts: facts, now: now, calendar: cal) { String(format: "%.2f €", $0) }
    }

    func testMoneySaidWithTheMoment() {
        XCTAssertEqual(wish("mcdo 12€ ce midi"), .expense(cents: 1200, category: "Repas"))
        XCTAssertEqual(wish("repas 12€ hier"), .expense(cents: 1200, category: "Repas", day: makeDate(cal, 2027, 1, 5, 12, 0)))
        guard case .debt(.add(let list))? = wish("j'ai emprunté 50€ à ma mère") else { return XCTFail("rien de lu") }
        XCTAssertEqual(list.map { $0.cents }, [-5000])
    }

    /// « Jeudi 14 » est le 14, pas jeudi prochain. Un numéro d'exercice n'est pas une date.
    func testHomeworkDayAndNumberGoTogether() {
        func due(_ line: String) -> Date? { return Homeworks.read(line, subjects: ["Anglais", "Maths"], now: now, calendar: cal).due }
        XCTAssertEqual(due("exposé anglais jeudi 14"), makeDate(cal, 2027, 1, 14, 0, 0))
        XCTAssertEqual(due("maths jeudi 14 ex 3"), makeDate(cal, 2027, 1, 14, 0, 0))
        XCTAssertEqual(due("exo 12 maths vendredi"), makeDate(cal, 2027, 1, 8, 0, 0))
        XCTAssertEqual(due("maths vendredi 12"), makeDate(cal, 2027, 1, 8, 0, 0))
    }

    func testAHabitBecomesAResolution() {
        for (text, name, target) in [("sport 2 fois par semaine", "Sport", 2), ("boire de l'eau tous les jours", "Boire de l'eau", 7)] {
            guard case .noted(.resolution(let one))? = wish(text) else { XCTFail(text); continue }
            XCTAssertEqual(one.name, name)
            XCTAssertEqual(one.target, target)
        }
        XCTAssertEqual(ask("j'ai fait du sport aujourd'hui").phrase, "sport 2 fois par semaine")
        XCTAssertNil(wish("je bosse 3 fois par semaine"))
    }

    /// « Mon salaire de janvier », dit en janvier, compte aussi le planning. « J'ai gagné » reste au passé.
    func testTheCurrentMonthIsWhole() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 12, hourlyGross: 10)]
        facts.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 5, 17, 0), end: makeDate(cal, 2027, 1, 5, 21, 0))]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 9, 9, 0), end: makeDate(cal, 2027, 1, 9, 13, 0))]
        XCTAssertTrue(ask("mon salaire de janvier", facts: facts).text.contains("80.00 €"))
        XCTAssertTrue(ask("j'ai gagné combien en janvier", facts: facts).text.contains("40.00 €"))
        XCTAssertTrue(ask("j'arrive à combien d'heures fin janvier", facts: facts).text.contains("8 h"))
    }

    /// « Quels jours je bosse pas ? » demande les jours libres, pas les jours de taf.
    func testDaysWithoutWork() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 7, 17, 0), end: makeDate(cal, 2027, 1, 7, 21, 0)),
                        ShiftFact(start: makeDate(cal, 2027, 1, 9, 9, 0), end: makeDate(cal, 2027, 1, 9, 13, 0))]
        for question in ["quel jour je bosse pas", "kel jour jbosse pas", "quels jours je bosse pas cette semaine ?"] {
            let text: String = ask(question, facts: facts).text
            XCTAssertTrue(text.contains("endredi 8 janvier"), question + " : " + text)
            XCTAssertFalse(text.contains("eudi 7 janvier"), question)
        }
    }

    func testTypedLikeAText() {
        XCTAssertEqual(QuickTyping.fixed("jai toucher 480e"), "j'ai touché 480 €")
        XCTAssertEqual(QuickTyping.fixed("annul samedi"), "annule samedi")
        XCTAssertEqual(QuickTyping.fixed("chui en pose"), "je suis en pause")
        XCTAssertEqual(ask("ma pose est fini").text, "Aucune pause en cours.")
    }

    /// En plein service : le pourboire, l'argent du jour, et la session qui n'aurait pas dû tourner.
    func testSaidDuringTheShift() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 6, 10, 0), end: nil)]
        XCTAssertEqual(wish("un client m'a donné 5€"), .tip(cents: 500))
        XCTAssertEqual(DuringShift.said("ça fait combien d'argent depuis tout à l'heure", facts: facts, now: now, calendar: cal), "combien j'ai gagné aujourd'hui")
        guard case .change(let change)? = AskReading.correction("je suis pas au taf", facts: facts, now: now, calendar: cal) else { return XCTFail("rien de lu") }
        XCTAssertEqual(change.action, .delete)
        // Rien ne tourne : la phrase ne supprime rien.
        XCTAssertEqual(DuringShift.said("je suis pas au taf", facts: AppFacts(), now: now, calendar: cal), "je suis pas au taf")
        XCTAssertTrue(ask("j'ai cassé 3 verres").text.contains("retirer de ta paie"))
    }

    func testWhereThingsAre() {
        XCTAssertEqual(wish("mon badge est dans mon sac"), .memo("Mon badge est dans mon sac"))
    }
}
