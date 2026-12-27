import XCTest
@testable import PersonalLifeTracker

/// « Comment je note… ? » : la phrase donnée doit vraiment marcher. Mercredi 13 janvier 2027, 11 h.
final class AskHowTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 11, 0) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(cal, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 12, trialEnd: nil, employerID: UUID(), employerName: "Supérette", placeIDs: [])]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 12, 13, 0), end: makeDate(cal, 2027, 1, 12, 17, 0))]
        return facts
    }

    private func ask(_ line: String) -> AskAnswer {
        return AskRules.answer(line, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testEveryExampleIsUnderstood() {
        let extra: [String] = ["mets 20 € de côté", "14 en maths", "j'arrive"]
        for example in AskHow.recipes.map({ $0.example }) + extra {
            let reading: AskReading = AskReading.read(example, facts: facts, categories: ["Repas"], subjects: ["Maths"], noted: NotedThings(), now: now, calendar: cal)
            XCTAssertNotEqual(reading, .question, example)
        }
    }

    func testEveryScreenExists() {
        let known: Set<String> = Set(ModuleRegistry.all.map { $0.id })
        XCTAssertEqual(AskHow.recipes.map { $0.moduleID }.filter { !known.contains($0) }, [])
    }

    func testTheRightSentence() {
        for (line, example) in [("Comment je note une dépense ?", "12 € kebab"), ("comment j'ajoute un rappel", "rappelle-moi d'appeler Léa demain 14h"), ("comment je corrige une heure ?", "hier j'ai fini à 18h"),
                                ("comment j'échange mon créneau ?", "j'échange samedi contre dimanche"), ("comment je note mes heures ?", "hier 14h-18h"), ("comment je note mes notes ?", "14 en maths"),
                                ("comment je mets de l'argent de côté ?", "mets 20 € de côté"), ("comment faire pour noter une pause", "30 min de pause hier")] {
            XCTAssertEqual(ask(line).example, example, line)
            XCTAssertEqual(ask(line).text, "Écris « \(example) ».", line)
        }
    }

    func testOtherHowsKeepTheirAnswer() {
        for line in ["comment je lis ma fiche de paie", "comment je démissionne ?", "comment je change mon prénom", "comment je pose un congé ?", "comment je supprime une session ?", "comment je préviens mon chef ?"] {
            XCTAssertNil(ask(line).example, line)
            XCTAssertTrue(ask(line).understood, line)
        }
        for line in ["comment s'appelle mon chef ?", "Qui est mon chef ?", "c'est qui ma manager"] {
            XCTAssertEqual(ask(line).moduleID, "work_contacts", line)
            XCTAssertEqual(ask(line).example, "mon chef s'appelle Karim", line)
        }
    }

    func testWhereIsIt() {
        for (line, id) in [("où je note mes pourboires ?", "tips"), ("où est l'emploi du temps ?", "school_timetable"), ("montre-moi mon récap", "recaps"), ("où je vois les stats ?", "recaps"), ("où sont mes notes ?", "notes"),
                           ("où je peux noter une dépense", "expenses")] {
            XCTAssertEqual(ask(line).moduleID, id, line)
        }
        XCTAssertEqual(ask("où je change mon adresse ?").page, .places)
        XCTAssertEqual(ask("où je mets mon contrat ?").page, .employment)
        XCTAssertTrue(ask("où je bosse demain ?").text.hasPrefix("Rien de prévu en taf"))
        for line in ["où est mon téléphone", "ouvre la porte", "où est ma mère"] { XCTAssertFalse(ask(line).understood, line) }
    }

    private func read(_ line: String) -> AskReading {
        return AskReading.read(line, facts: facts, categories: ["Repas"], subjects: ["Maths"], noted: NotedThings(), now: now, calendar: cal)
    }

    /// « Demain appeler la banque » : le jour d'abord. Le taf garde son planning.
    func testTheDayCanComeFirst() {
        for (line, text) in [("demain appeler la banque", "Appeler la banque"), ("samedi prendre la clé", "Prendre la clé"), ("le 20 rendre les livres", "Rendre les livres"), ("ce soir sortir les poubelles", "Sortir les poubelles")] {
            guard case .wish(.todo(let item)) = read(line) else { XCTFail(line); continue }
            XCTAssertEqual(item.text, text, line)
            XCTAssertNotNil(item.day, line)
        }
        for line in ["samedi finir à 18h", "samedi soir faire la fermeture", "demain faire 14h 18h", "samedi changer mon créneau avec Léa", "lundi demander un congé"] {
            if case .wish(.todo) = read(line) { XCTFail(line) }
        }
    }

    func testAMomentWithoutItsHour() {
        for (line, example) in [("dentiste mardi", "dentiste mardi 14h"), ("j'ai une réunion demain", "réunion demain 14h"), ("il y a une réunion le 20 janvier", "réunion le 20 janvier 14h"), ("ciné samedi", "ciné samedi 14h")] {
            XCTAssertEqual(ask(line).example, example, line)
            guard case .wish(.moment) = read(example) else { XCTFail(example); continue }
        }
        XCTAssertNil(ask("combien d'heures samedi ?").example)
        XCTAssertNil(ask("je bosse samedi ?").example)
    }

    func testWhereDoIStand() {
        for line in ["à combien je suis cette semaine ?", "je suis à combien ?", "à combien j'en suis là"] { XCTAssertEqual(ask(line).text, "4 h de taf cette semaine.", line) }
        XCTAssertEqual(ask("j'en suis à combien ce mois-ci ?").text, "4 h de taf ce mois-ci.")
        XCTAssertFalse(ask("je suis à combien en maths").text.contains("taf"))
        XCTAssertFalse(ask("combien je fais en moyenne ?").text.contains("maths"))
        XCTAssertTrue(ask("quand j'ai commencé ce taf ?").text.contains("septembre"))
        XCTAssertEqual(read("mon prochain dimanche off"), .question)
    }

    /// Les réponses qui citent une phrase la proposent aussi.
    func testAnAnswerLendsItsSentence() {
        func answer(_ text: String, _ basis: String? = nil) -> AskAnswer { return AskAnswer(text: text, basis: basis, understood: true) }
        XCTAssertEqual(answer("Aucun frais noté. Dis « repas 8,50 ».").phrase, "repas 8,50")
        XCTAssertEqual(answer("Rien de noté.", "Dis-moi « 14 en maths », je compte la suite.").phrase, "14 en maths")
        XCTAssertEqual(answer("J'ai pas son numéro. Dis « numéro de Karim 06… ».").phrase, "numéro de Karim 06")
        XCTAssertNil(answer("Tout est dans « Quoi de neuf », en bas des Réglages.").phrase)
        for line in ["combien je dépense en transport", "mes devoirs", "mon chef", "qui est mon chef ?"] {
            guard let phrase = ask(line).phrase else { continue }
            XCTAssertNotEqual(read(phrase), .question, line)
        }
    }

    func testThePayAndTheBadgeAreNoted() {
        for (line, cents) in [("j'ai reçu 480 €", 48_000), ("on m'a payé 480 euros", 48_000), ("j'ai été payé 612,40 €", 61_240)] {
            guard case .wish(.paid(let read)) = read(line) else { XCTFail(line); continue }
            XCTAssertEqual(read, cents, line)
        }
        for line in ["j'ai reçu 20 €", "j'ai reçu 480 messages", "on m'a payé 480 € au lieu de 520 €"] { if case .wish(.paid) = read(line) { XCTFail(line) } }
        guard case .wish(.memo(let memo)) = read("mon matricule c'est 88123") else { return XCTFail("matricule") }
        XCTAssertEqual(memo, "Matricule 88123")
        // Une fin sans début n'est pas un moment.
        if case .wish(.moment) = read("j'ai cours jusqu'à 17h demain") { XCTFail("cours") }
        guard case .wish(.moment(let foot)) = read("foot de 18h jusqu'à 20h samedi") else { return XCTFail("foot") }
        XCTAssertEqual(foot.name, "Foot")
    }

    func testThePastAndTheUsual() {
        XCTAssertEqual(ask("j'ai fait quoi le 24 ?").text, "Rien de noté le jeudi 24 décembre.")
        XCTAssertEqual(ask("qu'est-ce que j'ai fait le 12").text, ask("j'ai fait quoi le 12 ?").text)
        XCTAssertTrue(ask("j'ai fait quoi hier ?").text.contains("13:00"))
        var busy: AppFacts = facts
        busy.shifts = [ShiftFact(id: UUID(), start: makeDate(cal, 2027, 1, 16, 14, 0), end: makeDate(cal, 2027, 1, 16, 20, 0), activity: .work)]
        busy.sessions.append(SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 6, 14, 0), end: makeDate(cal, 2027, 1, 6, 20, 0)))
        func said(_ line: String) -> String { return AskRules.answer(line, facts: busy, now: now, calendar: cal, money: { "\(Int($0)) €" }).text }
        XCTAssertEqual(said("combien de créneaux ce mois-ci ?"), "3 créneaux de taf ce mois-ci, dont 1 à venir.")
        XCTAssertEqual(said("est-ce que je bosse plus que d'habitude ?"), "Plus : 10 h cette semaine, 6 h d'habitude.")
    }

    func testHardMomentsAtWork() {
        XCTAssertEqual(ask("je suis au chômage technique").source?.url, ask("je suis en activité partielle, combien je touche ?").source?.url)
        XCTAssertTrue(ask("je suis au chômage technique").text.hasPrefix("60 %"))
        XCTAssertFalse(ask("j'ai droit au chômage ?").text.hasPrefix("60 %"))
        XCTAssertTrue(ask("j'ai droit au RSA ?").text.contains("2 ans"))
        XCTAssertEqual(ask("je veux bosser à Noël").moduleID, "work_messages")
        XCTAssertEqual(ask("je veux un taf").moduleID, "job_hunt")
        XCTAssertEqual(ask("j'ai un entretien avec mon chef").example, "entretien jeudi 14h")
        XCTAssertEqual(ask("combien je touche à la fin de mon CDD ?").moduleID, "leaving_job")
    }

    func testGoingOutAndDaysOff() {
        XCTAssertNil(QuickWish.read("je peux aller en soirée samedi", categories: [], subjects: [], facts: facts, isRunning: false, now: now, calendar: cal))
        var worked: AppFacts = facts
        worked.sessions.append(SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 10, 13, 0), end: makeDate(cal, 2027, 1, 10, 17, 0)))
        func said(_ line: String) -> String { return AskRules.answer(line, facts: worked, now: now, calendar: cal, money: { "\(Int($0)) €" }).text }
        XCTAssertEqual(said("depuis quand j'ai pas eu de repos ?"), "Lundi 11 janvier.")
        XCTAssertEqual(said("combien de jours sans bosser ce mois-ci ?"), "1 jour sans taf ce mois-ci.")
        XCTAssertEqual(said("combien de jours j'ai bossé ce mois-ci ?"), "2 jours de taf ce mois-ci.")
    }

    /// Écrit comme un SMS, avec des fautes.
    func testTextingIsRead() {
        let pairs: [(String, String)] = [("jve plus dheure", "je veux plus d'heures"), ("jprend combien de temp pour rentré", "je prends combien de temps pour rentrer"),
                                         ("ya des ferié en mai", "y a des fériés en mai"), ("c koi mes horaire demin", "c'est quoi mes horaires demain"),
                                         ("g comencé a 9h", "j'ai commencé a 9h"), ("jai oublier de pointé", "j'ai oublié de pointer")]
        for (typed, read) in pairs { XCTAssertEqual(DonneesText.fold(QuickTyping.fixed(typed)), DonneesText.fold(read), typed) }
        XCTAssertEqual(QuickTyping.fixed("je bosse de 9h à 17h demain"), "je bosse de 9h à 17h demain")
    }

    func testHolidaysOfAMonth() {
        XCTAssertEqual(ask("y a des fériés en mai ?").text.components(separatedBy: "\n").count, 4)
        XCTAssertEqual(ask("les fériés de juillet").text, "Fête nationale, mercredi 14 juillet")
        XCTAssertEqual(ask("y a un férié en février ?").text, "Aucun férié en février 2027.")
    }

    func testAShortPayIsNotAPay() {
        XCTAssertNil(JobSaying.paid("j'ai reçu ma paie il manque 50€"))
        XCTAssertEqual(JobSaying.paid("j'ai reçu 450€"), 45_000)
        XCTAssertEqual(ask("j'ai reçu ma paie il manque 50€").text, "Compare avec les heures que t'as notées. Le message est prêt.")
        XCTAssertEqual(ask("ils m'ont pas donné mon planning").text, "Demande-le, le message est prêt.")
        XCTAssertEqual(ask("ils changent mon planning tout le temps").moduleID, "notice_check")
    }

    func testSchoolWords() {
        XCTAssertEqual(ask("j'ai fini mon dm de maths").text, "Pas trouvé dans tes devoirs.")
        XCTAssertEqual(ask("mon exposé est fini").text, "Pas trouvé dans tes devoirs.")
        XCTAssertEqual(ask("quelles matières demain").text, "Aucun cours jeudi 14 janvier.")
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        let items: [Homework] = [Homework(id: "a", subject: "Maths", text: "contrôle de maths", due: makeDate(cal, 2027, 1, 15, 0, 0)),
                                 Homework(id: "b", subject: "Anglais", text: "interro d'anglais", due: makeDate(cal, 2027, 1, 19, 0, 0))]
        func count(_ text: String) -> String? { return Homeworks.test(DonneesText.words(text), items: items, now: now, calendar: cal)?.text }
        XCTAssertEqual(count("combien de contrôles cette semaine"), "1 cette semaine.\nContrôle de maths : vendredi 15 janvier.")
        XCTAssertEqual(count("combien de contrôles demain"), "Aucun jeudi 14 janvier.")
        XCTAssertEqual(count("combien de jours avant mon contrôle"), "Contrôle de maths : vendredi 15 janvier, dans 2 jours.")
    }

    func testAnOrderWithoutASubject() {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        for (text, title, day) in [("lire les chapitres 3 et 4 pour mardi", "Lire les chapitres 3 et 4", 19), ("rapport de stage à rendre lundi", "Rapport de stage à rendre", 18)] {
            guard case .todo(let todo)? = QuickWish.read(text, categories: [], isRunning: false, now: now, calendar: cal) else { XCTFail(text); continue }
            XCTAssertEqual(todo.text, title)
            XCTAssertEqual(todo.day.map { cal.component(.day, from: $0) }, day)
        }
    }

    func testMoneySaidShort() {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        for text in ["loyer 420 le 5", "mon loyer est de 420 €", "loyer 420 par mois"] {
            guard case .subscription(.add(let rent))? = QuickWish.read(text, categories: [], isRunning: false, now: now, calendar: cal) else { XCTFail(text); continue }
            XCTAssertEqual(rent.cents, 42_000, text)
            XCTAssertTrue(Subscriptions.isRent(rent), text)
        }
        XCTAssertEqual(JobSaying.hourly("augmentation a 12,80"), 1_280)
        XCTAssertEqual(JobSaying.hourly("augmente a 12,80 €"), 1_280)
        XCTAssertEqual(ask("ma paie est tombée").example, "paie 480 €")
        XCTAssertEqual(ask("combien vaut une journée").text, ask("combien je gagne par jour").text)
    }

    /// Une date jamais notée se dit, elle ne devient pas « 9 jours de taf ».
    func testADateNobodyWroteDown() {
        XCTAssertEqual(ask("dans combien de jours l'anniv de léa").text, "Pas noté. Dis « anniversaire de Léa le 3 mars », je compte les jours.")
        XCTAssertEqual(ask("dans combien de jours le concert").moduleID, "big_day")
        XCTAssertFalse(ask("dans combien de jours noël").text.hasPrefix("Pas noté"))
        XCTAssertNil(AskBigDay.missing(DonneesText.words("dans combien de jours le bac")))
        XCTAssertFalse(ask("dans combien de jours je suis en repos").text.hasPrefix("Pas noté"))
        XCTAssertEqual(ask("y a grève demain je fais quoi").moduleID, "work_messages")
        XCTAssertEqual(ask("j'ai le droit de faire grève").moduleID, "age_rules")
        XCTAssertTrue(ask("j'ai dit non pour samedi").text.hasPrefix("Rien n'est ajouté"))
    }

    func testSchoolAndErrandsSaidShort() {
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        guard case .moment(let study)? = QuickWish.read("révise maths samedi 14h-16h", categories: [], isRunning: false, now: now, calendar: cal) else { return XCTFail("pas un moment perso") }
        XCTAssertEqual(study.start, makeDate(cal, 2027, 1, 16, 14, 0))
        XCTAssertEqual(JobSaying.memo("idée cadeau pour maman écharpe"), "Idée cadeau pour maman écharpe")
        XCTAssertNil(JobSaying.memo("j'ai une idée"))
        XCTAssertEqual(ask("j'ai acheté du pain").moduleID, "shopping_list")
        XCTAssertEqual(ask("vacances de février").moduleID, "school_calendar")
        XCTAssertFalse(ask("inscription bac c'est quand").text.contains("Philosophie"))
    }

    /// Contrat de 12 h : un dixième fait 1 h 12, un tiers 4 h.
    func testHowManyExtraHours() {
        for line in ["je peux faire combien d'heures en plus", "combien d'heures complémentaires au max", "ils peuvent me faire faire combien d'heures en plus ?"] {
            let answer: AskAnswer = ask(line)
            XCTAssertTrue(answer.text.contains("un dixième de ton contrat"), line)
            XCTAssertTrue(answer.basis?.contains("À vérifier") ?? false, line)
            XCTAssertEqual(answer.source, ask("je peux refuser des heures en plus").source, line)
        }
        XCTAssertFalse(ask("combien d'heures en plus j'ai fait").text.contains("un dixième"))
        XCTAssertTrue(ask("préavis combien").text.contains("un mois"))
        XCTAssertEqual(ask("je suis en avance sur mon contrat").text, ask("j'ai fait plus que mon contrat").text)
    }
}
