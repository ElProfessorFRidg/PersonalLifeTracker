import XCTest
@testable import PersonalLifeTracker

final class AskFeastsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 18, 0) }

    private func ask(_ text: String, _ facts: AppFacts = AppFacts()) -> AskAnswer {
        return AskRules.answer(text, facts: facts, now: now, calendar: cal) { "\($0)" }
    }

    /// Dates de 2027 : Pâques le 28 mars, Ascension le 6 mai, Pentecôte le 16 mai.
    func testNamedDays() {
        XCTAssertEqual(ask("C'est quand Noël ?").text, "Samedi 25 décembre, dans 346 jours.")
        XCTAssertTrue(ask("C'est quand Pâques ?").text.hasPrefix("Dimanche 28 mars"))
        XCTAssertTrue(ask("L'Ascension c'est quand ?").text.hasPrefix("Jeudi 6 mai"))
        XCTAssertTrue(ask("C'est quand la fête des mères ?").text.hasPrefix("Dimanche 30 mai"))
        XCTAssertTrue(ask("C'est quand la fête des pères ?").text.hasPrefix("Dimanche 20 juin"))
        XCTAssertTrue(ask("Saint-Valentin c'est quel jour ?").text.hasPrefix("Dimanche 14 février"))
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 2, 14, 14, 0), end: makeDate(cal, 2027, 2, 14, 18, 0), activity: .work)]
        XCTAssertNotNil(ask("La Saint-Valentin c'est quand ?", facts).basis)
    }

    /// « Bonne année ! » se rend, avec le dessin et l'année d'avant.
    func testWishesAreReturned() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: makeDate(cal, 2026, 11, 3, 9, 0), end: makeDate(cal, 2026, 11, 3, 17, 0))]
        let said: AskAnswer = ask("bonne année !", facts)
        XCTAssertEqual(said.text, "Bonne année à toi aussi !")
        XCTAssertEqual(said.basis, "T'as fait 8 heures de taf en 2026.")
        XCTAssertEqual(said.feast, .newYear)
        XCTAssertNil(ask("bonne année").basis)
        XCTAssertEqual(ask("Joyeux Noël").feast, .tree)
        XCTAssertEqual(ask("joyeuses fêtes").text, "Joyeuses fêtes à toi aussi !")
        XCTAssertTrue(ask("c'est quoi mon salaire de janvier").understood)
    }

    /// En 2030 la Pentecôte tombe le 9 juin ; en 2026 le 24 mai ; en 2023 le 28 mai, la fête passe au 4 juin.
    func testMothersDayMovesForPentecost() {
        let early: AskAnswer = AskRules.answer("C'est quand la fête des mères ?", facts: AppFacts(), now: makeDate(cal, 2023, 5, 1, 10, 0), calendar: cal) { "\($0)" }
        XCTAssertTrue(early.text.hasPrefix("Dimanche 4 juin"), early.text)
    }

    func testBridgeCountAndClocks() {
        XCTAssertEqual(ask("C'est quand le prochain pont ?").text, "Ascension, jeudi 6 mai. Pose le vendredi 7 mai, ça fait 4 jours.")
        XCTAssertEqual(ask("Combien de jours fériés cette année ?").text, "11 en 2027, dont 7 du lundi au vendredi.")
        XCTAssertEqual(ask("On change d'heure quand ?").text, "Dimanche 28 mars, dans 74 jours.")
        XCTAssertEqual(ask("On change d'heure quand ?").basis, "Une heure de sommeil en moins.")
    }

    func testWorkQuestionsKeepTheirAnswer() {
        XCTAssertTrue(ask("Je bosse à Noël ?").text.contains("taf"))
        XCTAssertNotEqual(ask("C'est quand les vacances de Noël ?").moduleID, "holiday_outlook")
    }

    /// « Mon prochain cours », sans emploi du temps ; hier et la dernière session, avec des heures.
    func testNothingIsMisunderstood() {
        for one in ["C'est quoi mon prochain cours ?", "J'ai anglais demain ?"] { XCTAssertTrue(ask(one).text.hasPrefix("J'ai aucun cours"), one) }
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 12, 14, 0), end: makeDate(cal, 2027, 1, 12, 18, 0), placeID: nil)]
        XCTAssertEqual(ask("ma dernière session", facts).text, "Mardi 12 janvier, de 14:00 à 18:00.")
        XCTAssertEqual(ask("Qu'est-ce que j'avais hier ?", facts).text, ask("J'ai fait quoi hier ?", facts).text)
        XCTAssertTrue(ask("plus que combien", facts).understood)
    }

    /// Chaque férié de l'année a son dessin, et tous les dessins servent.
    func testEveryHolidayHasItsObject() {
        let names: [String] = [2026, 2027, 2030].flatMap { BilansStats.holidays(year: $0, calendar: cal).map { $0.name } }
        XCTAssertTrue(names.allSatisfy { FeastKind.named($0) != nil })
        XCTAssertEqual(Set(names.compactMap { FeastKind.named($0) }), Set(FeastKind.allCases).subtracting([.heart, .pumpkin, .bouquet]))
        XCTAssertNil(FeastKind.named("Jour férié"))
    }

    /// Le dessin de l'Accueil : le bon jour, et rien les autres jours.
    func testFeastOfTheDay() {
        func on(_ y: Int, _ m: Int, _ d: Int) -> FeastKind? { return FeastKind.today(makeDate(cal, y, m, d, 9, 30), calendar: cal) }
        XCTAssertEqual(on(2026, 12, 25), .tree)
        XCTAssertEqual(on(2027, 1, 1), .newYear)
        XCTAssertEqual(on(2027, 2, 14), .heart)
        XCTAssertEqual(on(2027, 3, 28), .easter)
        XCTAssertEqual(on(2027, 5, 6), .bridge)
        XCTAssertEqual(on(2027, 5, 30), .bouquet)
        XCTAssertEqual(on(2027, 6, 20), .bouquet)
        XCTAssertEqual(on(2027, 10, 31), .pumpkin)
        XCTAssertNil(on(2026, 12, 26))
        XCTAssertNil(on(2027, 1, 13))
    }

    func testAnswersCarryTheirDrawing() {
        XCTAssertEqual(ask("C'est quand Noël ?").feast, .tree)
        XCTAssertEqual(ask("Halloween c'est quand ?").feast, .pumpkin)
        XCTAssertEqual(ask("C'est quand le prochain pont ?").feast, .bridge)
        XCTAssertNil(ask("Combien j'ai bossé cette semaine ?").feast)
    }

    /// Une fête nommée est un jour comme un autre pour les questions de taf.
    func testWorkOnAFeast() {
        XCTAssertEqual(ask("Je bosse à la Saint-Valentin ?").text, "Rien de prévu en taf dimanche 14 février.")
        XCTAssertEqual(ask("Je bosse à Halloween ?").text, "Rien de prévu en taf dimanche 31 octobre.")
        let pentecost: AskAnswer = ask("Le lundi de Pentecôte est payé ?")
        XCTAssertEqual(pentecost.text, "Pas toujours : c'est souvent la journée de solidarité, travaillée sans paie en plus.")
        XCTAssertEqual(pentecost.source?.title, "service-public F39809")
        XCTAssertTrue(ask("C'est quoi la journée de solidarité ?").text.hasPrefix("7 heures"))
        XCTAssertEqual(ask("Noël c'est payé double ?").text, "Le 1er mai, oui, double. Les autres, c'est ta convention qui décide.")
    }

    /// Mardi 12 travaillé, samedi 16 en deux morceaux : les jours libres du mois et le trou du samedi.
    func testDaysOffAndHoles() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 12, 14, 0), end: makeDate(cal, 2027, 1, 12, 18, 0))]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 16, 9, 0), end: makeDate(cal, 2027, 1, 16, 12, 0), activity: .work),
                        ShiftFact(start: makeDate(cal, 2027, 1, 16, 14, 30), end: makeDate(cal, 2027, 1, 16, 18, 0), activity: .work)]
        XCTAssertEqual(ask("J'ai combien de jours off en janvier ?", facts).text, "3 jours libres en janvier 2027, jusqu'au samedi 16 janvier.")
        XCTAssertEqual(ask("Combien de jours libres le mois prochain ?", facts).text, "Ton planning va pas jusque-là.")
        XCTAssertEqual(ask("J'ai un trou samedi ?", facts).text, "Samedi 16 janvier : de 12:00 à 14:30, 2 h 30.")
        XCTAssertEqual(ask("J'ai un trou demain ?", facts).text, "Rien de prévu jeudi 14 janvier.")
        XCTAssertEqual(ask("Combien de week-ends avant les vacances ?", facts).moduleID, "school_calendar")
    }

    /// Ce que le contrat promet, l'adresse du taf, un encouragement tiré du planning.
    func testHoursTakenAwayAndCheer() {
        XCTAssertEqual(ask("On m'a enlevé des heures").source?.title, "service-public F2339")
        XCTAssertEqual(ask("Mon patron peut baisser mes heures ?").message, .schedule)
        XCTAssertNotEqual(ask("Je veux moins d'heures").message, .schedule)
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 12, 14, 0), end: makeDate(cal, 2027, 1, 12, 18, 0))]
        let address: AskAnswer = ask("C'est quoi l'adresse de mon taf ?", facts)
        XCTAssertEqual(address.page, .places, address.text)
        XCTAssertEqual(ask("Motive-moi").text, "Rien de prévu en taf. Profite.")
    }

    /// Chaque fête du calendrier a son mot sur l'Accueil.
    func testFeastsAreGreeted() {
        func said(_ m: Int, _ d: Int) -> String { return AccueilMots.phrase(MotsInput(now: makeDate(cal, 2027, m, d, 10, 0), calendar: cal)) }
        XCTAssertEqual(said(2, 14), "Bonne Saint-Valentin !")
        XCTAssertTrue(said(3, 28).hasPrefix("Joyeuses Pâques !"), said(3, 28))
        XCTAssertEqual(said(5, 30), "Aujourd'hui, c'est la fête des mères.")
        XCTAssertEqual(said(6, 20), "Aujourd'hui, c'est la fête des pères.")
        XCTAssertTrue(said(7, 14).hasPrefix("Bon 14 juillet"))
        XCTAssertTrue(said(10, 31).hasPrefix("Joyeux Halloween !"), said(10, 31))
        var hard: MotsInput = MotsInput(now: makeDate(cal, 2027, 2, 14, 10, 0), calendar: cal)
        XCTAssertEqual(AccueilMots.feast(hard), .heart)
        hard.isRough = true
        XCTAssertNil(AccueilMots.feast(hard))
    }

    /// Un proche, un train, la neige, un rhume : la règle, et le bon message.
    func testLifeHappens() {
        XCTAssertTrue(ask("Mon père est décédé").text.hasSuffix("3 jours, payés."))
        XCTAssertTrue(ask("Ma grand-mère est morte").text.contains("La loi ne prévoit rien"))
        XCTAssertEqual(ask("J'ai un enterrement vendredi").source?.title, "service-public F2278")
        XCTAssertFalse(ask("Je suis mort").text.hasPrefix("Courage à toi"))
        XCTAssertFalse(ask("Mon téléphone est mort").text.hasPrefix("Courage à toi"))
        XCTAssertTrue(ask("Je me marie").text.contains("4 jours"))
        XCTAssertEqual(ask("Mon train est supprimé").scene, .train)
        XCTAssertEqual(ask("Mon père est décédé").scene, .candle)
        XCTAssertEqual(ask("Mon train est supprimé").message, .late)
        XCTAssertEqual(ask("Grève demain").source?.title, "service-public F21019")
        XCTAssertEqual(ask("J'ai le droit de faire grève ?").source?.title, "service-public F117")
        XCTAssertEqual(ask("Il neige, je peux pas venir").source?.title, "service-public F17047")
        XCTAssertEqual(ask("J'ai de la fièvre").message, .sick)
        XCTAssertEqual(ask("J'ai un contrôle vendredi, je peux pas bosser").message, .dayOff)
        XCTAssertEqual(ask("Je peux avoir un jour pour déménager ?").source?.title, "service-public F33902")
    }

    /// Brut, net, et un mois à 20 h par semaine.
    func testPayConversions() {
        XCTAssertEqual(ask("Combien net pour 1000 brut ?").text, "Environ 790.0 net.")
        XCTAssertTrue(ask("1 580 euros net ça fait combien en brut ?").text.hasPrefix("Environ 2000"))
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(cal, 2026, 1, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 12, trialEnd: nil, employerID: nil, employerName: nil, placeIDs: [])]
        XCTAssertTrue(ask("Si je bosse 20h par semaine je gagne combien par mois ?", facts).text.hasPrefix("Environ 1040"))
    }

    /// Le repos entre deux journées, et les jours d'affilée.
    func testRestIsMeasured() {
        XCTAssertTrue(ask("J'ai fini à minuit et je recommence à 7h").text.hasPrefix("7 h de repos : c'est trop court"))
        XCTAssertEqual(ask("J'ai fini à minuit et je recommence à 7h").bars.map { $0.value }, [420, 660])
        XCTAssertTrue(ask("Je finis à 22h30 et je reprends à 10h").text.contains("c'est bon"))
        XCTAssertNil(AskReading.correction("J'ai fini à minuit et je recommence à 7h", facts: AppFacts(), now: now, calendar: cal))
        XCTAssertTrue(ask("J'ai bossé 6 jours d'affilée c'est légal").text.hasPrefix("Oui"))
        XCTAssertTrue(ask("C'est légal 9 jours de suite ?").text.hasPrefix("Seulement si"))
        XCTAssertTrue(ask("14 jours de suite c'est légal ?").text.hasPrefix("Non"))
    }

    /// Les sous, le papier, le planning faux.
    func testEverydayTroubles() {
        XCTAssertEqual(ask("J'ai plus d'argent").message, .advance)
        XCTAssertEqual(ask("Fais-moi un PDF de mes heures").moduleID, "proof_pack")
        XCTAssertEqual(ask("Imprime mon planning").page, .shareWeek)
        XCTAssertEqual(ask("J'ai payé mon loyer").moduleID, "subscriptions")
        XCTAssertTrue(ask("Mon planning est faux").text.contains("samedi 14h 18h"))
        XCTAssertEqual(ask("Je peux arriver plus tard demain ?").message, .schedule)
    }

    /// Le loyer noté une fois sert à la question d'après.
    func testRentIsRemembered() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(cal, 2026, 1, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 10, trialEnd: nil, employerID: nil, employerName: nil, placeIDs: [])]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 20, 9, 0), end: makeDate(cal, 2027, 1, 20, 19, 0), activity: .work)]
        let rent: SubscriptionsData = SubscriptionsData(items: [Subscription(name: "Loyer", cents: 40000, anchor: now, made: now)])
        let known: AskAnswer = AskRules.answer("Combien il me reste après le loyer ?", facts: facts, now: now, calendar: cal, subscriptions: rent, money: { "\($0)" })
        XCTAssertTrue(known.text.hasPrefix("Il manque environ 300"), known.text)
        XCTAssertEqual(ask("Combien il me reste après le loyer ?", facts).moduleID, "subscriptions")
    }

    /// Un CDD ne se quitte pas comme un CDI, et un arrêt n'est ni du taf ni des vacances.
    func testContractAndSickRules() {
        XCTAssertTrue(ask("Je peux démissionner en CDD ?").text.contains("ton patron est d'accord ou si t'as trouvé un CDI"))
        XCTAssertTrue(ask("J'ai droit au chômage si je démissionne ?").text.hasPrefix("Non, en principe"))
        XCTAssertEqual(ask("Est-ce que mon CDD va être renouvelé ?").source?.title, "service-public F38")
        XCTAssertTrue(ask("Je peux bosser pendant mon arrêt ?").text.hasPrefix("Non"))
        XCTAssertTrue(ask("Je peux partir en vacances en arrêt ?").text.hasPrefix("Pas sans l'accord"))
        XCTAssertTrue(ask("C'est quoi la carence ?").text.hasPrefix("Les 3 premiers jours"))
        XCTAssertEqual(ask("J'ai été en retard hier").moduleID, "delay_log")
        XCTAssertEqual(ask("Je suis en retard").message, .late)
    }

    /// Les créneaux d'ici un jour, et ceux qui restent dans le mois.
    func testShiftsAreCounted() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [16, 20, 30].map { ShiftFact(start: makeDate(cal, 2027, 1, $0, 14, 0), end: makeDate(cal, 2027, 1, $0, 18, 0), activity: .work) }
        XCTAssertEqual(ask("Combien de shifts il me reste ce mois ?", facts).text, "3 créneaux ce mois-ci, 12 h.")
        XCTAssertEqual(ask("Je bosse combien d'heures d'ici dimanche ?", facts).text, "4 h, en 1 créneau.")
        XCTAssertEqual(ask("Je bosse combien d'heures d'ici Noël ?", facts).text, "12 h, en 3 créneaux.")
    }

    /// « J'ai acheté… » est un frais, même quand la chose est inconnue.
    func testBoughtThingsAreExpenses() {
        func read(_ text: String) -> QuickWish? { return QuickWish.read(text, categories: ["Repas"], isRunning: false, now: now, calendar: cal) }
        XCTAssertEqual(read("J'ai acheté un sandwich 6,50"), .expense(cents: 650, category: "Repas"))
        XCTAssertEqual(read("J'ai acheté une lampe 25 €"), .expense(cents: 2500, category: nil))
        XCTAssertEqual(read("J'ai payé mon loyer 400 euros"), .expense(cents: 40000, category: "Loyer"))
        // Reçu, pas dépensé.
        XCTAssertEqual(read("J'ai été payé 400 euros"), .paid(cents: 40000))
        XCTAssertNil(read("On m'a pas payé 40 euros"))
    }

    /// L'aide de l'app, et ce qu'on tape à toute vitesse.
    func testAppHelpAndFastTyping() {
        XCTAssertEqual(ask("Je change de téléphone").page, .backup)
        XCTAssertEqual(ask("Ouvre les réglages").page, .settings)
        XCTAssertEqual(ask("L'app a planté").page, .diagnostic)
        XCTAssertTrue(ask("Comment supprimer une session ?").text.hasPrefix("Glisse la ligne"))
        XCTAssertEqual(ask("jpeu pa venir").message, .dayOff)
        XCTAssertEqual(QuickTyping.fixed("jai pa mon planing"), "j'ai pas mon planning")
        XCTAssertEqual(QuickTyping.fixed("kombien jgagn"), "combien je gagne")
    }

    /// Le prochain samedi libre, ceux du mois, et les jours où cours et taf se suivent.
    func testFreeWeekdays() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [16, 30].map { ShiftFact(start: makeDate(cal, 2027, 1, $0, 14, 0), end: makeDate(cal, 2027, 1, $0, 18, 0), activity: .work) }
        facts.shifts.append(ShiftFact(start: makeDate(cal, 2027, 1, 30, 9, 0), end: makeDate(cal, 2027, 1, 30, 11, 0), activity: .education))
        XCTAssertEqual(ask("Mon prochain samedi libre ?", facts).text, "Samedi 23 janvier.")
        XCTAssertEqual(ask("Combien de samedis libres ce mois ?", facts).text, "1 samedi libre d'ici la fin du mois.")
        XCTAssertEqual(ask("J'ai cours et taf le même jour ?", facts).text, "Un seul jour : samedi 30 janvier.")
        XCTAssertFalse(ask("Je suis libre samedi prochain ?", facts).text.hasPrefix("Samedi 23"))
    }

    /// En janvier, « je vais gagner en février » parle du mois qui vient, « j'ai gagné en février » de l'an passé.
    func testMonthYearFollowsTheVerb() {
        func label(_ text: String) -> String? { return AskRules.period(DonneesText.words(text), now: now, calendar: cal)?.label }
        XCTAssertEqual(label("combien je vais gagner en février"), "en février 2027")
        XCTAssertEqual(label("combien je gagne en février"), "en février 2027")
        XCTAssertEqual(label("combien j'ai gagné en février"), "en février 2026")
        XCTAssertEqual(label("combien je gagne en octobre"), "en octobre 2026")
        XCTAssertEqual(label("combien je vais gagner en octobre"), "en octobre 2027")
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(id: UUID(), kind: .cdi, start: makeDate(cal, 2026, 1, 1, 0, 0), end: nil, weeklyHours: 12, hourlyGross: 10, trialEnd: nil, employerID: nil, employerName: nil, placeIDs: [])]
        XCTAssertEqual(ask("Combien j'aurai en juin ?", facts).text, "Environ 520.0 brut en juin 2027, avec les 12 h de ton contrat.")
    }

    /// Ce qu'on dit en arrivant, en partant, ou quand le planning bouge.
    func testWhatIsSaidAtWork() {
        XCTAssertEqual(QuickWish.read("Je viens de commencer", categories: [], isRunning: false, now: now, calendar: cal), .start)
        XCTAssertEqual(QuickWish.read("Je viens de finir", categories: [], isRunning: true, now: now, calendar: cal), .stop)
        XCTAssertEqual(ask("Il manque un dimanche sur ma paie").message, .pay)
        XCTAssertEqual(ask("On m'a appelé pour bosser ce soir").moduleID, "last_minute_offer")
        XCTAssertEqual(ask("Je veux acheter un iPhone").moduleID, "price_tag")
        XCTAssertEqual(ask("Je veux partir en vacances en août").message, .leave)
        XCTAssertEqual(ask("Ils ont changé mon planning").page, .planningImport)
        XCTAssertTrue(ask("Je remplace Emma samedi").text.hasPrefix("À quelle heure ? Dis « samedi"))
    }

    func testAskingForADayOff() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 16, 14, 0), end: makeDate(cal, 2027, 1, 16, 18, 0), activity: .work)]
        for one in ["Je veux mon samedi", "Demande mon samedi", "Je veux pas bosser samedi", "Je peux avoir mon samedi ?"] {
            XCTAssertEqual(ask(one, facts).message, .dayOff, one)
        }
        XCTAssertTrue(ask("Je veux mon dimanche", facts).text.hasPrefix("Pas besoin"))
        XCTAssertEqual(ask("Je veux des congés du 3 au 10 août", facts).message, .leave)
    }

    /// Matins, soirs et dimanches : comptés, pas confondus avec le prochain créneau.
    func testMorningsEveningsAndSundays() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 16, 8, 0), end: makeDate(cal, 2027, 1, 16, 12, 0), activity: .work),
                        ShiftFact(start: makeDate(cal, 2027, 1, 18, 17, 0), end: makeDate(cal, 2027, 1, 18, 21, 0), activity: .work),
                        ShiftFact(start: makeDate(cal, 2027, 1, 20, 17, 0), end: makeDate(cal, 2027, 1, 20, 20, 0), activity: .work)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 10, 9, 0), end: makeDate(cal, 2027, 1, 10, 13, 0))]
        XCTAssertEqual(ask("Combien de matins ce mois ?", facts).text, "1 matin au taf ce mois-ci.")
        XCTAssertEqual(ask("Combien de soirs ce mois ?", facts).text, "2 soirs au taf ce mois-ci.")
        XCTAssertEqual(ask("Mes dimanches travaillés", facts).text, "1 dimanche travaillé cette année.")
        XCTAssertEqual(ask("Je suis en CDI ou en CDD ?", facts).page, .employment)
        XCTAssertEqual(ask("Quel âge j'ai ?", facts).moduleID, "age_rules")
    }
}
