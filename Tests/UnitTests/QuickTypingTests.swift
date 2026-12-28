import XCTest
@testable import PersonalLifeTracker

/// Tapé vite, sans apostrophe ni euro : ça doit se lire pareil.
final class QuickTypingTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 13, 18, 0) }

    private func read(_ text: String, facts: AppFacts = AppFacts()) -> QuickWish? {
        return QuickWish.read(text, categories: ArgentExpensesData.defaultCategories, facts: facts, isRunning: false, now: now, calendar: calendar)
    }

    private func worked(_ days: [Int], hours: Int = 5) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.sessions = days.map { SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, $0, 9, 0), end: makeDate(calendar, 2027, 1, $0, 9 + hours, 0), placeID: nil) }
        return facts
    }

    func testMissingApostrophesComeBack() {
        for (typed, wanted) in [("jdois 20 balles a lea", "je dois 20 balles a lea"), ("lea ma rendu 10€", "lea m'a rendu 10€"), ("jarrete spotify", "j'arrete spotify"), ("chuis malade", "je suis malade"),
                                ("rappelle moi dappeler mamie", "rappelle moi d'appeler mamie"), ("ctrl maths vendredi", "contrôle maths vendredi"), ("g fini", "j'ai fini"), ("ajd 14h 18h", "aujourd'hui 14h 18h")] {
            XCTAssertEqual(QuickTyping.fixed(typed), wanted)
        }
        for line in ["200 g de farine", "jus d'orange", "ma mère", "donner 10 €", "jeudi 14h 18h", "déplacer samedi", "Julie me doit 5 €"] {
            XCTAssertEqual(QuickTyping.fixed(line), line)
        }
    }

    /// L'orthographe des SMS.
    func testTextMessageSpelling() {
        XCTAssertEqual(QuickTyping.fixed("jai pa reçu ma paye"), "j'ai pas reçu ma paye")
        XCTAssertEqual(QuickTyping.fixed("on ma pas payer mes heures sup"), "on m'a pas payé mes heures sup")
        XCTAssertEqual(QuickTyping.fixed("on ma payé hier"), "on m'a payé hier")
        XCTAssertEqual(QuickTyping.fixed("mon boss me crie dessus"), "mon chef me crie dessus")
        XCTAssertEqual(QuickTyping.fixed("jai fais cb samedi dernier"), "j'ai fait combien samedi dernier")
        XCTAssertEqual(QuickTyping.fixed("payé en cb hier"), "payé en cb hier")
        XCTAssertEqual(QuickTyping.fixed("je veux gagner 200e"), "je veux gagner 200 €")
        XCTAssertEqual(QuickTyping.fixed("dans le 20e"), "dans le 20e")
    }

    func testMyPayIsNotAVerb() {
        XCTAssertEqual(QuickTyping.fixed("ma paye tombe quand"), "ma paye tombe quand")
        XCTAssertEqual(QuickTyping.fixed("ma file"), "ma file")
        XCTAssertEqual(QuickTyping.fixed("lea ma paye un verre"), "lea m'a paye un verre")
    }

    func testAPurchaseNeedsNoEuroSign() {
        XCTAssertEqual(read("kebab 9€"), .expense(cents: 900, category: "Repas"))
        XCTAssertEqual(read("mcdo 11,50"), .expense(cents: 1_150, category: "Repas"))
        XCTAssertEqual(read("essence 40 balles"), .expense(cents: 4_000, category: "Transport"))
        XCTAssertNil(read("bus 14"))
        XCTAssertEqual(read("2 pizzas 24€"), .expense(cents: 2_400, category: "Repas"))
        XCTAssertEqual(read("courses 32,40"), .expense(cents: 3_240, category: "Courses"))
        XCTAssertEqual(read("cadeau maman 25€"), .expense(cents: 2_500, category: "Cadeau"))
        XCTAssertEqual(read("loyer 420€"), .expense(cents: 42_000, category: "Loyer"))
        XCTAssertNil(read("iphone 800€"))
        XCTAssertEqual(read("jsuis a 12€ sur mon compte"), .balance(cents: 1_200))
    }

    /// Tapé vite : la deuxième façon de dire la même chose se lit aussi.
    func testOtherWaysToSayIt() {
        let slot: DateInterval = DateInterval(start: makeDate(calendar, 2027, 1, 14, 14, 0), end: makeDate(calendar, 2027, 1, 14, 18, 0))
        XCTAssertEqual(read("taff demain 14 18h"), .slots([slot]))
        XCTAssertEqual(read("demain 14 18"), .slots([slot]))
        XCTAssertNotEqual(read("samedi 14 18h"), .slots([slot]), "14 peut être la date")
        XCTAssertEqual(read("demain midi minuit"), .slots([DateInterval(start: makeDate(calendar, 2027, 1, 14, 12, 0), end: makeDate(calendar, 2027, 1, 15, 0, 0))]))
        XCTAssertEqual(read("jsuis à 80 balles"), .balance(cents: 8_000))
        XCTAssertEqual(read("j'arrive au taf"), .start)
        XCTAssertEqual(QuickTyping.fixed("rappel appeler maman dimanche"), "rappelle appeler maman dimanche")
        XCTAssertEqual(QuickTyping.fixed("rappel de salaire"), "rappel de salaire")
        XCTAssertEqual(QuickTyping.fixed("remboursé 20 par Léa"), "Léa m'a rendu 20 €")
        if case .homework(let subject, _, _)? = read("expo d'anglais le 3 février") { XCTAssertEqual(subject, "Anglais") } else { XCTFail("un exposé est un devoir") }
        XCTAssertTrue(Grades.read("12,5 anglais coef 2", subjects: ["Anglais"])?.isSure ?? false)
    }

    /// « Enlève la pause d'hier » proposait de supprimer toute la session.
    func testRemovingAPauseKeepsTheSession() {
        var facts: AppFacts = worked([12], hours: 8)
        let noon: Date = makeDate(calendar, 2027, 1, 12, 13, 0)
        facts.sessions[0].unpaid = [BreakInterval(start: noon, end: noon.addingTimeInterval(3_600))]
        func action(_ text: String, _ facts: AppFacts) -> VoiceChange? {
            if case .change(let change)? = AskReading.correction(text, facts: facts, now: now, calendar: calendar) { return change }
            return nil
        }
        for line in ["enlève la pause d'hier", "supprime ma pause d'hier", "pas de pause hier", "j'ai pas pris de pause hier", "hier pas de pause"] {
            XCTAssertEqual(action(line, facts)?.action, .noPause, line)
        }
        XCTAssertNil(action("enlève la pause d'hier", worked([12])), "aucune pause : rien à enlever, et surtout pas la session")
        XCTAssertEqual(action("enlève hier", facts)?.action, .delete)
        XCTAssertNil(action("c'est normal que j'ai pas de pause", facts))
        // Les « h » oubliés.
        XCTAssertEqual(action("j'ai bossé hier de 9 à 17 avec 1h de pause", facts)?.pauseMinutes, 60)
        XCTAssertEqual(action("j'ai travaillé entre 10 et 15 hier", facts)?.action, .setRange(start: makeDate(calendar, 2027, 1, 12, 10, 0), end: makeDate(calendar, 2027, 1, 12, 15, 0)))
        XCTAssertNil(action("j'ai bossé 3 à 4 heures hier", facts))
    }

    func testOneHourIsEnough() {
        let facts: AppFacts = worked([2, 5, 6, 9])
        let slot: DateInterval = DateInterval(start: makeDate(calendar, 2027, 1, 14, 14, 0), end: makeDate(calendar, 2027, 1, 14, 19, 0))
        XCTAssertEqual(read("taf demain 14h", facts: facts), .slots([slot]))
        XCTAssertEqual(read("jbosse demain à 14h", facts: facts), .slots([slot]))
        XCTAssertEqual(QuickWish.message("taf demain 14h", slots: [slot], calendar: calendar), "14/01/2027 14:00 - 19:00")
        XCTAssertNil(read("taf demain 14h", facts: worked([2, 5])), "trop peu de journées pour deviner la fin")
        XCTAssertNil(read("je bosse demain à 14h ?", facts: facts))
        XCTAssertNotEqual(read("je finis le taf demain à 14h", facts: facts), .slots([slot]))
        var full: AppFacts = facts
        full.shifts = [ShiftFact(start: slot.start, end: slot.end, activity: .work)]
        XCTAssertNil(read("taf demain 14h", facts: full))
    }

    func testHoursAlreadyDoneTodayAreNoted() {
        func isChange(_ text: String) -> Bool {
            if case .change? = AskReading.correction(text, facts: AppFacts(), now: now, calendar: calendar) { return true }
            return false
        }
        XCTAssertTrue(isChange("ajd 9h 13h"))
        XCTAssertTrue(isChange("ce matin 9h 12h30"))
        XCTAssertFalse(isChange("ajd 19h 22h"), "pas encore fait")
        XCTAssertFalse(isChange("ajd 9h 13h ?"))
    }

    func testTheOldHoursAreNotASecondShift() {
        let new: DateInterval = DateInterval(start: makeDate(calendar, 2027, 1, 16, 14, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0))
        for line in ["samedi 14h 18h au lieu de 13h 17h", "samedi 14h-18h au lieu de 13h-17h", "samedi 14h 18h à la place de 13h 17h"] {
            XCTAssertEqual(read(line), .slots([new]), line)
        }
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 16, 13, 0), end: makeDate(calendar, 2027, 1, 16, 17, 0), activity: .work)]
        func moved(_ text: String) -> DateInterval? {
            if case .plan(let change)? = read(text, facts: facts) { return change.moved }
            return nil
        }
        XCTAssertEqual(moved("samedi 14h 18h au lieu de 13h 17h"), new)
        XCTAssertEqual(moved("samedi 12h au lieu de 13h")?.start, makeDate(calendar, 2027, 1, 16, 12, 0))
        XCTAssertEqual(moved("samedi 12h au lieu de 13h")?.end, makeDate(calendar, 2027, 1, 16, 17, 0))
        XCTAssertEqual(moved("samedi 19h au lieu de 17h")?.end, makeDate(calendar, 2027, 1, 16, 19, 0))
        let message: PlanningMessageParser.Result = PlanningMessageParser.read("Salut, samedi 14h-18h au lieu de 13h-17h\nDimanche 10h-14h", week: now, calendar: calendar, now: now, guessesWeek: true)
        XCTAssertEqual(message.entries.flatMap { $0.ranges }.count, 2)
    }

    /// Le sport du mardi n'est pas du taf.
    func testEveryWeekIsPersonalToo() throws {
        guard case .moment(let foot)? = read("foot tous les mardis 18h 20h") else { return XCTFail("Le foot se note en créneau de taf") }
        XCTAssertEqual(foot.title(calendar: calendar), "Foot, tous les mardis")
        XCTAssertEqual(foot.all.map { calendar.component(.day, from: $0.start) }, [19, 26, 2, 9])
        XCTAssertEqual(foot.repeatText(calendar: calendar), "4 fois, jusqu'au mardi 9 février")
        guard case .moment(let guitar)? = read("Cours de guitare chaque mercredi 17h jusqu'au 10 février") else { return XCTFail("Rien de lu") }
        XCTAssertEqual(guitar.name, "Cours de guitare")
        XCTAssertEqual(guitar.all.count, 4)
        guard case .moment(let twice)? = read("foot tous les mardis et jeudis 18h 20h") else { return XCTFail("Deux jours par semaine") }
        XCTAssertEqual(twice.title(calendar: calendar), "Foot, tous les mardis et jeudis")
        XCTAssertEqual(twice.all.count, 8)
        guard case .moment(let pair)? = read("muscu lundi et jeudi 18h 19h30") else { return XCTFail("Deux jours") }
        XCTAssertEqual(pair.title(calendar: calendar), "Muscu, jeudi 14 janvier et lundi 18 janvier")
        XCTAssertNil(pair.repeatText(calendar: calendar))
        for line in ["fac lundi 8h 12h", "td de droit mardi 10h 12h", "cours particulier mardi 17h 18h", "poney dimanche 9h 12h", "repas de famille dimanche 12h 16h", "déménagement samedi 9h 18h", "jeux vidéo avec Tom samedi 21h 23h"] {
            guard case .moment? = read(line) else { XCTFail(line); continue }
        }
        for line in ["Carrefour samedi 9h 17h", "bosser samedi et dimanche 9h 17h", "babysitting vendredi 19h 23h", "chantier lundi 8h 16h", "samedi et dimanche 9h 17h"] {
            guard case .slots? = read(line) else { XCTFail(line); continue }
        }
        guard case .slots(let work)? = read("tous les samedis 14h 18h") else { return XCTFail("Le taf ne se répète plus") }
        XCTAssertEqual(work.count, 4)
        guard case .moment(let once)? = read("foot mardi 18h 20h") else { return XCTFail("Une seule fois") }
        XCTAssertNil(once.repeatText(calendar: calendar))
        guard case .groceries(let items)? = read("pain lait oeufs") else { return XCTFail("Trois articles") }
        XCTAssertEqual(items.map { $0.name }, ["Pain", "Lait", "Oeufs"])
        guard case .leave(let day)? = read("j'ai posé mon vendredi") else { return XCTFail("Un congé") }
        XCTAssertEqual(calendar.component(.day, from: day.first), 15)
    }

    /// La pause se dit pendant une session, et cherche la fonction le reste du temps.
    func testBreaksAreSaid() {
        func said(_ line: String, isRunning: Bool) -> QuickWish? { return QuickWish.read(line, categories: [], isRunning: isRunning, now: now, calendar: calendar) }
        for line in ["Je suis en pause", "pause", "je prends ma pause"] {
            XCTAssertEqual(said(line, isRunning: true), .pause(isOver: false), line)
            XCTAssertNil(said(line, isRunning: false), line)
        }
        for line in ["fin de pause", "J’ai fini ma pause", "je reprends"] { XCTAssertEqual(said(line, isRunning: true), .pause(isOver: true), line) }
    }

    /// Une nouvelle se note quelque part, elle ne reçoit pas un total d'heures.
    func testNewsAboutTheJobIsUnderstood() {
        func page(_ line: String) -> AppPage? { return AskMiss.telling(DonneesText.words(line), question: line)?.page }
        for line in ["j'ai changé de taf", "mon salaire a augmenté", "mon contrat se termine le 31 mars"] { XCTAssertEqual(page(line), .employment, line) }
        XCTAssertEqual(AskMiss.telling(DonneesText.words("mon chef s'appelle Karim"), question: "mon chef s'appelle Karim")?.moduleID, "work_contacts")
        XCTAssertEqual(AskMiss.telling(DonneesText.words("j'ai bossé 6h lundi"), question: "j'ai bossé 6h lundi")?.text, "De quelle heure à quelle heure ? Dis « lundi 14h 20h ».")
        for line in ["mon contrat se termine quand", "si j'ai changé de taf", "le patron a changé mon planning", "mon salaire a augmenté ?"] { XCTAssertNil(AskMiss.telling(DonneesText.words(line), question: line), line) }
        XCTAssertEqual(JobSaying.hourly("je suis paye 12,80"), 1280)
        XCTAssertNil(JobSaying.hourly("je suis paye 450"))
        XCTAssertNil(Subscriptions.read("je suis en période d'essai jusqu'au 15 janvier", in: SubscriptionsData(), now: now, calendar: calendar))
    }

    func testSmallTalk() {
        for line in ["t'es nul", "T’es nul !", "je t'aime", "ça va ?"] { XCTAssertNotNil(SecretWords.reply(to: line), line) }
        XCTAssertNotNil(SecretWords.reply(to: "je t aime"))
        XCTAssertEqual(read("mets le thème sombre"), .theme(.dark))
        XCTAssertEqual(read("wifi du taf : azerty12"), .memo("Wifi du taf : azerty12"))
        XCTAssertEqual(read("wifi du taf azerty12"), .memo("Wifi du taf azerty12"))
        if case .memo? = read("wifi du magasin samedi 14h30") { XCTFail("une heure n'est pas un mot de passe") }
        XCTAssertEqual(AskMiss.answer(DonneesText.words("prof d'anglais absent jeudi"), question: "prof d'anglais absent jeudi", now: now, calendar: calendar)?.moduleID, "school_timetable")
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 23, 13, 0), end: makeDate(calendar, 2027, 1, 23, 17, 0), activity: .work)]
        XCTAssertEqual(AppPage.weekToShare(facts, now: now, calendar: calendar), makeDate(calendar, 2027, 1, 18, 0, 0))
    }

    func testAMissIsNamed() {
        func ask(_ text: String) -> String { return AskRules.answer(text, facts: AppFacts(), now: now, calendar: calendar, money: { "\($0)" }).text }
        XCTAssertEqual(ask("annule vendredi"), "Rien à enlever vendredi 15 janvier.")
        XCTAssertEqual(ask("jarrete spotify"), "Pas trouvé dans tes abonnements.")
        XCTAssertEqual(ask("lea ma rendu 10€"), "Rien de noté à ce nom.")
    }

    /// Dit un mercredi soir : lundi et mardi sont ceux qui viennent.
    func testNoNamedDayIsLost() {
        func days(_ text: String) -> [Int] {
            guard case .slots(let list)? = read(text) else { return [] }
            return list.map { calendar.component(.day, from: $0.start) }
        }
        for line in ["lundi mardi jeudi 9h 12h", "lundi, mardi et jeudi 9h 12h", "9h 12h lundi mardi jeudi", "lun mar jeu 9h 12h"] { XCTAssertEqual(days(line), [18, 19, 21], line) }
        XCTAssertEqual(days("jeudi et lundi 9h 12h"), [14, 18])
        XCTAssertEqual(days("samedi dimanche 14h 18h"), [16, 17])
        XCTAssertEqual(days("du lundi au vendredi 9h 12h"), [14, 15], "les jours qui restent")
        XCTAssertEqual(days("lundi 9h 12h et 14h 18h, vendredi 9h 12h"), [18, 18, 22])
        XCTAssertEqual(days("cette semaine lundi jeudi 9h 12h"), [14])
    }

    func testTextSpeak() {
        XCTAssertEqual(QuickTyping.fixed("jbosse kan"), "je bosse quand")
        for (typed, wanted) in [("je prends ma pose", "je prends ma pause"), ("rappel moi dappeler maman", "rappelle moi d'appeler maman"), ("je veu economiser 300e", "je veux economiser 300 €"),
                                ("c koi mes horaire", "c'est quoi mes horaires"), ("met un reveil a 7h", "mets un reveil a 7h"), ("ma pose de vernis samedi", "ma pose de vernis samedi")] {
            XCTAssertEqual(QuickTyping.fixed(typed), wanted)
        }
        XCTAssertEqual(QuickTyping.fixed("jfini a kel heure"), "je fini a quelle heure")
        guard case .slots(let list)? = read("dem1 14h 18h") else { return XCTFail("dem1 est demain") }
        XCTAssertEqual(list.first?.start, makeDate(calendar, 2027, 1, 14, 14, 0))
        guard case .slots? = read("vdr 17h-21h") else { return XCTFail("vdr est vendredi") }
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 13, 14, 0), end: makeDate(calendar, 2027, 1, 13, 20, 0), activity: .work)]
        for line in ["j'arrête à 19h", "jme casse à 19h"] {
            guard case .plan(let change)? = read(line, facts: facts) else { XCTFail(line); continue }
            XCTAssertEqual(change.moved?.end, makeDate(calendar, 2027, 1, 13, 19, 0), line)
        }
        XCTAssertEqual(SecretWords.reply(to: "wsh")?.symbol, "hand.wave.fill")
    }

    func testWeeksAndNights() {
        func days(_ text: String) -> [Int] {
            guard case .slots(let list)? = read(text) else { return [] }
            return list.map { calendar.component(.day, from: $0.start) }
        }
        XCTAssertEqual(days("je bosse un samedi sur deux 9h 13h").prefix(3), [16, 30, 13])
        XCTAssertEqual(days("1 samedi sur 2 9h 13h").prefix(2), [16, 30])
        XCTAssertEqual(days("tous les samedis 9h 13h").prefix(2), [16, 23])
        XCTAssertEqual(days("nuit de samedi à dimanche 22h 6h"), [16])
        XCTAssertEqual(days("nuit du vendredi au samedi 22h-6h"), [15])
        for line in ["toute la semaine prochaine 9h 17h", "la semaine prochaine 9h 17h", "la semaine prochaine de 9h à 17h"] { XCTAssertEqual(days(line), [18, 19, 20, 21, 22], line) }
        XCTAssertEqual(days("toute la semaine 9h 17h"), [14, 15], "les jours qui restent")
        XCTAssertEqual(days("la semaine prochaine samedi 9h 17h"), [23])
        for line in ["je prends mon vendredi", "mets moi en repos vendredi", "mets-moi en repos vendredi"] {
            guard case .leave(let wish)? = read(line) else { XCTFail(line); continue }
            XCTAssertEqual(calendar.component(.day, from: wish.first), 15, line)
        }
        for line in ["je prends mon bus vendredi", "je suis en repos vendredi", "je prends mon service vendredi"] {
            if case .leave? = read(line) { XCTFail(line) }
        }
    }

    func testMidnightAndEveryOtherWeek() {
        func slots(_ text: String) -> [DateInterval] {
            guard case .slots(let list)? = read(text) else { return [] }
            return list
        }
        XCTAssertEqual(slots("18h minuit vendredi"), [DateInterval(start: makeDate(calendar, 2027, 1, 15, 18, 0), end: makeDate(calendar, 2027, 1, 16, 0, 0))])
        XCTAssertEqual(slots("minuit 6h demain"), [DateInterval(start: makeDate(calendar, 2027, 1, 14, 0, 0), end: makeDate(calendar, 2027, 1, 14, 6, 0))])
        guard case .moment(let foot)? = read("foot un mardi sur deux 18h 20h") else { return XCTFail("Le foot n'est pas du taf") }
        XCTAssertEqual(foot.title(calendar: calendar), "Foot, un mardi sur deux")
        XCTAssertEqual(foot.all.prefix(2).map { calendar.component(.day, from: $0.start) }, [19, 2])
        if case .change? = AskReading.correction("j'ai cours lundi 8h 12h", facts: AppFacts(), now: now, calendar: calendar) { XCTFail("Le cours est à venir") }
    }

    func testASubjectWithItsHoursIsAClass() {
        for line in ["maths lundi 8h 10h", "anglais demain 13h-15h", "philo mardi de 10h à 12h"] {
            guard case .moment(let one)? = read(line) else { XCTFail(line); continue }
            XCTAssertFalse(one.isGuessedEnd, line)
        }
        guard case .slots? = read("lundi 8h 10h") else { return XCTFail("Sans nom, c'est du taf") }
        if case .moment? = read("maths lundi") { XCTFail("Un jour ne suffit pas") }
    }

    func testSomeoneElseTakesIt() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 18, 0)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 16, 14, 0), end: makeDate(cal, 2027, 1, 16, 18, 0), activity: .work)]
        func plan(_ text: String) -> PlanChange? { return PlanChange.read(text, facts: facts, now: now, calendar: cal) }
        for text in ["karim prend mon samedi", "Léa récupère mon samedi", "karim fait mon samedi"] {
            XCTAssertEqual(plan(text)?.shifts.count, 1, text)
            XCTAssertNil(plan(text)?.moved, text)
        }
        XCTAssertNil(plan("je prends mon samedi"))
        XCTAssertNil(plan("karim prend mon samedi ?"))
        func todo(_ text: String) -> String? { return Todos.read(text, now: now, calendar: cal)?.text }
        XCTAssertEqual(todo("rappelle moi demain d'appeler la banque"), "Appeler la banque")
        XCTAssertEqual(todo("rappelle-moi vendredi de rendre les clés"), "Rendre les clés")
        XCTAssertEqual(todo("rappelle moi de payer le loyer"), "Payer le loyer")
        func ask(_ text: String) -> String { return AskRules.answer(text, facts: facts, now: now, calendar: cal, money: { "\($0)" }).text }
        XCTAssertEqual(ask("repos mardi prochain"), "Rien de prévu mardi 19 janvier, c'est repos.")
        XCTAssertEqual(ask("repos samedi"), "Tu bosses samedi 16 janvier.")
        XCTAssertEqual(ask("samedi 14h30"), "Et tu finis quand ? Dis « samedi 14h 18h ».")
        XCTAssertEqual(ask("demain matin 8h"), "Et tu finis quand ? Dis « demain 8h 12h ».")
    }

    func testPricesMemosAndTonight() {
        XCTAssertEqual(read("essence 45"), .expense(cents: 4500, category: "Transport"))
        XCTAssertEqual(read("courses 32"), .expense(cents: 3200, category: "Courses"))
        if case .expense? = read("ciné 20") { XCTFail("Peut être une heure") }
        XCTAssertEqual(read("mémo prendre mon badge"), .memo("Prendre mon badge"))
        XCTAssertEqual(read("mémo pour le taf : prendre mon badge"), .memo("Prendre mon badge"))
        XCTAssertNil(read("mémo de lieu"), "Le nom de l'écran")
        let morning: Date = makeDate(calendar, 2027, 1, 13, 10, 0)
        guard case .moment(let film)? = QuickWish.read("ciné 20h", categories: [], isRunning: false, now: morning, calendar: calendar) else { return XCTFail("Ce soir") }
        XCTAssertEqual(film.start, makeDate(calendar, 2027, 1, 13, 20, 0))
        if case .moment? = QuickWish.read("ciné 9h", categories: [], isRunning: false, now: morning, calendar: calendar) { XCTFail("L'heure est passée") }
    }

    func testACorrectionThatFailsSaysWhy() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 12, 14, 0), end: makeDate(calendar, 2027, 1, 12, 18, 0))]
        let evening: Date = makeDate(calendar, 2027, 1, 13, 20, 0)
        func ask(_ text: String) -> AskAnswer { return AskRules.answer(text, facts: facts, now: evening, calendar: calendar, money: { "\($0)" }) }
        XCTAssertEqual(ask("hier 14h 18h").text, "C'est déjà noté comme ça.")
        XCTAssertEqual(ask("supprime ma session de lundi").moduleID, "voice_corrections")
        XCTAssertEqual(ask("j'ai fini").text, "Aucune session en cours.")
        XCTAssertEqual(ask("mémos de lieu").moduleID, "place_memos")
        XCTAssertFalse(ask("patate douce").understood)
    }

    /// « Taxi 18,50 hier » : le frais va au bon jour.
    func testPastExpenses() {
        let now: Date = makeDate(calendar, 2027, 1, 13, 18, 0)
        func wish(_ text: String) -> QuickWish? { return QuickWish.read(text, categories: ["Repas", "Transport"], isRunning: false, now: now, calendar: calendar) }
        let tuesday: Date = makeDate(calendar, 2027, 1, 12, 12, 0)
        let saturday: Date = makeDate(calendar, 2027, 1, 9, 12, 0)
        XCTAssertEqual(wish("taxi 18,50 hier"), .expense(cents: 1_850, category: "Transport", day: tuesday))
        XCTAssertEqual(wish("hier soir kebab 9€"), .expense(cents: 900, category: "Repas", day: tuesday))
        XCTAssertEqual(wish("uber 12 samedi"), .expense(cents: 1_200, category: "Transport", day: saturday))
        XCTAssertEqual(wish("pourboire 20 samedi"), .tip(cents: 2_000, day: saturday))
        XCTAssertEqual(wish("essence 40 avant-hier"), .expense(cents: 4_000, category: "Transport", day: makeDate(calendar, 2027, 1, 11, 12, 0)))
        XCTAssertNil(wish("ciné 20 samedi"))
        XCTAssertNotEqual(wish("taf samedi 9h 13h"), .expense(cents: 900, category: nil))
    }
}
