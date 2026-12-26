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

    /// Les papiers et les sous du dernier jour, le 13e mois, les jobs d'été.
    func testLeavingAndBonuses() {
        XCTAssertTrue(ask("solde de tout compte").text.hasPrefix("Tout ce que ton taf te verse"))
        XCTAssertTrue(ask("Je suis obligé de signer le solde de tout compte ?").text.hasPrefix("T'es pas obligé"))
        XCTAssertEqual(ask("attestation France Travail").moduleID, "leaving_job")
        XCTAssertTrue(ask("Mes congés à la fin du CDD ?", kind: .cdd).text.contains("10 %"))
        XCTAssertFalse(ask("Mes congés pas pris si je pars ?").text.contains("10 %"))
        for one in ["13e mois", "J'ai droit à une prime de fin d'année ?", "la prime de Noël est obligatoire ?"] { XCTAssertTrue(ask(one).text.hasPrefix("Pas obligatoire"), one) }
        for one in ["solde de tout compte", "13e mois", "Je peux bosser pendant les vacances ?"] { XCTAssertNotNil(ask(one).source, one) }
        XCTAssertEqual(ask("J'ai 15 ans, je peux bosser pendant les vacances ?").text, "Oui, si elles durent 14 jours ou plus, et la moitié au maximum.")
        XCTAssertEqual(ask("J'ai 13 ans, je peux bosser pendant les vacances ?").text, "Pas avant 14 ans.")
        XCTAssertEqual(ask("Je peux bosser pendant les vacances ?").text, "Oui, dès 16 ans, avec l'accord de tes parents.")
        XCTAssertEqual(ask("Je dois déclarer ?").moduleID, "tax_threshold")
    }

    func testSchoolWordsThatMissSomething() {
        XCTAssertEqual(ask("j'ai une interro demain").text, "De quoi ? Dis « interro de maths demain ».")
        XCTAssertEqual(ask("mon prof est absent").text, "Lequel ? Dis « prof de maths absent ».")
        XCTAssertEqual(ask("C'est quand la rentrée ?").moduleID, "school_calendar")
        let winter: SchoolBreak = SchoolBreak(id: "h", name: "Vacances d'hiver", zone: "A", startDay: "2027-02-13", endDay: "2027-02-28")
        let back: AskAnswer = AskRules.answer("C'est quand la rentrée ?", facts: AppFacts(), now: now, calendar: calendar, school: winter) { "\($0)" }
        XCTAssertEqual(back.text, "Lundi 1er mars.")
        XCTAssertEqual(back.basis, "Après : vacances d'hiver.")
    }

    func testWhenItGoesWrong() {
        XCTAssertTrue(ask("On m'accuse de vol").text.hasPrefix("Une sanction s'écrit"))
        XCTAssertTrue(ask("Je suis convoqué à un entretien disciplinaire").understood)
        XCTAssertEqual(ask("Ils peuvent fouiller mon sac ?").text, "Pas sans te prévenir, ni sans ton accord.")
        XCTAssertTrue(ask("Mon chef peut ouvrir mon casier ?").text.contains("règlement intérieur"))
        XCTAssertTrue(ask("Je peux bosser à 17 ans ?").text.contains("35 h par semaine"))
        XCTAssertTrue(ask("Je peux bosser à 15 ans ?").text.hasPrefix("Pendant les vacances"))
        XCTAssertEqual(ask("Mon planning a changé sans prévenir").moduleID, "notice_check")
        XCTAssertEqual(ask("J'ai pas eu mon planning").message, .schedule)
        XCTAssertEqual(ask("J'ai un exam pendant mon taf").message, .dayOff)
        XCTAssertEqual(ask("Prime de fin de contrat").moduleID, "leaving_job")
        XCTAssertTrue(ask("Différence CDD CDI").text.hasPrefix("Un CDD a une date de fin"))
        XCTAssertTrue(ask("J'ai oublié mon badge").understood)
    }

    func testMoreShortAsks() {
        XCTAssertTrue(ask("il manque 20 euros dans ma caisse").text.hasPrefix("Ça arrive"))
        XCTAssertEqual(ask("préviens mon chef").moduleID, "work_messages")
        XCTAssertEqual(ask("j'ai pas pris ma pause").moduleID, "breaks")
        XCTAssertEqual(ask("supprime mon lieu").page, .places)
        XCTAssertEqual(ask("c'est quoi les nouveautés").page, .settings)
        XCTAssertEqual(ask("mode vacances").moduleID, "vacation_mode")
        XCTAssertEqual(ask("change mon contrat").page, .employment)
        XCTAssertTrue(ask("Combien je gagne par semaine ?", hours: 12).text.contains("12 h de ton contrat"), ask("Combien je gagne par semaine ?", hours: 12).text)
    }

    func testPlanningAndMoneyInShort() {
        for one in ["Je fais une pause de combien ?", "Combien de temps ma pause ?", "J'ai combien de temps pour manger ?"] { XCTAssertEqual(ask(one).moduleID, "breaks", one) }
        XCTAssertEqual(ask("Qui ouvre demain ?").moduleID, "team_swaps")
        XCTAssertEqual(ask("Ma note en maths").moduleID, "grades")
        XCTAssertEqual(ask("Mes pourboires ce mois").moduleID, "tips")
        XCTAssertEqual(ask("Ma paie est bonne ?").moduleID, "payslip_check")
        XCTAssertFalse(ask("Bac dans combien de temps ?").text.contains("Tape tes notes"))
    }

    /// S'asseoir, le Navigo, la pause d'une journée de 6 h, les cotisations.
    func testEverydayRights() {
        XCTAssertTrue(ask("Je peux m'asseoir ?").text.hasPrefix("Ton taf doit mettre un siège"))
        XCTAssertNotNil(ask("J'ai le droit d'être assis à la caisse ?").source)
        XCTAssertEqual(ask("Navigo remboursé ?", hours: 35).text, "Oui, la moitié de ton abonnement au moins.")
        XCTAssertTrue(ask("Mon transport est remboursé ?", hours: 12).text.contains("réduite selon tes heures"))
        XCTAssertEqual(ask("Je bosse 6h, j'ai une pause ?").text, "Oui, 20 minutes au moins.")
        XCTAssertEqual(ask("Je bosse 5h, j'ai droit à une pause ?").text, "Pas obligatoire.")
        XCTAssertEqual(ask("J'ai 17 ans, je bosse 5h, j'ai une pause ?").text, "Oui, 30 minutes au moins.")
        XCTAssertEqual(ask("On me parle mal").moduleID, "notes")
        XCTAssertEqual(ask("Pourquoi mon net est plus bas ?").moduleID, "pay")
        XCTAssertEqual(ask("Je veux partir").moduleID, "leaving_job")
        XCTAssertEqual(ask("Je veux changer de job").moduleID, "job_hunt")
        XCTAssertTrue(ask("Je veux une augmentation").text.hasPrefix("Payé au SMIC"))
        XCTAssertTrue(ask("aide au logement").text.contains("caf.fr"))
        XCTAssertEqual(ask("20 min de pause").moduleID, "breaks")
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

    func testClockOfAPastDay() {
        XCTAssertEqual(ask("J'ai fini à quelle heure samedi ?").text, "18:00.")
        XCTAssertEqual(ask("Je suis arrivé à quelle heure mardi 5 ?").text, "14:00.")
        XCTAssertEqual(ask("J'ai commencé à quelle heure hier ?").text, "Rien de noté en taf mardi 12 janvier.")
    }

    func testWhatIfIWork() {
        XCTAssertEqual(ask("Combien je vais toucher si je bosse samedi ?").text, "Environ 80 € brut samedi 16 janvier, pour 8 h.")
        XCTAssertEqual(ask("Combien je gagne si je bosse dimanche ?").text, "Environ 60 € brut dimanche 17 janvier, pour 6 h.")
    }

    func testFreeWeekendEndAndHoliday() {
        XCTAssertEqual(ask("Quel est mon prochain week-end libre ?").text, "Aucun d'ici mercredi 20 janvier.")
        XCTAssertEqual(ask("Je finis dans combien de temps ?").text, "Rien de prévu en taf aujourd'hui.")
        XCTAssertEqual(ask("Est-ce que demain est férié ?").text, "Non.")
        XCTAssertEqual(ask("Le 1er mai est férié ?").text, "Oui : Fête du Travail.")
        XCTAssertTrue(ask("Je suis dispo quand la semaine prochaine ?").text.contains("jours libres"))
        XCTAssertEqual(ask("Combien de fois j'ai été en retard ?").moduleID, "delay_log")
        XCTAssertEqual(ask("Est-ce que j'ai oublié de noter des heures ?").moduleID, "missing_hours")
        XCTAssertEqual(ask("Combien d'heures entre deux shifts ?").moduleID, "short_night")
        XCTAssertEqual(ask("Combien coûte un repas au taf ?").moduleID, "expenses")
        XCTAssertTrue(ask("Combien j'ai gagné depuis que je bosse ici ?").text.contains("depuis le mardi 5 janvier"))
    }

    func testUsualWeek() {
        var facts: AppFacts = AppFacts()
        for week in 0..<5 {
            let monday: Date = calendar.date(byAdding: .day, value: -7 * week, to: makeDate(calendar, 2027, 1, 12, 0, 0)) ?? now
            facts.sessions.append(SessionFact(activity: .work, start: monday.addingTimeInterval(14 * 3_600 + Double(week) * 60), end: monday.addingTimeInterval(18 * 3_600)))
        }
        facts.sessions.append(SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 9, 8, 0), end: makeDate(calendar, 2027, 1, 9, 12, 0)))
        let answer: AskAnswer = AskRules.answer("C'est quoi ma semaine type ?", facts: facts, now: now, calendar: calendar) { (value: Double) -> String in "\(Int(value)) €" }
        XCTAssertEqual(answer.text, "Mardi : 14:00 à 18:00", "le samedi isolé ne compte pas")
    }

    func testPointsToTheRightTool() {
        for (question, id) in [("Qui peut me remplacer samedi ?", "team_swaps"), ("Y a qui aujourd'hui ?", "team_swaps"), ("Mon patron me doit combien ?", "pay"), ("Combien il me reste à la fin du mois ?", "month_forecast"),
                               ("Combien me coûte mon trajet ?", "travel_cost"), ("Quand j'aurai assez pour ma moto ?", "savings"), ("Faut que j'achète quoi ?", "shopping_list"), ("C'est quoi mon code de vestiaire ?", "place_memos"),
                               ("J'ai combien de moyenne en maths ?", "grades"), ("J'ai quoi comme devoirs ?", "homework"), ("C'est quoi ma semaine type ?", "pattern_detection")] {
            XCTAssertEqual(ask(question).moduleID, id, question)
        }
        XCTAssertEqual(ask("On est quelle semaine ?").text, "Semaine 2, paire.")
        XCTAssertTrue(ask("Résume mon mois").understood)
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

/// Un temps plein pose d'autres questions, et certaines ne sont pas des questions.
final class AskFullTimeTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func ask(_ question: String, hours: Double = 35, kind: ContractKind = .cdi) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(kind: kind, start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: hours, hourlyGross: 13)]
        return AskRules.answer(question, facts: facts, now: makeDate(calendar, 2027, 1, 20, 12, 0), calendar: calendar) { (value: Double) -> String in "\(Int(value)) €" }
    }

    func testRestDaysNeedMoreThanThirtyFiveHours() {
        XCTAssertTrue(ask("J'ai droit à des RTT ?").text.hasPrefix("Non"))
        XCTAssertTrue(ask("J'ai droit à des RTT ?", hours: 39).text.hasPrefix("Oui"))
        XCTAssertEqual(ask("RTT", hours: 39).source?.url.hasSuffix("F34151"), true)
    }

    func testMutualEndIsForPermanentContracts() {
        XCTAssertTrue(ask("Rupture conventionnelle").text.contains("15 jours"))
        XCTAssertTrue(ask("Je veux une rupture conventionnelle", kind: .cdd).text.hasPrefix("Pas pour ton contrat"))
    }

    /// 150 heures au SMIC du 1er janvier 2027, 12,51 €, arrondi au-dessus.
    func testAQuarterOfRetirement() {
        XCTAssertTrue(ask("Je cotise pour la retraite ?").text.contains("1877\u{00A0}€ brut en 2027"))
        XCTAssertFalse(ask("Combien d'heures au trimestre ?").text.contains("brut"))
    }

    func testRemoteWorkAndTax() {
        XCTAssertTrue(ask("Je peux bosser de chez moi ?").text.contains("peut refuser"))
        XCTAssertTrue(ask("C'est quoi le prélèvement à la source ?").text.contains("taux par défaut"))
    }

    /// Avant tout le reste, même avec un prix dans la phrase.
    func testGraveWordsComeFirst() {
        for text in ["J'ai envie de mourir", "J'ai des idées suicidaires", "Mon loyer de 600 euros me tue, je veux mourir"] { XCTAssertTrue(ask(text).text.contains("3114"), text) }
        XCTAssertTrue(ask("Burn out").basis?.contains("3114") == true)
        XCTAssertFalse(ask("Je suis mort").text.contains("3114"))
    }
}
