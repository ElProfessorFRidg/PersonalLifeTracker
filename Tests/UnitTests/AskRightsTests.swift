import XCTest
@testable import PersonalLifeTracker

/// Les droits au taf, demandés comme on parle : une phrase, une source.
final class AskRightsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 13, 15, 0) }

    private func ask(_ question: String, kind: ContractKind = .cdi, hours: Double = 12, trialEnd: Date? = nil, birth: Date? = nil) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        let job: UUID = UUID()
        facts.contracts = [ContractFact(id: UUID(), kind: kind, start: makeDate(calendar, 2026, 9, 1, 0, 0), end: kind == .cdd ? makeDate(calendar, 2027, 6, 30, 0, 0) : nil,
                                        weeklyHours: hours, hourlyGross: 12.51, trialEnd: trialEnd, employerID: job, employerName: "Supérette", placeIDs: [])]
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 13, 14, 0), end: makeDate(calendar, 2027, 1, 13, 18, 0), activity: .work)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 12, 14, 0), end: makeDate(calendar, 2027, 1, 12, 18, 0))]
        return AskRules.answer(question, facts: facts, now: now, calendar: calendar, birth: birth) { (value: Double) -> String in "\(Int(value)) €" }
    }

    func testPayslipIsNotAnAmount() {
        for one in ["J'ai pas eu ma fiche de paie", "J'ai toujours pas reçu mon bulletin de salaire", "Ils m'ont pas donné ma fiche de paie"] {
            XCTAssertEqual(ask(one).message, .payslip, one)
        }
        XCTAssertNotEqual(ask("Ma fiche de paie est juste ?").message, .payslip)
        XCTAssertNotEqual(ask("Pourquoi j'ai pas été payé ?").message, .payslip)
    }

    func testNightDependsOnAge() {
        XCTAssertEqual(ask("J'ai 17 ans, je peux bosser la nuit ?").text, "Non, pas entre 22 h et 6 h.")
        XCTAssertEqual(ask("J'ai 15 ans, je peux bosser la nuit ?").text, "Non, pas entre 20 h et 6 h.")
        XCTAssertEqual(ask("J'ai le droit de bosser la nuit ?", birth: makeDate(calendar, 2010, 1, 1, 0, 0)).text, "Non, pas entre 22 h et 6 h.")
        XCTAssertNil(ask("J'ai 19 ans, je peux bosser la nuit ?").source)
    }

    func testRefusing() {
        XCTAssertTrue(ask("Je peux refuser des heures sup ?").text.contains("moins de 3 jours"))
        XCTAssertTrue(ask("Je peux refuser un créneau ?").text.contains("tes cours"))
        XCTAssertNil(ask("Je peux refuser des heures sup ?", hours: 35).source, "temps plein : pas de règle sûre")
    }

    func testBeingFiredDependsOnTheContract() {
        XCTAssertTrue(ask("On peut me virer ?").text.contains("vraie raison"))
        XCTAssertTrue(ask("On peut me virer ?", kind: .cdd).text.contains("faute grave"))
        XCTAssertTrue(ask("On peut me virer ?", trialEnd: makeDate(calendar, 2027, 1, 20, 0, 0)).text.contains("période d'essai"))
        XCTAssertEqual(ask("Je me suis fait virer").moduleID, "leaving_job")
    }

    func testEveryRuleHasItsPage() {
        for one in ["Je peux avoir deux jobs ?", "J'ai droit à combien de congés par an ?", "J'ai droit aux tickets resto ?", "Je dois déclarer mes revenus ?",
                    "Mon patron me crie dessus", "Je suis en stage, je suis payé combien ?", "J'ai pas eu ma fiche de paie"] {
            let answer: AskAnswer = ask(one)
            XCTAssertTrue(answer.source?.url.hasPrefix("https://www.") ?? false, one)
            XCTAssertTrue(answer.basis?.contains("À vérifier") ?? false, one)
        }
    }

    func testTheRestStillCounts() {
        XCTAssertEqual(ask("C'est quoi mon taux ?").text, "12 € brut de l'heure.")
        XCTAssertTrue(ask("Je dépasse mon contrat ?").basis?.contains("faites") ?? false)
        XCTAssertEqual(ask("Je peux partir plus tôt ?").text, "Tu finis à 18:00. Demande avant de partir.")
        XCTAssertNil(ask("Combien d'heures j'ai bossé cette semaine ?").source)
        XCTAssertNil(ask("Je bosse samedi ?").source)
    }

    func testBreakToday() {
        XCTAssertEqual(ask("J'ai une pause aujourd'hui ?").text, "Pas obligatoire : t'as 4 h de taf.")
    }

    func testLatePay() {
        XCTAssertEqual(ask("Je suis payé en retard").message, .pay)
        XCTAssertEqual(ask("Je suis en retard").message, .late)
        XCTAssertEqual(ask("Je peux avoir ma paie en avance ?").message, .advance)
    }

    func testTheApp() {
        XCTAssertEqual(ask("Comment je change le thème ?").page, .settings)
        XCTAssertEqual(ask("Comment j'ajoute un lieu ?").page, .places)
        XCTAssertEqual(ask("Tu gardes mes données où ?").page, .backup)
    }
}

/// Les heures de nuit et le contrat, à part : ils lisent les sessions.
/// Tes jours : libres, ouvertures, fermetures, cours compris.
final class AskFreeDaysTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 13, 15, 0) }

    private func shift(_ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: makeDate(calendar, 2027, 1, day, from, 0), end: makeDate(calendar, 2027, 1, day, to, 0), activity: .work)
    }

    private func ask(_ question: String, classes: [ClassSlot] = [], school: SchoolBreak? = nil) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(calendar, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 10, trialEnd: nil, employerID: nil, employerName: "Supérette", placeIDs: [])]
        facts.shifts = [shift(14, 8, 12), shift(16, 14, 22), shift(19, 8, 12), shift(20, 12, 16)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 5, 14, 0), end: makeDate(calendar, 2027, 1, 5, 18, 0)),
                          SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 9, 12, 0), end: makeDate(calendar, 2027, 1, 9, 18, 0))]
        return AskRules.answer(question, facts: facts, now: now, calendar: calendar, classes: classes, school: school) { (value: Double) -> String in "\(Int(value)) €" }
    }

    func testTwoFreeDaysInARow() {
        XCTAssertEqual(ask("Quand est-ce que j'ai deux jours de repos d'affilée ?").text, "Du dimanche 17 janvier au lundi 18 janvier, 2 jours libres.")
        XCTAssertEqual(ask("Quand j'ai 3 jours libres d'affilée ?").text, "Pas 3 jours libres d'affilée d'ici mercredi 20 janvier.")
        let lesson: ClassSlot = ClassSlot(subject: "Maths", start: makeDate(calendar, 2027, 1, 18, 9, 0), end: makeDate(calendar, 2027, 1, 18, 10, 0), placeUID: nil)
        XCTAssertTrue(ask("Quand est-ce que j'ai deux jours de repos d'affilée ?", classes: [lesson]).text.hasPrefix("Pas 2"), "un cours occupe la journée")
    }

    func testLazyMorning() {
        XCTAssertEqual(ask("Je peux faire la grasse mat demain ?").text, "Non. Taf à 08:00.")
        XCTAssertEqual(ask("Je peux faire la grasse mat samedi ?").text, "Oui. Taf à 14:00.")
        XCTAssertEqual(ask("C'est quand ma prochaine grasse mat ?").text, "Vendredi 15 janvier.")
    }

    func testOpeningAndClosing() {
        XCTAssertTrue(ask("Je fais l'ouverture demain ?").text.hasPrefix("Oui, jeudi 14 janvier"))
        XCTAssertTrue(ask("Je fais la fermeture demain ?").text.hasPrefix("Non, jeudi 14 janvier"))
        XCTAssertTrue(ask("C'est quand ma prochaine fermeture ?").text.hasPrefix("Samedi 16 janvier"))
    }

    func testWorkedDaysAndPayPerDay() {
        XCTAssertEqual(ask("J'ai travaillé quels jours la semaine dernière ?").text, "Mardi, samedi.")
        XCTAssertEqual(ask("Combien je gagne par jour ?").text, "Environ 50 € brut, pour 5 h.")
    }

    func testMovingHolidaysAndSchool() {
        XCTAssertTrue(ask("Je bosse à Pâques ?").text.contains("28 mars"))
        XCTAssertTrue(ask("Je bosse le lundi de Pâques ?").text.contains("29 mars"))
        let winter: SchoolBreak = SchoolBreak(id: "h", name: "Vacances d'hiver", zone: "A", startDay: "2027-02-13", endDay: "2027-02-28")
        XCTAssertEqual(ask("C'est quand les prochaines vacances ?", school: winter).text, "Samedi 13 février, dans 31 jours.")
        XCTAssertFalse(ask("C'est quand les prochaines vacances ?").text.contains("février"))
        XCTAssertEqual(ask("C'est quand mon prochain contrôle ?").moduleID, "homework")
    }
}

/// La vie au taf : chaque question a sa réponse, et les phrases voisines gardent la leur.
final class AskWorkdayTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 13, 15, 0) }

    private func ask(_ question: String, hours: Double = 12, end: Date? = nil) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: end == nil ? .cdi : .cdd, start: makeDate(calendar, 2026, 9, 1, 0, 0), end: end, weeklyHours: hours, hourlyGross: 12.51, trialEnd: nil,
                                        employerID: nil, employerName: "Supérette", placeIDs: [])]
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 16, 14, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0), activity: .work)]
        return AskRules.answer(question, facts: facts, now: now, calendar: calendar) { (value: Double) -> String in "\(Int(value)) €" }
    }

    func testEachQuestionHasItsPage() {
        let pages: [(String, String)] = [
            ("Je suis en arrêt je peux sortir ?", "F12415"), ("Je dois rattraper mes heures ?", "F125"), ("On peut m'appeler pendant mon repos ?", "F20873"),
            ("Le temps d'habillage est payé ?", "F18211"), ("Je suis payé si le magasin ferme ?", "F13898"), ("Je peux porter un short au taf ?", "A18391"),
            ("Mon patron peut lire mes messages ?", "cnil.fr"), ("Je peux m'asseoir à la caisse ?", "LEGIARTI000018532161"), ("Je peux travailler pendant mes congés ?", "LEGIARTI000039348464"),
            ("Mon patron peut me prévenir la veille ?", "F876")]
        for (question, page) in pages {
            let answer: AskAnswer = ask(question)
            XCTAssertTrue(answer.source?.url.contains(page) == true, question)
            XCTAssertTrue(answer.basis?.contains("À vérifier") == true, question)
        }
    }

    func testImposedHoursDependOnTheContract() {
        XCTAssertTrue(ask("On peut m'imposer des heures sup ?").text.contains("3 jours avant"))
        XCTAssertTrue(ask("On peut m'imposer des heures sup ?", hours: 35).text.hasPrefix("En principe oui"))
    }

    func testMissingHoursAreNotGroceries() {
        for one in ["Il manque des heures sur ma paie", "Il me manque 3 heures sur ma fiche de paie"] {
            XCTAssertEqual(ask(one).message, .pay, one)
            XCTAssertNil(Groceries.typed(one), one)
        }
        XCTAssertNotNil(Groceries.typed("Il manque du lait"))
    }

    func testSummerJobReadsTheContract() {
        XCTAssertEqual(ask("Je peux garder mon job l'été ?").text, "Oui, ton contrat n'a pas de fin.")
        XCTAssertTrue(ask("Je peux garder mon job l'été ?", end: makeDate(calendar, 2027, 6, 30, 0, 0)).text.contains("30 juin"))
    }

    func testNeighboursKeepTheirAnswer() {
        XCTAssertTrue(ask("Je peux sortir vendredi ?").text.contains("Oui"))
        XCTAssertEqual(ask("Mes heures sup sont payées ?").moduleID, "pay")
        XCTAssertNil(ask("Je finis à quelle heure ?").source)
        XCTAssertNil(ask("J'ai droit à combien de jours de congé ?").source?.url.contains("LEGIARTI000039348464") == true ? "volé" : nil)
    }
}

final class AskNightTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    func testNightHoursAreCounted() {
        let now: Date = makeDate(calendar, 2027, 1, 20, 12, 0)
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 12, 18, 0), end: makeDate(calendar, 2027, 1, 12, 23, 0)),
                          SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 13, 5, 0), end: makeDate(calendar, 2027, 1, 13, 10, 0)),
                          SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 15, 22, 0), end: makeDate(calendar, 2027, 1, 16, 2, 30)),
                          SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 18, 9, 0), end: makeDate(calendar, 2027, 1, 18, 17, 0))]
        func ask(_ question: String) -> String { return AskRules.answer(question, facts: facts, now: now, calendar: calendar) { (value: Double) -> String in "\(Int(value)) €" }.text }
        XCTAssertEqual(ask("J'ai fait combien de nuits ce mois-ci ?"), "7 h 30 de nuit ce mois-ci, sur 2 soirs.")
        XCTAssertEqual(ask("Je bosse combien d'heures la nuit ?"), "7 h 30 de nuit ce mois-ci, sur 2 soirs.")
        XCTAssertEqual(ask("Combien d'heures de nuit le mois dernier ?"), "Aucune heure de nuit le mois dernier.")
    }

    func testUnsignedContract() {
        let now: Date = makeDate(calendar, 2027, 1, 20, 12, 0)
        func ask(_ question: String, hours: Double) -> AskAnswer {
            var facts: AppFacts = AppFacts()
            facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(calendar, 2026, 9, 1, 0, 0), end: nil, weeklyHours: hours, hourlyGross: 12.51, trialEnd: nil,
                                            employerID: nil, employerName: "Supérette", placeIDs: [])]
            return AskRules.answer(question, facts: facts, now: now, calendar: calendar) { (value: Double) -> String in "\(Int(value)) €" }
        }
        XCTAssertTrue(ask("J'ai pas signé de contrat", hours: 12).text.contains("doit être écrit"))
        XCTAssertTrue(ask("J'ai pas signé de contrat", hours: 35).text.contains("temps plein"))
        XCTAssertNil(ask("Mon contrat finit quand ?", hours: 12).source)
        XCTAssertNil(ask("Il me reste combien d'heures dans mon contrat ?", hours: 12).source)
    }
}
