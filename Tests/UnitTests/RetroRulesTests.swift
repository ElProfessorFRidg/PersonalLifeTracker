import XCTest
@testable import PersonalLifeTracker

/// Chiffre du jour et rétro. Lundi 16 novembre 2026 en UTC, durées exactes, tout est calculé à la main.
final class RetroRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func day(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        return makeDate(cal, 2026, month, day, hour, minute)
    }

    /// Une session de `hours` heures à partir de 14 h.
    private func taf(_ month: Int, _ date: Int, hours: Int, confirmed: Bool = true, activity: ActivityType = .work) -> SessionFact {
        return SessionFact(activity: activity, start: day(month, date, 14), end: day(month, date, 14 + hours), isConfirmed: confirmed, placeName: "Épicerie")
    }

    private func facts(_ sessions: [SessionFact], shifts: [ShiftFact] = [], contracts: [ContractFact] = []) -> AppFacts {
        return AppFacts(sessions: sessions, shifts: shifts, contracts: contracts, base: .exact)
    }

    private func plain(_ text: String?) -> String? { return text?.replacingOccurrences(of: "\u{00A0}", with: " ") }
    private func page(_ retro: Retro?, _ id: String) -> RetroPage? { return retro?.pages.first(where: { $0.id == id }) }
    private func big(_ retro: Retro?, _ id: String) -> String? { return plain(page(retro, id)?.big.joined(separator: " ")) }
    private func title(_ retro: Retro?, _ id: String) -> String? { return plain(page(retro, id)?.title) }
    private func kicker(_ retro: Retro?, _ id: String) -> String? { return plain(page(retro, id)?.kicker) }
    private func text(_ retro: Retro?, _ id: String) -> String? { return plain(page(retro, id)?.text) }
    private func rows(_ retro: Retro?, _ id: String) -> [String]? {
        return page(retro, id)?.rows.map { plain([$0.title, $0.detail, $0.value].filter { !$0.isEmpty }.joined(separator: " | ")) ?? "" }
    }

    private func year(_ sessions: [SessionFact], leaves: [LeaveFact] = [], gross: String? = nil, now: Date? = nil) -> Retro? {
        var f: AppFacts = facts(sessions.sorted { $0.start < $1.start })
        f.leaves = leaves
        let interval: DateInterval = FactPeriods.year(day(12, 24), calendar: cal)
        return RetroRules.make(.year, interval: interval, facts: f, gross: gross, now: now ?? day(12, 24, 9), calendar: cal)
    }

    // MARK: Quand

    func testRetroIsOfferedAtTheRightMoment() {
        func kinds(_ now: Date) -> [RetroKind] { return RetroRules.offered(now: now, calendar: cal).map { $0.kind } }
        XCTAssertEqual(kinds(day(11, 15, 17, 59)), [])
        XCTAssertEqual(kinds(day(11, 15, 18)), [.week])
        XCTAssertEqual(kinds(day(11, 17, 23)), [.week])
        XCTAssertEqual(kinds(day(11, 18, 8)), [])
        XCTAssertEqual(kinds(day(11, 30, 19)), [.month, .week])
        XCTAssertEqual(kinds(day(12, 3, 9)), [.month])
        XCTAssertEqual(kinds(day(12, 24, 9)), [.year])
        XCTAssertEqual(kinds(makeDate(cal, 2027, 1, 2, 9, 0)), [.year, .month])
        XCTAssertEqual(kinds(makeDate(cal, 2027, 1, 11, 9, 0)), [.week])
    }

    private func offer(_ f: AppFacts, opened: Set<String> = [], hidden: Set<String> = [], now: Date? = nil) -> RetroOffer? {
        return RetroRules.offer(facts: f, opened: opened, hidden: hidden, now: now ?? nov16(9, 0), calendar: cal)
    }

    /// Ouvert, il reste sur l'Accueil pour être revu. Masqué, il s'en va.
    func testOneAlreadyOpenedStaysToBeSeenAgain() {
        let f: AppFacts = facts([taf(11, 10, hours: 4), taf(11, 12, hours: 5)])
        let first: RetroOffer? = offer(f)
        XCTAssertEqual(first?.retro.title, "Ta semaine")
        XCTAssertEqual(first?.isOpened, false)
        let id: String = first?.retro.id ?? ""
        XCTAssertEqual(offer(f, opened: [id])?.isOpened, true)
        XCTAssertEqual(offer(f, opened: [id])?.retro, first?.retro)
        XCTAssertEqual(first?.retro.againTitle, "Revoir ta semaine")
        XCTAssertNil(offer(f, hidden: [id]))
        XCTAssertNil(offer(f, opened: [id], hidden: [id]))
        XCTAssertNil(offer(f, opened: [id], now: day(11, 18, 8)))
    }

    /// Dimanche 27 décembre au soir : l'année d'abord, la semaine quand l'année est déjà ouverte, puis l'année à revoir.
    func testANewOneComesBeforeOneToSeeAgain() {
        let f: AppFacts = facts([taf(12, 21, hours: 4), taf(12, 22, hours: 4), taf(12, 23, hours: 5)])
        let evening: Date = day(12, 27, 19)
        let year: RetroOffer? = offer(f, now: evening)
        XCTAssertEqual(year?.retro.kind, .year)
        let week: RetroOffer? = offer(f, opened: [year?.retro.id ?? ""], now: evening)
        XCTAssertEqual(week?.retro.kind, .week)
        XCTAssertEqual(week?.isOpened, false)
        XCTAssertNil(year?.seen)
        XCTAssertEqual(week?.seen?.retro.againTitle, "Revoir ton année 2026")
        XCTAssertNil(offer(f, opened: [year?.retro.id ?? ""], hidden: [year?.retro.id ?? ""], now: evening)?.seen)
        let again: RetroOffer? = offer(f, opened: [year?.retro.id ?? "", week?.retro.id ?? ""], now: evening)
        XCTAssertEqual(again?.retro.againTitle, "Revoir ton année 2026")
        XCTAssertEqual(again?.isOpened, true)
    }

    /// Trois sessions suffisent, comme pour le bilan affiché au-dessus.
    func testAShortYearHasItsRetro() {
        XCTAssertNil(year([taf(12, 21, hours: 4), taf(12, 22, hours: 4)]))
        XCTAssertNil(year([taf(12, 21, hours: 4), taf(12, 22, hours: 4), taf(12, 23, hours: 5, confirmed: false)]))
        let short: Retro? = year([taf(12, 21, hours: 4), taf(12, 22, hours: 4), taf(12, 23, hours: 5)])
        XCTAssertEqual(short?.pages.map { $0.id }, ["debut", "total", "devine", "jour", "lieu", "heure", "record", "bocal"])
        XCTAssertEqual(big(short, "total"), "13 h")
    }

    // MARK: Semaine

    /// Du 9 au 15 : 4 h + 5 h = 9 h en deux jours. Du 2 au 8 : 6 h. Contrat de 7 h : 2 h en plus.
    func testWeekTellsHoursGapAndWhatComesNext() {
        let contract: ContractFact = ContractFact(start: day(9, 1), weeklyHours: 7)
        let next: ShiftFact = ShiftFact(start: nov17(18, 0), end: nov17(21, 0))
        let f: AppFacts = facts([taf(10, 20, hours: 3), taf(11, 4, hours: 6), taf(11, 10, hours: 4), taf(11, 12, hours: 5)], shifts: [next], contracts: [contract])
        let retro: Retro? = offer(f)?.retro
        XCTAssertEqual(retro?.pages.map { $0.id }, ["debut", "total", "contrat", "jours", "suite", "bocal"])
        XCTAssertEqual(big(retro, "debut"), "Semaine 46")
        XCTAssertEqual(text(retro, "debut"), "2 sessions.\nOn remplit ta brouette.")
        XCTAssertEqual(big(retro, "total"), "9 h")
        XCTAssertEqual(text(retro, "total"), "En **2 jours**, 3 h de plus que la semaine d'avant.")
        XCTAssertEqual(title(retro, "contrat"), "2 h en plus")
        XCTAssertEqual(rows(retro, "contrat"), ["Fait | 9 h", "Contrat | 7 h"])
        XCTAssertEqual(page(retro, "contrat")?.art, .crate(done: 9, target: 7))
        XCTAssertEqual(kicker(retro, "jours"), "Jeudi, ta plus grosse journée")
        XCTAssertEqual(big(retro, "jours"), "5 h")
        XCTAssertEqual(page(retro, "jours")?.art, .lines([[], [RetroStack(.work, 4)], [], [RetroStack(.work, 5)], [], [], []],
                                                         names: ["lun", "mar", "mer", "jeu", "ven", "sam", "dim"], peak: 3))
        XCTAssertEqual(big(retro, "suite"), "3 h")
        XCTAssertEqual(text(retro, "suite"), "Ça reprend **mardi à 18:00**.")
        XCTAssertEqual(page(retro, "suite")?.art, .queue(.work, 3))
        XCTAssertEqual(page(retro, "bocal")?.isJar, true)
        XCTAssertEqual(retro?.jar.stacks, [RetroStack(.work, 9)])
        XCTAssertEqual(retro?.jar.facts.map { "\($0.title) \(plain($0.value) ?? "")" }, ["Jours de taf 2", "Plus gros jour Jeudi", "Plus longue journée 5 h"])
        XCTAssertEqual(retro?.jar.caption, "de taf, semaine 46")
    }

    /// Une session sans réponse n'est pas comptée, et c'est dit. L'écart avec le contrat attend la réponse.
    func testWaitingSessionIsLeftOutAndSaid() {
        let contract: ContractFact = ContractFact(start: day(9, 1), weeklyHours: 7)
        let f: AppFacts = facts([taf(11, 10, hours: 4), taf(11, 11, hours: 3), taf(11, 12, hours: 5, confirmed: false)], contracts: [contract])
        let retro: Retro? = offer(f)?.retro
        XCTAssertEqual(big(retro, "total"), "7 h")
        XCTAssertEqual(text(retro, "total"), "En **2 jours**. 1 session à confirmer n'est pas comptée.")
        XCTAssertNil(page(retro, "contrat"))
    }

    func testAnEmptyWeekHasNoRetro() {
        XCTAssertNil(offer(facts([taf(11, 10, hours: 4)])))
    }

    // MARK: Année

    /// Octobre : 8 fois 4 h = 32 h. Novembre : 2 fois 5 h = 10 h. Rien de l'année d'avant, et l'année n'est pas finie : pas de comparaison.
    func testYearStillRunning() {
        let retro: Retro? = year((1...8).map { taf(10, $0, hours: 4) } + [taf(11, 10, hours: 5), taf(11, 12, hours: 5)])
        XCTAssertEqual(retro?.title, "Ton année 2026")
        XCTAssertEqual(big(retro, "debut"), "2026")
        XCTAssertEqual(big(retro, "total"), "42 h")
        XCTAssertEqual(page(retro, "total")?.minutes, 42 * 60)
        XCTAssertEqual(text(retro, "total"), "En **10 jours**.")
        XCTAssertEqual(kicker(retro, "mois"), "Octobre, ton plus gros mois")
        XCTAssertEqual(big(retro, "mois"), "32 h")
        XCTAssertEqual(text(retro, "mois"), "Le plus calme : **novembre**, 10 h.")
        XCTAssertEqual(page(retro, "mois")?.peak, 9)
        // Une pièce par heure, et décembre, encore en cours, en plus pâle.
        XCTAssertEqual(page(retro, "mois")?.art, .columns(Array(repeating: [], count: 9) + [[RetroStack(.work, 32)], [RetroStack(.work, 10)], []],
                                                          peak: 9, unfinished: 11, isLeading: false))
        XCTAssertEqual(page(retro, "total")?.unit, "")
        XCTAssertEqual(title(retro, "lieu"), "Épicerie, encore toi")
        XCTAssertEqual(rows(retro, "lieu"), ["Épicerie | 10 passages | 42 h"])
        XCTAssertNil(page(retro, "brut"))
        XCTAssertNil(page(retro, "partage"))
        XCTAssertNil(page(retro, "duo"))
        XCTAssertEqual(page(retro, "bocal")?.kicker, "Bien joué. L'année n'est pas finie, profites-en.")
    }

    /// Les pourboires notés sont dans le récap, avec le brut ou tout seuls. Jamais sur une semaine.
    func testTipsAreInTheRecap() {
        var known: AppFacts = facts((1...8).map { taf(10, $0, hours: 4) } + [taf(11, 10, hours: 5), taf(11, 12, hours: 5)])
        known.sessions.sort { $0.start < $1.start }
        let interval: DateInterval = FactPeriods.year(day(12, 24), calendar: cal)
        func made(_ gross: String?, _ tips: String?) -> Retro? {
            return RetroRules.make(.year, interval: interval, facts: known, gross: gross, tips: tips, now: day(12, 24, 9), calendar: cal)
        }
        XCTAssertEqual(text(made("≈ 512 €", "48 €"), "brut"), "Brut, sans les primes. Et **48 €** de pourboires.")
        XCTAssertEqual(big(made(nil, "48 €"), "brut"), "48 €")
        XCTAssertNil(page(made(nil, nil), "brut"))
    }

    /// Le bocal se partage : jamais de lieu ni d'argent, même quand les pages en parlent.
    func testTheJarKeepsPlaceAndMoneyOut() {
        let retro: Retro? = year((1...8).map { taf(10, $0, hours: 4) } + [taf(11, 10, hours: 5), taf(11, 12, hours: 5)], gross: "≈ 512,40 €")
        XCTAssertEqual(big(retro, "brut"), "≈ 512,40 €")
        guard let jar = retro?.jar else { return XCTFail("pas de bocal") }
        let all: String = ([jar.value, jar.caption] + jar.facts.flatMap { [$0.title, $0.value] }).joined(separator: " ")
        XCTAssertFalse(all.contains("€") || all.contains("Épicerie") || all.contains("512"), all)
        XCTAssertEqual(jar.caption, "de taf en 2026")
        XCTAssertEqual(jar.facts.map { $0.title }, ["Jours de taf", "Plus gros mois", "Plus gros jour", "Plus longue journée"])
    }

    /// Septembre 6 h, octobre 8 h, novembre 5 h : trois choix dans l'ordre du calendrier, un seul est juste, et la page d'après le dit.
    func testRiddleIsAnsweredByTheNextPage() {
        let retro: Retro? = year((1...3).map { taf(9, $0, hours: 2) } + (1...4).map { taf(10, $0, hours: 2) } + (2...6).map { taf(11, $0, hours: 1) })
        let ids: [String] = retro?.pages.map { $0.id } ?? []
        XCTAssertEqual(page(retro, "devine")?.choices.map { $0.title }, ["Septembre", "Octobre", "Novembre"])
        XCTAssertEqual(page(retro, "devine")?.choices.filter { $0.isRight }.map { $0.title }, ["Octobre"])
        XCTAssertEqual(ids.firstIndex(of: "devine").map { ids[$0 + 1] }, "mois")
        XCTAssertEqual(ids.filter { $0 == "devine" }.count, 1)
    }

    /// La ville vient juste avant le bocal, et seulement si deux mois ont servi.
    func testTheYearEndsInItsCity() {
        let retro: Retro? = year((1...3).map { taf(9, $0, hours: 2) } + (1...4).map { taf(10, $0, hours: 2) })
        XCTAssertEqual(retro?.pages.suffix(2).map { $0.id }, ["ville", "bocal"])
        XCTAssertEqual(page(retro, "ville")?.city.count, 12)
        XCTAssertEqual(text(retro, "ville"), "**7 immeubles** sortis de terre.")
        XCTAssertNil(page(year((1...7).map { taf(10, $0, hours: 2) }), "ville"))
    }

    /// Deux mois seulement : la devinette porte sur le jour de la semaine, juste avant sa page.
    func testRiddleFallsBackOnTheWeekday() {
        // Lundis 5, 12, 19 octobre : 4 h. Mardis 6 et 13 : 3 h. Mercredi 7 : 2 h. Lundis 2, 9, 16, 23 novembre : 4 h.
        let retro: Retro? = year([5, 12, 19].map { taf(10, $0, hours: 4) } + [6, 13].map { taf(10, $0, hours: 3) } + [taf(10, 7, hours: 2)]
                                 + [2, 9, 16, 23].map { taf(11, $0, hours: 4) })
        let ids: [String] = retro?.pages.map { $0.id } ?? []
        XCTAssertEqual(page(retro, "devine")?.choices.map { $0.title }, ["Lundi", "Mardi", "Mercredi"])
        XCTAssertEqual(ids.firstIndex(of: "devine").map { ids[$0 + 1] }, "jour")
        XCTAssertEqual(kicker(retro, "jour"), "Lundi, ton plus gros jour")
        XCTAssertEqual(big(retro, "jour"), "28 h")
        XCTAssertEqual(text(retro, "jour"), "Contre 2 h le mercredi.")
    }

    /// Octobre 2026 : 5 samedis, 4 dimanches. Taf les samedis 3, 10, 17 et le dimanche 4, cours le lundi 5. Le jeudi 8, un arrêt.
    func testWeekendPageCountsSaturdaysAndRest() {
        var f: AppFacts = facts([taf(9, 30, hours: 3), taf(10, 3, hours: 4), taf(10, 4, hours: 4), taf(10, 10, hours: 4), taf(10, 17, hours: 4),
                                 SessionFact(activity: .education, start: day(10, 5, 8), end: day(10, 5, 12))].sorted { $0.start < $1.start })
        f.leaves = [LeaveFact(startDay: day(10, 8), endDay: day(10, 8), kind: "sick")]
        let interval: DateInterval = FactPeriods.month(day(10, 15), calendar: cal)
        let retro: Retro? = RetroRules.make(.month, interval: interval, facts: f, gross: nil, now: day(11, 16, 12), calendar: cal)
        XCTAssertEqual(plain(title(retro, "weekend")), "3 samedis sur 5 au taf")
        // 31 jours, moins 4 de taf, 1 de cours et 1 d'arrêt.
        XCTAssertEqual(plain(text(retro, "weekend")), "Et **1 dimanche sur 4**.\nT'as eu **25 jours de repos**, sans taf ni cours.")
        XCTAssertEqual(page(retro, "weekend")?.art, .lines([[RetroStack(.work, 3)], [RetroStack(.work, 1)]], names: ["sam", "dim"], peak: 0))
    }

    /// Taf 40 h, cours 8 h, sur deux jours communs. 14 h à 18 h tous les jours de taf.
    func testShareDuoAndRushHour() {
        let lessons: [SessionFact] = [1, 2].map { SessionFact(activity: .education, start: day(10, $0, 8), end: day(10, $0, 12), placeName: "Lycée") }
        let retro: Retro? = year((1...10).map { taf(10, $0, hours: 4) } + lessons)
        XCTAssertEqual(title(retro, "partage"), "Le taf, 83 % de tes heures")
        XCTAssertEqual(rows(retro, "partage"), ["Taf | 83 % | 40 h", "Cours | 17 % | 8 h"])
        XCTAssertEqual(page(retro, "partage")?.art, .columns([[RetroStack(.work, 40)], [RetroStack(.education, 8)]], peak: nil, unfinished: nil, isLeading: true))
        XCTAssertEqual(big(retro, "duo"), "2 fois")
        XCTAssertEqual(page(retro, "duo")?.art, .pairs(2))
        XCTAssertEqual(title(retro, "heure"), "14 h, ton heure de pointe")
        XCTAssertEqual(text(retro, "heure"), "Tous tes jours de taf y passent.")
        XCTAssertEqual(title(retro, "record"), "8 h en un seul jour")
        XCTAssertEqual(rows(retro, "record"), ["Lycée | 08:00 à 12:00 | 4 h", "Épicerie | 14:00 à 18:00 | 4 h"])
        XCTAssertEqual(page(retro, "record")?.art, .tower([RetroStack(.education, 4), RetroStack(.work, 4)]))
        XCTAssertEqual(rows(retro, "lieu"), ["Épicerie | 10 passages | 40 h", "Lycée | 2 passages | 8 h"])
        XCTAssertEqual(page(retro, "lieu")?.art, .houses([[RetroStack(.work, 40)], [RetroStack(.education, 8)]]))
        // Le bocal contient les deux, et son étiquette compte les deux.
        XCTAssertEqual(retro?.jar.stacks, [RetroStack(.work, 40), RetroStack(.education, 8)])
        XCTAssertEqual(plain(retro?.jar.value), "48 h")
        XCTAssertEqual(retro?.jar.caption, "de taf et de cours en 2026")
        XCTAssertEqual(retro?.jar.facts.map { "\($0.title) \(plain($0.value) ?? "")" }, ["Taf 40 h", "Cours 8 h", "Plus longue journée 8 h"])
    }

    /// Du 11 au 24 octobre, rien : 14 jours. Avec un arrêt maladie dedans, la page n'existe pas.
    func testLongestBreakStaysSilentAboutSickLeave() {
        let list: [SessionFact] = (1...10).map { taf(10, $0, hours: 4) } + [taf(10, 25, hours: 4)]
        XCTAssertEqual(title(year(list), "calme"), "14 jours sans taf")
        XCTAssertEqual(text(year(list), "calme"), "Du **11 octobre** au **24 octobre**.\nTa plus longue coupure.")
        XCTAssertNil(page(year(list, leaves: [LeaveFact(startDay: day(10, 12), endDay: day(10, 14), kind: "sick")]), "calme"))
        XCTAssertNotNil(page(year(list, leaves: [LeaveFact(startDay: day(10, 12), endDay: day(10, 14), kind: "paid")]), "calme"))
    }

    /// 19 h à 23 h trois fois, dont une finie à 0 h 30 le lendemain : elle reste au soir où elle a commencé.
    func testEveningsAndMornings() {
        let base: [SessionFact] = (1...8).map { taf(10, $0, hours: 4) }
        let evenings: [SessionFact] = [12, 13].map { SessionFact(start: day(10, $0, 19), end: day(10, $0, 23)) }
            + [SessionFact(start: day(10, 14, 19), end: day(10, 15, 0, 30))]
        XCTAssertEqual(title(year(base + evenings), "soirs"), "3 soirs au taf")
        XCTAssertEqual(text(year(base + evenings), "soirs"), "Après 21 h. Le plus tard : **00:30**, le 14 octobre.")
        let mornings: [SessionFact] = [12, 13, 14, 15].map { SessionFact(start: day(10, $0, 6, $0), end: day(10, $0, 9)) }
        XCTAssertEqual(title(year(base + mornings), "matins"), "4 matins au taf")
        XCTAssertEqual(text(year(base + mornings), "matins"), "Avant 8 h. Le plus tôt : **06:12**, le 12 octobre.")
        XCTAssertNil(page(year(base), "soirs"))
    }

    /// 11 fois 9 h et 1 fois 1 h 30 : 100 h 30. Le bocal arrondit à l'heure du dessous, la page garde les minutes.
    func testTheJarDropsMinutesFromAHundredHours() {
        let short: SessionFact = SessionFact(start: day(11, 1, 14), end: day(11, 1, 15, 30))
        let retro: Retro? = year((1...11).map { taf(10, $0, hours: 9) } + [short])
        XCTAssertEqual(big(retro, "total"), "100 h 30")
        XCTAssertEqual(plain(retro?.jar.value), "100 h")
    }

    /// 13 fois 4 h = 52 h, soit deux jours et nuits pleins.
    func testLongTotalsAreSaidInDays() {
        XCTAssertEqual(text(year((1...13).map { taf(10, $0, hours: 4) }), "total"), "En **13 jours**. Mis bout à bout, ça fait **2 jours et nuits**.")
        // 17 fois 4 h = 68 h : plus près de trois que de deux.
        XCTAssertEqual(text(year((1...17).map { taf(10, $0, hours: 4) }), "total"), "En **17 jours**. Mis bout à bout, ça fait **presque 3 jours et nuits**.")
    }

    /// Sans taf, tout parle des cours.
    func testStudentsWithoutAJobGetTheirOwn() {
        let retro: Retro? = year((1...10).map { taf(10, $0, hours: 4, activity: .education) })
        XCTAssertEqual(page(retro, "total")?.kicker, "Tu as eu cours")
        XCTAssertEqual(retro?.jar.caption, "de cours en 2026")
        XCTAssertEqual(retro?.jar.facts.first?.title, "Jours de cours")
    }

    /// 13 fois 10 h = 130 h : une pièce vaut 2 h, c'est écrit une fois, et le compte est le même partout.
    func testBigTotalsSayWhatAPieceIsWorth() {
        let retro: Retro? = year((1...13).map { taf($0 < 8 ? 9 : 10, $0, hours: 9) } + (14...26).map { taf(10, $0, hours: 1) }, gross: "≈ 512 €")
        XCTAssertEqual(plain(page(retro, "total")?.unit), "1 carré = 2 h")
        XCTAssertEqual(page(retro, "total")?.art, .pile(.work, 65, isGold: false))
        XCTAssertEqual(page(retro, "brut")?.art, .pile(.work, 65, isGold: true))
        XCTAssertEqual(retro?.jar.stacks, [RetroStack(.work, 65)])
        guard case .columns(let months, _, _, _)? = page(retro, "mois")?.art else { return XCTFail("pas de colonnes") }
        XCTAssertEqual(months.map { (column: [RetroStack]) -> Int in Int(column.first?.count ?? 0) }.reduce(0, +), 65)
    }

    func testThousandsAreReadable() {
        XCTAssertEqual(plain(RetroPages.hours(1527 * 60)), "1 527 h")
        XCTAssertEqual(plain(RetroPages.hours(1005 * 60 + 30)), "1 005 h 30")
        XCTAssertEqual(plain(RetroPages.hours(999 * 60)), "999 h")
    }

    /// Règles de la maison : ni tiret long, ni vouvoiement, et des titres qui tiennent en trois lignes.
    func testEveryPageFollowsTheHouseRules() {
        let lessons: [SessionFact] = [1, 2].map { SessionFact(activity: .education, start: day(10, $0, 8), end: day(10, $0, 12)) }
        let all: [Retro?] = [year((1...8).map { taf(9, $0, hours: 4) } + (1...12).map { taf(10, $0, hours: 9) } + [taf(12, 1, hours: 5)] + lessons, gross: "≈ 512 €")]
        for item in all.compactMap({ $0 }).flatMap({ $0.pages }) {
            XCTAssertFalse(item.spoken.contains("—") || item.spoken.contains("–") || item.spoken.contains("**"), item.spoken)
            XCTAssertNil(item.spoken.range(of: "\\b(vous|votre|vos)\\b", options: .regularExpression), item.spoken)
            XCTAssertLessThanOrEqual(item.title.count, 40, item.title)
            XCTAssertLessThanOrEqual(item.text.count, 130, item.text)
        }
    }

    func testMonthTitleElides() {
        XCTAssertEqual(RetroRules.title(.month, interval: FactPeriods.month(day(10, 5), calendar: cal), calendar: cal), "Ton mois d'octobre")
        XCTAssertEqual(RetroRules.title(.month, interval: FactPeriods.month(day(12, 5), calendar: cal), calendar: cal), "Ton mois de décembre")
    }

    // MARK: Rappels

    private func reminders(_ f: AppFacts, week: Bool = true, now: Date) -> [ModuleReminder] {
        return RetroRules.reminders(facts: f, announcesWeek: week, now: now, calendar: cal)
    }

    func testTheMonthReminderSaysTheDifference() {
        let f: AppFacts = facts([taf(10, 6, hours: 4), taf(11, 16, hours: 4), taf(11, 17, hours: 4)])
        XCTAssertEqual(reminders(f, now: day(11, 18, 9)).first?.body, "≈\u{00A0}8 h de taf, 4 h de plus que le mois d'avant.")
        XCTAssertEqual(RetroRules.yearLine(FactPeriods.month(day(12, 5), calendar: cal), facts: f, now: day(12, 18, 9), calendar: cal), "≈\u{00A0}12 h de taf cette année. Devine ton plus gros mois.")
    }

    /// Deux sessions cette semaine, du taf mardi prochain : dimanche 22 à 18 h, et lundi 30 pour le mois.
    func testRemindersFallOnTheEveningTheRetroOpens() {
        let f: AppFacts = facts([taf(11, 16, hours: 4), taf(11, 17, hours: 4)], shifts: [ShiftFact(start: day(11, 24, 18), end: day(11, 24, 21))])
        let list: [ModuleReminder] = reminders(f, now: day(11, 18, 9))
        XCTAssertEqual(list.map { $0.key }, ["month0", "week0"])
        XCTAssertEqual(list.map { $0.date }, [day(11, 30, 18), day(11, 22, 18)])
        XCTAssertEqual(list.first?.title, "Ton mois de novembre en chiffres")
        XCTAssertEqual(list.first?.body, "≈\u{00A0}11 h de taf. Et ta plus longue journée ?")
        XCTAssertTrue(list.last?.body.hasPrefix("Et la suivante : 3 h de taf") ?? false)
        for r in list { XCTAssertFalse(RetroRules.offered(now: r.date, calendar: cal).isEmpty) }
        XCTAssertEqual(reminders(f, week: false, now: day(11, 18, 9)).map { $0.key }, ["month0"])
    }

    /// Rien de noté, rien de prévu, pas de contrat : personne n'est relancé.
    func testNobodyIsCalledBackForNothing() {
        XCTAssertEqual(reminders(facts([]), now: day(11, 18, 9)), [])
        let contract: ContractFact = ContractFact(start: day(9, 1), weeklyHours: 10)
        XCTAssertEqual(reminders(facts([taf(10, 1, hours: 4), taf(10, 2, hours: 4)], contracts: [contract]), now: day(11, 18, 9)), [])
        // Encore du taf il y a six jours : le contrat suffit pour annoncer la semaine et le mois qui viennent.
        XCTAssertEqual(reminders(facts([taf(11, 12, hours: 4)], contracts: [contract]), now: day(11, 18, 9)).map { $0.key }, ["month1", "week1"])
    }

    /// Dimanche 31 janvier 2027 finit la semaine et le mois : un seul rappel. En décembre, c'est l'année qui est annoncée.
    func testOneReminderPerEvening() {
        let contract: ContractFact = ContractFact(start: day(9, 1), weeklyHours: 10)
        let january: AppFacts = facts([26, 27].map { SessionFact(start: makeDate(cal, 2027, 1, $0, 14, 0), end: makeDate(cal, 2027, 1, $0, 18, 0)) },
                                      contracts: [contract])
        let list: [ModuleReminder] = reminders(january, now: makeDate(cal, 2027, 1, 28, 9, 0))
        XCTAssertEqual(list.filter { $0.date == makeDate(cal, 2027, 1, 31, 18, 0) }.map { $0.key }, ["month0"])
        let december: AppFacts = facts([taf(12, 1, hours: 4), taf(12, 2, hours: 4)])
        XCTAssertEqual(reminders(december, now: day(12, 24, 9)).first?.title, "Ton année 2026 en chiffres")
    }

    func testSeenRetrosAreRememberedOnce() {
        let raw: String = RetroSeen.adding("week-1", to: RetroSeen.adding("month-2", to: RetroSeen.adding("week-1", to: "")))
        XCTAssertEqual(raw, "week-1\nmonth-2")
        XCTAssertEqual(RetroSeen.set(raw), ["week-1", "month-2"])
    }

    // MARK: Chiffre du jour

    func testNoFigureWithoutEnoughSessions() {
        XCTAssertNil(ChiffreDuJourRules.today(facts: facts([taf(11, 10, hours: 4)]), now: nov16(9, 0), calendar: cal))
    }

    /// 48 h jusqu'au 14, puis 4 h le 15 : le cap des 50 h est passé hier.
    func testAFreshMilestoneComesFirstThenGoesAway() {
        let before: [SessionFact] = (1...6).map { taf(11, $0, hours: 8) }
        let f: AppFacts = facts(before + [taf(11, 15, hours: 4)])
        XCTAssertEqual(ChiffreDuJourRules.today(facts: f, now: nov16(9, 0), calendar: cal)?.value, "50 h")
        XCTAssertNil(ChiffreDuJourRules.milestone(facts: f, now: nov17(9, 0), calendar: cal))
    }

    func testFiguresAreTrueAndTakeTurns() {
        let october: [SessionFact] = [taf(9, 25, hours: 2), taf(10, 3, hours: 4), taf(10, 10, hours: 4), taf(10, 17, hours: 4), taf(10, 24, hours: 4)]
        let f: AppFacts = facts(october + [taf(11, 4, hours: 6), taf(11, 7, hours: 9)])
        let all: [ChiffreDuJour] = ChiffreDuJourRules.all(facts: f, now: nov16(9, 0), calendar: cal)
        func value(_ id: String) -> String? { return all.first(where: { $0.id == id })?.value.replacingOccurrences(of: "\u{00A0}", with: " ") }
        // 2 + 16 + 6 + 9
        XCTAssertEqual(value("total"), "33 h")
        XCTAssertEqual(value("jour"), "Samedi")
        // 15 h en novembre, 8 h du 1er au 16 octobre.
        XCTAssertEqual(value("mois"), "+7 h")
        XCTAssertEqual(value("record"), "9 h")
        XCTAssertNil(value("dimanches"))
        XCTAssertNil(value("souvenir"))
        let today: ChiffreDuJour? = ChiffreDuJourRules.today(facts: f, now: nov16(9, 0), calendar: cal)
        XCTAssertNotNil(today)
        XCTAssertNotEqual(today, ChiffreDuJourRules.today(facts: f, now: nov17(9, 0), calendar: cal))
    }

    /// 5 min d'avance se montre, 5 min de retard ne se montre jamais.
    func testLatenessIsNeverShown() {
        func early(_ minutes: Int) -> String? {
            let dates: [Int] = [2, 4, 6, 9, 11, 13]
            let sessions: [SessionFact] = dates.map { SessionFact(start: day(11, $0, 14).addingTimeInterval(Double(-minutes) * 60), end: day(11, $0, 18)) }
            let shifts: [ShiftFact] = dates.map { ShiftFact(start: day(11, $0, 14), end: day(11, $0, 18)) }
            return ChiffreDuJourRules.all(facts: facts(sessions, shifts: shifts), now: nov16(9, 0), calendar: cal).first(where: { $0.id == "avance" })?.value
        }
        XCTAssertEqual(early(5), "5 min")
        XCTAssertNil(early(-5))
    }

    /// Le planning s'arrête mercredi : jeudi est peut-être juste pas encore rempli.
    func testFreeDayNeedsAPlanningBeyondIt() {
        let sessions: [SessionFact] = [taf(11, 10, hours: 4), taf(11, 11, hours: 4), taf(11, 12, hours: 4)]
        let short: [ShiftFact] = [ShiftFact(start: nov17(18, 0), end: nov17(21, 0)), ShiftFact(start: day(11, 18, 18), end: day(11, 18, 21))]
        let long: [ShiftFact] = short + [ShiftFact(start: day(11, 20, 18), end: day(11, 20, 21))]
        func free(_ shifts: [ShiftFact]) -> ChiffreDuJour? {
            return ChiffreDuJourRules.all(facts: facts(sessions, shifts: shifts), now: nov16(9, 0), calendar: cal).first(where: { $0.id == "libre" })
        }
        let today: [ShiftFact] = [ShiftFact(start: nov16(18, 0), end: nov16(21, 0))]
        XCTAssertNil(free(today + short))
        XCTAssertEqual(free(today + long)?.value, "3 jours")
        // Rien aujourd'hui non plus : la prochaine journée libre, c'est celle-ci.
        XCTAssertNil(free(long))
    }

    /// Le 31 décembre et le 1er janvier, le chiffre du jour est l'année entière.
    func testTheWholeYearAroundNewYear() {
        let paris: Calendar = TestCalendar.paris
        var facts: AppFacts = AppFacts()
        facts.sessions = (7...10).map { SessionFact(activity: .work, start: makeDate(paris, 2026, 12, $0, 9, 0), end: makeDate(paris, 2026, 12, $0, 14, 0)) }
        for now in [makeDate(paris, 2026, 12, 31, 18, 0), makeDate(paris, 2027, 1, 1, 10, 0)] {
            let found: ChiffreDuJour? = ChiffreDuJourRules.today(facts: facts, now: now, calendar: paris)
            XCTAssertEqual(found?.value, "20 h")
            XCTAssertEqual(found?.label, "de taf en 2026, sur 4 jours")
        }
        XCTAssertNotEqual(ChiffreDuJourRules.today(facts: facts, now: makeDate(paris, 2027, 1, 2, 10, 0), calendar: paris)?.id, "year")
    }
}
