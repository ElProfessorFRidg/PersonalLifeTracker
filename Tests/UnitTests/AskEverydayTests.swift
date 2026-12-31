import XCTest
@testable import PersonalLifeTracker

/// Demande-moi : les questions de tous les jours, posées comme on parle.
final class AskEverydayTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027, 10 h.
    private var now: Date { return at(12, 10) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, minute) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(12, 18), end: at(12, 22)), ShiftFact(start: at(14, 9), end: at(14, 17)),
                        ShiftFact(start: at(15, 15), end: at(15, 16), activity: .personal, note: "Dentiste"),
                        ShiftFact(start: at(16, 10), end: at(16, 19)), ShiftFact(start: at(20, 9), end: at(20, 14))]
        facts.sessions = [(4, 9, 17), (9, 10, 18), (11, 14, 20)].map { (day: Int, from: Int, to: Int) in SessionFact(activity: .work, start: at(day, from), end: at(day, to)) }
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(cal, 2026, 9, 1, 0, 0), end: nil, weeklyHours: 20, hourlyGross: 12.5)]
        return facts
    }

    private func ask(_ text: String, at date: Date? = nil) -> AskAnswer {
        return AskRules.answer(text, facts: facts, now: date ?? now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testRestDays() {
        XCTAssertEqual(ask("c'est quoi mon prochain jour de repos ?").text, "Mercredi 13 janvier, demain.", "Plus la règle des 11 heures")
        XCTAssertEqual(ask("je me repose quand ?").text, "Mercredi 13 janvier, demain.")
        XCTAssertEqual(ask("mon dernier jour de repos ?").text, "Dimanche 10 janvier.")
        XCTAssertEqual(ask("combien de jours de repos cette semaine ?").text, "3 jours libres cette semaine : mercredi, vendredi, dimanche.")
        XCTAssertEqual(ask("je suis fatigué").text, "Tiens bon. Ton prochain jour libre : mercredi 13 janvier.")
    }

    func testDaysInARow() {
        XCTAssertEqual(ask("combien de jours d'affilée je bosse ?").text, "2 jours, du lundi 11 janvier au mardi 12 janvier.")
        XCTAssertEqual(ask("j'enchaîne combien de jours ?").text, "2 jours, du lundi 11 janvier au mardi 12 janvier.")
        XCTAssertTrue(ask("combien de jours d'affilée j'ai le droit ?").text.hasPrefix("Six jours de taf"))
    }

    func testGoingOut() {
        XCTAssertEqual(ask("je peux sortir vendredi ?").text, "Pas toute la journée : dentiste de 15:00 à 16:00.")
        XCTAssertEqual(ask("je peux aller au ciné ce soir ?").text, "À partir de 22:00 : taf de 18:00 à 22:00.")
        XCTAssertEqual(ask("dispo samedi soir ?").text, "À partir de 19:00 : taf de 10:00 à 19:00.")
        XCTAssertEqual(ask("je suis libre ce week-end ?").text, "Samedi : taf de 10:00 à 19:00\nDimanche : libre")
        XCTAssertFalse(ask("je peux aller plus vite ?").understood)
    }

    func testADayToTakeOff() {
        XCTAssertEqual(ask("je peux poser un congé le 20 ?").text, "Tu bosses de 09:00 à 14:00 mercredi 20 janvier. Le message est prêt.")
        XCTAssertEqual(ask("je peux prendre mon vendredi ?").text, "Pas besoin, rien de prévu en taf vendredi 15 janvier.")
        XCTAssertEqual(ask("je peux prendre mon jeudi ?").message, .dayOff)
        XCTAssertNil(ask("je peux prendre le train jeudi ?").message)
    }

    func testMoneyQuestionsAreNotAnsweredWithTheMonth() {
        XCTAssertEqual(ask("les heures sup sont payées combien ?").text, "+10 % jusqu'à un dixième de ton contrat, +25 % au-delà.")
        XCTAssertEqual(ask("mon patron me paie pas").message, .pay)
        XCTAssertEqual(ask("la pause est payée ?").moduleID, "breaks")
        XCTAssertTrue(ask("je peux me payer un truc à 300 € ?").text.hasPrefix("300 €, c'est 24 h de taf."))
    }

    func testSmallTalk() {
        XCTAssertEqual(ask("bonne nuit").text, "Bonne nuit. Rien de prévu demain.")
        XCTAssertEqual(ask("bonne nuit", at: at(14, 1)).text, "Bonne nuit. Tout à l'heure : taf de 09:00 à 17:00.")
        XCTAssertEqual(ask("on est quel jour ?").text, "Mardi 12 janvier.")
        XCTAssertTrue(ask("aide").understood)
    }

    func testCountdowns() {
        XCTAssertEqual(ask("combien de semaines avant l'été ?").text, "22 semaines et 6 jours. Lundi 21 juin.")
        XCTAssertEqual(ask("combien de jours avant noël ?").text, "347 jours. Samedi 25 décembre.")
        XCTAssertTrue(ask("combien de temps avant mon prochain taf ?").text.hasPrefix("Dans "))
        XCTAssertFalse(ask("combien de jours de taf avant noël ?").text.hasPrefix("347"))
    }

    func testChiefChangesThePlanning() {
        XCTAssertEqual(ask("mon chef peut changer mon planning ?").text, "Oui, mais 7 jours ouvrés avant. 3 au moins si un accord le prévoit.")
        XCTAssertEqual(ask("mon chef peut changer mon planning ?").moduleID, "notice_check")
    }

    func testMoods() {
        XCTAssertTrue(ask("j'en ai marre").text.hasPrefix("Je comprends."))
        XCTAssertTrue(AskEveryday.jokes.contains(ask("raconte une blague").text))
        XCTAssertEqual(ask("il fait beau demain ?").text, "J'ai pas la météo.")
    }

    func testLeavingWithoutATrip() {
        XCTAssertFalse(ask("je pars à quelle heure demain ?").text.hasPrefix("Pars à"))
    }

    func testUsualDay() {
        XCTAssertEqual(ask("quel jour je bosse le plus ?").text, "Le lundi : 7 h en moyenne.")
        XCTAssertEqual(ask("quel jour j'ai le plus bossé ?").text, "Lundi 4 janvier, 8 h.")
    }

    /// Un moment pour réviser se cherche dans les vrais trous.
    func testStudyTimeAndSmallTalk() {
        XCTAssertEqual(ask("Je peux réviser quand ?").moduleID, "study_slots")
        XCTAssertEqual(ask("Quand réviser ?").text, "Aujourd'hui, de 10:00 à 12:00.")
        for line in ["t'es une ia ?", "j'ai mal dormi", "j'ai la flemme", "quel temps il fait ?"] { XCTAssertTrue(ask(line).understood, line) }
    }

    /// Des questions qui avaient une réponse, mais à côté.
    func testAnswersThatMissedThePoint() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 18, 0)
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 11, 2, 0, 0), end: makeDate(cal, 2027, 2, 28, 0, 0), weeklyHours: 8, hourlyGross: 12.5)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 9, 14, 0), end: makeDate(cal, 2027, 1, 9, 18, 0), placeID: nil)]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 14, 9, 0), end: makeDate(cal, 2027, 1, 14, 12, 0)), ShiftFact(start: makeDate(cal, 2027, 1, 14, 17, 0), end: makeDate(cal, 2027, 1, 14, 21, 0))]
        func ask(_ text: String) -> AskAnswer { return AskRules.answer(text, facts: facts, now: now, calendar: cal, money: { "\(Int($0.rounded())) €" }) }
        XCTAssertEqual(ask("combien il me reste après mon loyer de 100").text, "Environ 38 €, sur 138 € brut ce mois-ci.")
        XCTAssertEqual(ask("combien il me reste après 400 € de loyer").text, "Il manque environ 263 € : ton mois fait 138 € brut.")
        XCTAssertTrue(ask("c'est quand mon dernier jour de taf").text.contains("28 février"))
        XCTAssertEqual(ask("combien je touche si je bosse un dimanche de 9h à 13h").text, "Environ 50 € brut, pour 4 h.")
        XCTAssertEqual(ask("combien d'heures entre mes deux tafs demain").text, "5 h, de 12:00 à 17:00.")
        XCTAssertEqual(ask("est ce que mes heures de nuit sont majorées").moduleID, "pay")
        XCTAssertEqual(ask("combien d'heures je dois faire par semaine").text, "8 h par semaine dans ton contrat.")
        XCTAssertEqual(ask("on m'a changé mon planning la veille").moduleID, "notice_check")
        XCTAssertEqual(ask("je dois prévenir combien de temps avant pour partir").moduleID, "leaving_job")
        XCTAssertEqual(ask("je veux changer mon jour de repos").message, .dayOff)
        XCTAssertEqual(ask("je peux poser une semaine en février").message, .leave)
        XCTAssertEqual(ask("rappelle moi de badger").moduleID, "badge_reminder")
        XCTAssertTrue(ask("j'ai fini plus tard hier").text.contains("19h"))
        XCTAssertNil(QuickWish.read("combien si je bosse samedi 14h 18h", categories: [], isRunning: false, now: now, calendar: cal))
    }

    func testPhrasesThatWereNotUnderstood() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 18, 0)
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 11, 2, 0, 0), weeklyHours: 8, hourlyGross: 12)]
        func ask(_ text: String) -> AskAnswer { return AskRules.answer(text, facts: facts, now: now, calendar: cal, money: { "\(Int($0.rounded())) €" }) }
        func wish(_ text: String) -> QuickWish? { return QuickWish.read(text, categories: [], facts: facts, isRunning: false, now: now, calendar: cal) }
        XCTAssertEqual(wish("mets l'app en sombre"), .theme(.dark))
        XCTAssertEqual(wish("passe en clair"), .theme(.light))
        guard case .homework(let subject, _, let due)? = wish("j'ai un contrôle de maths vendredi") else { return XCTFail("Un contrôle se note dans les devoirs") }
        XCTAssertEqual(subject, "Maths")
        XCTAssertEqual(due.map { cal.startOfDay(for: $0) }, makeDate(cal, 2027, 1, 15, 0, 0))
        XCTAssertEqual(ask("combien je dois à paul").text, "Rien de noté à ce nom.")
        XCTAssertNotEqual(ask("combien je dois bosser à noël").text, "Rien de noté à ce nom.")
        XCTAssertTrue(ask("combien d'heures pour des chaussures à 120").text.contains("10 h"))
        for text in ["fais moi un résumé de la semaine", "montre moi mon année", "mes stats du mois"] { XCTAssertEqual(ask(text).moduleID, "recaps", text) }
        XCTAssertEqual(ask("comment je change mon prénom").page, .settings)
        XCTAssertEqual(ask("décale le coiffeur à 11h").text, "Pas trouvé au planning.")
        XCTAssertEqual(ask("mon exam de philo c'est quand").moduleID, "homework")
        let noted: [Homework] = [Homework(subject: "Maths", text: "contrôle de maths", due: makeDate(cal, 2027, 1, 15, 0, 0)), Homework(subject: "Philo", text: "exam de philo", due: makeDate(cal, 2027, 1, 20, 0, 0)),
                                 Homework(subject: "Maths", text: "ex 12", due: makeDate(cal, 2027, 1, 14, 0, 0))]
        func when(_ text: String) -> String { return AskRules.answer(text, facts: facts, now: now, calendar: cal, homework: noted, money: { "\($0)" }).text }
        XCTAssertEqual(when("mon exam de philo c'est quand"), "Exam de philo : mercredi 20 janvier, dans 7 jours.")
        XCTAssertEqual(when("c'est quand mon contrôle de maths ?"), "Contrôle de maths : vendredi 15 janvier, dans 2 jours.")
        XCTAssertEqual(when("c'est quand mon prochain contrôle"), "Contrôle de maths : vendredi 15 janvier, dans 2 jours.")
        XCTAssertEqual(ask("objectif 1000 euros pour les vacances").moduleID, "savings")
        XCTAssertTrue(ask("je suis au contrat ou pas").text.contains("8 h"))
    }

    func testTheTillAndTheMood() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 18, 0)
        func ask(_ text: String) -> AskAnswer { return AskRules.answer(text, facts: AppFacts(), now: now, calendar: cal, money: { "\($0)" }) }
        for text in ["j'ai fait une erreur de caisse", "on peut me retirer le trou de caisse ?", "mon patron veut que je rembourse la caisse", "ils peuvent me faire payer la casse ?"] {
            XCTAssertEqual(ask(text).source?.title, "Code du travail, L1331-2", text)
            XCTAssertTrue(ask(text).basis?.contains("À vérifier") ?? false, text)
        }
        XCTAssertNil(ask("codes de caisse").source)
        XCTAssertEqual(ask("mon chef est chiant").moduleID, "rough_day")
        XCTAssertEqual(ask("je déteste mon boulot").moduleID, "rough_day")
        XCTAssertNotEqual(ask("le taf c'est quoi mon contrat").moduleID, "rough_day")
        XCTAssertEqual(ask("j'ai mal au dos").message, .accident)
        XCTAssertEqual(ask("j'ai dormi 5h").moduleID, "short_night")
        XCTAssertEqual(ask("combien il fait dehors").text, "J'ai pas la météo.")
    }

    func testMoneyToGoAndGet() {
        XCTAssertEqual(ask("je veux gagner 250 euros de plus").text, "250 € de plus, c'est 20 h de taf en plus.")
        XCTAssertEqual(ask("je veux gagner 325 euros par mois").text, "325 € par mois, c'est 26 h de taf, soit 6 h par semaine.")
        XCTAssertTrue(ask("il me manque 50 euros").text.hasPrefix("50 €, c'est 4 h de taf."))
        XCTAssertEqual(ask("j'ai besoin de gagner 299 euros").text.prefix(22), "299 €, c'est 24 h de t", "Jamais 23 h 56")
    }

    func testEarningsOfADayToCome() {
        XCTAssertEqual(ask("combien je gagne samedi").text, "Environ 112 € brut samedi 16 janvier, avec ton planning.")
        XCTAssertEqual(ask("combien j'ai gagné samedi").text, "Environ 100 € brut samedi 9 janvier.")
        XCTAssertEqual(ask("combien je gagne demain").text, "Rien de prévu en taf demain.")
        XCTAssertEqual(ask("combien je gagne la semaine prochaine").text, "Environ 62 € brut la semaine prochaine, avec ton planning.")
        XCTAssertEqual(ask("combien d'heures je bosse demain").text, "Rien de prévu en taf demain.")
    }

    func testATypedShiftWithoutItsHours() {
        XCTAssertEqual(ask("demain je finis à 21h").text, "Rien de prévu en taf mercredi 13 janvier. Si tu bosses, dis « demain 14h 18h ».")
        XCTAssertEqual(ask("je bosse demain ?").text, "Rien de prévu en taf mercredi 13 janvier.")
        XCTAssertEqual(ask("quel jour je suis tranquille").understood, true)
        XCTAssertTrue(ask("j'ai perdu ma carte").text.contains("banque"))
        XCTAssertEqual(ask("j'ai perdu mon badge").moduleID, "work_messages")
    }

    func testWhatYouTellYourBoss() {
        XCTAssertEqual(ask("appelle mon chef").moduleID, "work_contacts")
        XCTAssertEqual(ask("envoie un message à mon chef").moduleID, "work_messages")
        XCTAssertEqual(ask("je suis bloqué dans les transports").message, .late)
        XCTAssertEqual(ask("ma paie est pas arrivée").message, .pay)
        XCTAssertEqual(ask("compare ma fiche").moduleID, "payslip_check")
        XCTAssertEqual(ask("je pose une semaine en février").moduleID, "leave")
        XCTAssertEqual(ask("efface tout").page, .settings)
    }

    func testTheAppItself() {
        XCTAssertEqual(ask("ça marche pas").page, .diagnostic)
        XCTAssertEqual(ask("pourquoi l'app compte pas mes heures").page, .diagnostic)
        XCTAssertNotEqual(ask("mon réveil marche pas").page, .diagnostic)
        XCTAssertEqual(ask("mes stats").moduleID, "recaps")
        XCTAssertEqual(ask("je passe à 25h par semaine").page, .employment)
        XCTAssertEqual(ask("j'ai déménagé").page, .places)
        XCTAssertEqual(ask("trouve moi un créneau pour réviser").moduleID, "study_slots")
        XCTAssertEqual(ask("mets en pause").moduleID, "vacation_mode")
        XCTAssertEqual(ask("j'ai pas reçu de notif").moduleID, "smart_notifications")
        for text in ["désactive les rappels", "coupe les rappels", "enlève le rappel de pause"] { XCTAssertEqual(ask(text).moduleID, "smart_notifications", text) }
        for text in ["je pars dans 5 min", "départ dans 10 min", "il faut que je parte à 8h"] { XCTAssertEqual(ask(text).moduleID, "travel_departure", text) }
        XCTAssertEqual(ask("j'arrive dans 10 min").moduleID, "work_messages")
        for text in ["ajoute un deuxième boulot", "j'ai un nouvel employeur", "je veux ajouter mon autre taf"] { XCTAssertEqual(ask(text).page, .employment, text) }
    }

    func testWhatIHaveIsAskedInEveryWay() {
        let wanted: String = ask("j'ai quoi demain").text
        for text in ["qu'est-ce que j'ai demain", "qu'est-ce que j'ai de prévu demain", "qu'est-ce que je fais demain", "j'ai rien demain ?", "qu'est-ce qu'il y a de prévu demain"] {
            XCTAssertEqual(ask(text).text, wanted, text)
        }
        XCTAssertEqual(ask("qu'est-ce que j'ai à faire").moduleID, Todos.moduleID)
        XCTAssertFalse(ask("j'ai rien compris").understood)
        XCTAssertTrue(ask("je veux acheter une switch à 300").text.contains("300 €, c'est 24 h"))
        XCTAssertEqual(ask("mes trophées").moduleID, "trophees")
        XCTAssertEqual(ask("annule netflix").moduleID, Subscriptions.moduleID)
        XCTAssertEqual(ask("j'ai perdu mes heures").page, .backup)
    }

    func testNeverYesWhenItIsNo() {
        XCTAssertTrue(ask("je suis sous le smic ?").text.hasPrefix(facts.contracts[0].hourlyGross ?? 0 < 12.51 ? "T'es" : "Non"))
        let net: AskAnswer = AskRules.answer("combien le smic net", facts: facts, now: now, calendar: cal, netRatio: 80, money: { "\($0)" })
        XCTAssertTrue(net.text.contains("net de l'heure"), net.text)
    }

    func testQuestionsAboutOthersAndRefusals() {
        // « Léa bosse quand ? » ne donne pas tes horaires à toi.
        XCTAssertEqual(ask("Léa bosse quand ?").moduleID, "team_swaps")
        XCTAssertEqual(ask("Tom travaille jeudi ?").moduleID, "team_swaps")
        XCTAssertNotEqual(ask("mon stage commence quand ?").moduleID, "team_swaps")
        XCTAssertEqual(ask("mon patron refuse mes congés").text, "Il peut refuser tes dates, pas tes congés.")
        XCTAssertEqual(ask("si je pose jeudi je perds combien ?").text, "Rien en congé payé. Sans solde, environ 100 € brut.")
        XCTAssertEqual(ask("si je loupe jeudi je perds combien ?").text, "Environ 100 € brut, jeudi 14 janvier.")
        XCTAssertFalse(ask("est-ce que je dépasse mon quota ?").text.contains("pas compris"))
    }

    func testMoneySaidTheWayWeSpeak() {
        func wish(_ text: String) -> QuickWish? { return QuickWish.read(text, categories: ["Repas"], facts: facts, isRunning: false, now: now, calendar: cal) }
        XCTAssertEqual(wish("on m'a filé 15 balles de pourboire"), .tip(cents: 1500, day: nil))
        XCTAssertEqual(wish("un client m'a laissé 5€ de pourboire"), .tip(cents: 500, day: nil))
        XCTAssertEqual(wish("j'ai claqué 30 balles au resto"), .expense(cents: 3000, category: "Repas", day: nil))
        XCTAssertEqual(wish("ma période d'essai finit le 15 février"), .trialEnd(makeDate(cal, 2027, 2, 15, 0, 0)))
        XCTAssertEqual(wish("mon contrat passe à 24h par semaine à partir de lundi"), .contractHours(HoursChange(weeklyHours: 24, from: makeDate(cal, 2027, 1, 18, 0, 0))))
        // Un sens clair, mais les heures manquent : la question revient.
        XCTAssertTrue(ask("baby-sitting vendredi soir").text.hasPrefix("De quelle heure"))
    }

    func testAProfileSaidInASentence() {
        for (text, day) in [("ma paie tombe le 5", 5), ("je suis payé en fin de mois", 0), ("je suis payé le dernier jour du mois", 0), ("la paie tombe le 28 de chaque mois", 28), ("mon salaire arrive le 31", 0)] {
            XCTAssertEqual(JobSaying.payDay(text.folding(options: .diacriticInsensitive, locale: nil)), day, text)
        }
        for text in ["je suis paye le double", "paie le 5 janvier", "je suis paye 12 euros", "quand je suis paye"] { XCTAssertNil(JobSaying.payDay(text), text) }
        XCTAssertEqual(FirstName.said("Je m'appelle Sam."), "Sam")
        XCTAssertEqual(FirstName.said("moi c'est Léa"), "Léa")
        XCTAssertEqual(FirstName.said("je m'appelle Jean-Marc"), "Jean-Marc")
        for text in ["moi c'est bon", "je m'appelle pas Sam", "appelle-moi demain", "Appelle-moi Lundi", "moi c'est samedi"] { XCTAssertNil(FirstName.said(text), text) }
    }

    func testAHomeworkAMealAndALeaveSaidShort() {
        func wish(_ text: String) -> QuickWish? { return QuickWish.read(text, categories: ["Repas"], facts: facts, isRunning: false, now: now, calendar: cal) }
        XCTAssertEqual(wish("j'ai contrôle de maths jeudi"), .homework(subject: "Maths", text: "contrôle de maths", due: at(14, 0)))
        XCTAssertEqual(wish("resto 18€ avec Tom"), .expense(cents: 1800, category: "Repas", day: nil))
        XCTAssertEqual(wish("révise 25 min"), .focus(minutes: 25))
        XCTAssertEqual(wish("je suis arrivé au taf"), .start)
        // Dit un mardi : le lundi qui vient, pas celui d'hier.
        guard case .leave(let leave)? = wish("je pars en congé lundi prochain jusqu'à vendredi") else { return XCTFail("Pas lu") }
        XCTAssertEqual(leave.first, at(18, 0))
        XCTAssertEqual(leave.last, at(22, 0))
    }

    func testCombienPourAndOtherShortForms() {
        XCTAssertEqual(ask("combien pour samedi ?").text, ask("combien je gagne samedi ?").text)
        XCTAssertEqual(ask("combien pour samedi et dimanche ?").text, ask("combien je gagne ce week-end ?").text)
        XCTAssertTrue(ask("combien pour 20h").text.hasPrefix("20 h, environ 250 €"))
        XCTAssertTrue(ask("combien pour samedi 9h-13h ?").text.contains("pour 4 h"))
        XCTAssertEqual(ask("combien pour un iphone").moduleID, "price_tag")
        XCTAssertTrue(ask("je peux dormir jusqu'à quelle heure samedi ?").text.contains("samedi"))
        XCTAssertEqual(ask("mon patron veut pas me payer").moduleID, "work_messages")
        XCTAssertEqual(ask("quels devoirs j'ai ?").moduleID, "homework")
        XCTAssertEqual(ask("on se voit quand avec Tom ?").moduleID, "meet_up")
        // Un avis demandé n'écrit rien.
        let reading: AskReading = AskReading.read("je peux accepter samedi matin 9h-13h", facts: facts, categories: [], subjects: [], now: now, calendar: cal)
        XCTAssertEqual(reading, .question)
    }

    func testLeaveTakenPaydayAndPayslips() {
        XCTAssertEqual(ask("j'ai pris combien de jours de congé ?").text, "Aucun jour de congé noté cette année.")
        XCTAssertFalse(ask("ma paie arrive dans combien de jours ?").text.contains("€"))
        XCTAssertEqual(ask("où sont mes fiches de paie ?").moduleID, "payslip_check")
    }
}
