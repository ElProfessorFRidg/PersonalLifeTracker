import XCTest
@testable import PersonalLifeTracker

final class AskReadingTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func facts(running: Bool = false) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: nov16(9, 0), end: nov16(13, 0)), SessionFact(activity: .work, start: nov17(14, 0), end: running ? nil : nov17(18, 10))]
        return facts
    }

    private func read(_ text: String, running: Bool = false) -> AskReading {
        return AskReading.read(text, facts: facts(running: running), categories: ["Repas"], subjects: ["Maths"], now: nov17(20, 0), calendar: calendar)
    }

    func testAPastSentenceCorrects() {
        for text in ["j'ai fini à 19h", "J'ai bossé de 9h à 14h hier", "ajoute 30 minutes", "enlève la session d'hier", "c'était des courses", "note : gros rush", "hier 9h-14h"] {
            guard case .correction(let result) = read(text) else { XCTFail("Pas une correction : \(text)"); continue }
            if case .failure = result { XCTFail("Pas lue : \(text)") }
        }
    }

    func testCorrectionsInEverydayWords() {
        func summary(_ text: String) -> String? {
            guard case .correction(.change(let change)) = read(text) else { return nil }
            return change.summary
        }
        XCTAssertEqual(summary("fini 18h"), "Je mets la fin de ta session de taf du mardi 17 novembre à 18:00 ?")
        XCTAssertEqual(summary("j'ai débauché à 18h"), "Je mets la fin de ta session de taf du mardi 17 novembre à 18:00 ?")
        XCTAssertEqual(summary("j'ai fait 14h-19h aujourd'hui"), "Je mets ta session de taf du mardi 17 novembre de 14:00 à 19:00 ?")
        XCTAssertEqual(summary("pause de 20 min hier"), "J'ajoute une pause de 20 min à ta session du lundi 16 novembre ?")
        XCTAssertEqual(summary("j'ai bossé de 2h à 6h cet aprem"), "Je mets ta session de taf du mardi 17 novembre de 14:00 à 18:00 ?")
        // Sans créneau prévu, un retard n'a pas d'heure de départ.
        XCTAssertNil(summary("je suis arrivé en retard de 10 min"))
        for text in ["pause", "fini", "j'ai fait combien hier"] { XCTAssertNil(summary(text), text) }
    }

    func testOrdersAndNotesStayWishes() {
        XCTAssertEqual(read("j'ai fini", running: true), .wish(.stop), "Sans heure, c'est maintenant")
        XCTAssertEqual(read("pourboire 14"), .wish(.tip(cents: 1400)))
        XCTAssertEqual(read("repas 8,50"), .wish(.expense(cents: 850, category: "Repas")))
        XCTAssertEqual(read("mitose = division d'une cellule"), .wish(.flashcard(front: "mitose", back: "division d'une cellule")))
        XCTAssertEqual(read("fiche : dog = chien"), .wish(.flashcard(front: "dog", back: "chien")))
        guard case .wish(.slots) = read("samedi 14h 18h") else { return XCTFail("Un créneau à venir va au planning") }
        guard case .wish(.homework) = read("maths ex 12 pour jeudi") else { return XCTFail("Un devoir") }
    }

    func testQuestionsStayQuestions() {
        for text in ["Combien j'ai bossé hier ?", "j'ai bossé combien hier", "J'ai quoi demain ?", "je finis à quelle heure", "mon planning de la semaine prochaine", "C'est quand la paie ?"] {
            XCTAssertEqual(read(text), .question, text)
        }
        for text in AskRules.suggestions { XCTAssertEqual(read(text), .question, text) }
    }

    /// Les questions de la vraie vie : une réponse, et l'écran qui la règle.
    func testRealLifeQuestionsLeadSomewhere() {
        var known: AppFacts = facts()
        known.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2026, 9, 7, 0, 0), weeklyHours: 13, hourlyGross: 12.51)]
        func said(_ text: String, birth: Date? = nil) -> AskAnswer {
            let answer: AskAnswer = AskRules.answer(text, facts: known, now: nov17(12, 0), calendar: calendar, birth: birth, money: { "\($0) €" })
            return AskTopics.orClosest(answer, question: text)
        }
        let wanted: [(String, String)] = [
            ("J'ai droit à la mutuelle ?", "job_perks"), ("C'est quoi le CPF ?", "job_perks"), ("Quand est ma visite médicale ?", "job_perks"),
            ("J'ai droit à des jours de révision ?", "job_perks"), ("Je suis malade, je fais quoi ?", "work_messages"), ("Combien je touche si je suis malade ?", "leave"),
            ("Comment je démissionne ?", "leaving_job"), ("J'ai droit au chômage ?", "leaving_job"), ("Je suis en retard", "work_messages"),
            ("J'ai eu un accident au taf", "work_messages"), ("Combien je touche après un accident ?", "leave"), ("Ils me doivent combien ?", "pay"), ("Je vais payer des impôts ?", "tax_threshold"),
            ("C'est légal de bosser 7 jours ?", "rest_alert"), ("J'ai droit à une pause ?", "breaks"), ("Fais mon CV", "experience_log"),
            ("Mon patron veut que je vienne dimanche", "last_minute_offer"), ("Qui bosse avec moi vendredi ?", "team_swaps"), ("Je dois faire les courses", "shopping_list"),
            ("Combien j'ai mis de côté ?", "savings"), ("Je rentre à quelle heure ?", "going_home")
        ]
        for (text, id) in wanted {
            XCTAssertEqual(said(text).moduleID, id, text)
            XCTAssertTrue(said(text).understood, text)
        }
        XCTAssertEqual(said("J'ai eu un accident au taf").message, .accident)
        XCTAssertEqual(said("J'ai droit à une pause ?", birth: makeDate(calendar, 2009, 5, 1, 0, 0)).text, "30 minutes au moins, dès 4 h 30 de taf.")
        // Pas compris, mais un écran en parle.
        XCTAssertEqual(said("Un échange de créneaux, t'en penses quoi ?").moduleID, "shift_swaps")
        XCTAssertFalse(said("Un échange de créneaux, t'en penses quoi ?").understood)
        XCTAssertEqual(said("Comment j'échange mon créneau ?").example, "j'échange samedi contre dimanche")
        // Ce que tu as fait se compte toujours.
        XCTAssertNil(said("Combien j'ai bossé ce mois-ci ?").moduleID)
        XCTAssertEqual(said("Il fait beau ?").text, "J'ai pas la météo.")
        XCTAssertEqual(said("Combien j'ai mangé ?"), AskRules.unknown)
    }

    func testMoreRealLifeQuestions() {
        var known: AppFacts = AppFacts()
        known.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2026, 9, 7, 0, 0), weeklyHours: 13, hourlyGross: 12.51)]
        known.sessions = [SessionFact(activity: .work, start: makeDate(calendar, 2026, 12, 5, 18, 0), end: makeDate(calendar, 2026, 12, 6, 0, 30)),
                          SessionFact(activity: .work, start: makeDate(calendar, 2026, 12, 6, 9, 0), end: makeDate(calendar, 2026, 12, 6, 13, 0)),
                          SessionFact(activity: .work, start: makeDate(calendar, 2026, 11, 3, 13, 0), end: makeDate(calendar, 2026, 11, 3, 23, 0))]
        known.shifts = [ShiftFact(start: makeDate(calendar, 2026, 12, 18, 14, 0), end: makeDate(calendar, 2026, 12, 18, 20, 0), activity: .work)]
        func said(_ text: String) -> AskAnswer {
            return AskRules.answer(text, facts: known, now: makeDate(calendar, 2026, 12, 16, 15, 0), calendar: calendar, money: { "\($0) €" })
        }
        XCTAssertEqual(said("Combien de week-ends j'ai bossé ?").text, "1 week-end travaillé cette année.")
        XCTAssertEqual(said("Quand est-ce que j'ai fini le plus tard ?").text, "00:30, le samedi 5 décembre.")
        XCTAssertEqual(said("Je suis au SMIC ?").text, "Oui, pile au SMIC.")
        XCTAssertEqual(said("Combien je gagne si je bosse 4h de plus ?").text, "Environ 50,04\u{00A0}€ brut de plus.")
        // 13 h par semaine à 12,51 € : le contrat, pas le mois en cours.
        XCTAssertTrue(said("Je gagne combien par mois ?").text.hasPrefix("Environ 704"))
        XCTAssertEqual(said("Je fais combien d'heures vendredi ?").text, "6 h de taf prévues vendredi 18 décembre.")
        XCTAssertEqual(said("Je peux avoir un acompte ?").message, .advance)
        XCTAssertEqual(said("Comment je change l'icône ?").page, .settings)
        XCTAssertEqual(said("Comment j'importe mon planning ?").page, .planningImport)
        XCTAssertEqual(said("Je suis en période d'essai ?").page, .employment)
        XCTAssertFalse(said("J'ai cours demain ?").text.contains("ce mois-ci"))
    }

    func testTheRightScreenFollowsTheAnswer() {
        let all: Set<String> = Set(ModuleCatalog.themeByID.keys)
        XCTAssertEqual(AskLinks.module("Je me lève à quelle heure demain ?", active: all), "wake_alarm")
        XCTAssertEqual(AskLinks.module("C'est quand la paie ?", active: all), "pay_date")
        XCTAssertEqual(AskLinks.module("Combien je vais gagner ce mois-ci ?", active: all), "month_forecast")
        XCTAssertEqual(AskLinks.module("Je pose mes congés quand ?", active: all), "leave")
        XCTAssertNil(AskLinks.module("Je pose mes congés quand ?", active: []))
        XCTAssertNil(AskLinks.module("J'ai quoi demain ?", active: all))
    }

    /// Le jour passé et ses heures, sans verbe. Déjà noté : ça ne part pas au planning de la semaine d'après.
    func testAPastDayWithoutAVerb() {
        func summary(_ text: String) -> String? {
            guard case .correction(.change(let change)) = read(text) else { return nil }
            return change.summary
        }
        let added: String = "J'ajoute une session de taf le jeudi 12 novembre, de 09:00 à 12:00 ?"
        for text in ["12 novembre 9h-12h", "jeudi 12 9h-12h", "12/11 9h-12h", "le 12 novembre 9h-12h"] { XCTAssertEqual(summary(text), added, text) }
        XCTAssertEqual(summary("hier 3h30"), "Je mets la fin de ta session de taf du lundi 16 novembre à 12:30 ?")
        XCTAssertEqual(summary("j'ai fait hier 3h30"), summary("hier 3h30"))
        for text in ["j'ai fait 9h-13h lundi", "j'ai bossé 9h 13h lundi"] {
            if case .wish(let wish) = read(text) { XCTFail("\(text) : \(wish)") }
        }
        if case .correction = read("j'ai fait ton planning : lundi 9h-13h") { XCTFail("un message du taf") }
        XCTAssertNil(summary("20 novembre 9h-12h"))
    }

    func testWhatIsLeftToConfirm() {
        var some: AppFacts = facts()
        XCTAssertEqual(AskRules.answer("confirme hier", facts: some, now: nov17(20, 0), calendar: calendar, money: { "\(Int($0)) €" }).text, "Rien à confirmer, tout est compté.")
        some.sessions[0].isConfirmed = false
        XCTAssertEqual(AskRules.answer("sessions à confirmer", facts: some, now: nov17(20, 0), calendar: calendar, money: { "\(Int($0)) €" }).text, "1 session à confirmer.")
    }

    /// « J'ai commencé à 9h » le lendemain, rien ne tourne : une session qui part de 9 h, pas celle d'hier.
    func testAStartNobodyClocked() {
        let morning: Date = makeDate(calendar, 2026, 11, 18, 11, 0)
        func change(_ text: String, now: Date) -> VoiceChange? {
            guard case .correction(.change(let one)) = AskReading.read(text, facts: facts(), categories: [], subjects: [], now: now, calendar: calendar) else { return nil }
            return one
        }
        let nine: Date = makeDate(calendar, 2026, 11, 18, 9, 0)
        for text in ["j'ai commencé à 9h", "ce matin j'ai commencé à neuf heures", "j'ai commencé à travailler à 9 heures"] {
            XCTAssertEqual(change(text, now: morning)?.action, .begin(start: nine, activity: .work), text)
        }
        // Une heure pas encore passée, un jour nommé, une session déjà faite aujourd'hui : l'ancienne lecture.
        for (text, now) in [("j'ai commencé à 14h", morning), ("hier j'ai commencé à 9h", morning), ("j'ai commencé à 13h", nov17(20, 0))] {
            if case .begin? = change(text, now: now)?.action { XCTFail(text) }
        }
    }

    func testSmallTypos() {
        let fixed: [(String, String)] = [
            ("resto 12e50", "resto 12,50 €"), ("resto 12€50", "resto 12,50 €"), ("pourboir 5", "pourboire 5"), ("achete du pain", "acheter du pain"),
            ("le ciné m'a coûté 9€", "ciné 9€"), ("ça m'a coûté 20 euros", "dépense 20 euros"), ("combien ça m'a coûté", "combien ça m'a coûté"),
            ("prends du repos", "prends du repos"), ("bus 38 12e arrondissement", "bus 38 12e arrondissement"), ("mets-moi en congé du 8 au 12", "en congé du 8 au 12"),
            ("tu peux me noter que j'ai dépensé 15 €", "j'ai dépensé 15 €"), ("je suis bien arrivé", "je suis arrivé"), ("pourboires du mois", "combien de pourboires ce mois-ci")
        ]
        for (typed, read) in fixed { XCTAssertEqual(QuickTyping.fixed(typed), read, typed) }
    }

    /// « La semaine prochaine » parle de cette semaine-là, pas des trois jours qui viennent.
    func testFreeDaysOfThatWeek() {
        func turned(_ text: String) -> String { return AskReading.turned(DonneesText.words(text)).joined(separator: " ") }
        for text in ["quel jour je suis libre la semaine prochaine ?", "je suis libre quand la semaine prochaine ?", "quels jours je bosse pas la semaine prochaine ?"] {
            XCTAssertEqual(turned(text), "mes jours libres la semaine prochaine", text)
        }
        XCTAssertEqual(turned("je suis libre quels jours en février ?"), "combien de jours libres en fevrier")
        XCTAssertEqual(turned("colle mon planning"), "importer mon planning")
        XCTAssertEqual(turned("on se voit samedi ?"), "t es dispo samedi")
        XCTAssertEqual(turned("j'ai combien de pause samedi ?"), "j ai droit a une pause samedi")
        // Un soir garde sa réponse à lui.
        XCTAssertEqual(turned("quels soirs je suis libre la semaine prochaine ?"), "quels soirs je suis libre la semaine prochaine")
    }

    func testMoneyComingIn() {
        func answer(_ text: String) -> AskAnswer { return AskRules.answer(text, facts: facts(), now: nov17(20, 0), calendar: calendar, money: { "\(Int($0.rounded())) €" }) }
        XCTAssertEqual(answer("mamie m'a donné 50 euros").moduleID, "until_payday")
        XCTAssertEqual(answer("supprime le dernier frais").moduleID, "expenses")
        XCTAssertEqual(answer("je finis dans une demi-heure").text, "Ça fera 20:30.")
        XCTAssertEqual(QuickTyping.fixed("ajoute 50 euros à mon objectif voyage"), "j'ai mis 50 euros de côté pour voyage")
    }

    func testEverySaturday() {
        var facts: AppFacts = self.facts()
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: 12, hourlyGross: 12)]
        let answer: AskAnswer = AskRules.answer("si je bosse tous les samedis je gagne combien", facts: facts, now: nov17(20, 0), calendar: calendar, money: { "\(Int($0.rounded())) €" })
        XCTAssertTrue(answer.text.contains("par mois") && answer.text.contains("chaque samedi"), answer.text)
        XCTAssertFalse(AskRules.answer("c'est quoi mon salaire net", facts: facts, now: nov17(20, 0), calendar: calendar, money: { "\(Int($0.rounded())) €" }).basis?.hasPrefix("Lexique") ?? false)
    }
}
