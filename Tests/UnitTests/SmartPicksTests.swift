import XCTest
@testable import PersonalLifeTracker

final class SmartPicksTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: PlaceFact = PlaceFact(name: "Épicerie", type: .taf, latitude: 48.90, longitude: 2.35)
    private let market: PlaceFact = PlaceFact(name: "Marché", type: .taf, latitude: 48.91, longitude: 2.36)

    /// Novembre 2026 : le 16 est un lundi.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date { return makeDate(cal, 2026, month, day, hour, minute) }

    private func facts(sessions: [SessionFact] = [], shifts: [ShiftFact] = [], hours: Double = 13) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.places = [shop, market]
        facts.sessions = sessions.sorted { $0.start < $1.start }
        facts.shifts = shifts.sorted { $0.start < $1.start }
        facts.contracts = [ContractFact(start: at(1, 0, month: 1), weeklyHours: hours)]
        return facts
    }

    private func worked(_ day: Int, _ from: Int, _ to: Int, minute: Int = 0, month: Int = 11, place: PlaceFact? = nil) -> SessionFact {
        return SessionFact(start: at(day, from, month: month), end: at(day, to, minute, month: month), placeID: (place ?? shop).id)
    }

    private func planned(_ day: Int, _ from: Int, _ to: Int, month: Int = 11, activity: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: at(day, from, month: month), end: at(day, to, month: month), activity: activity, placeID: shop.id)
    }

    private func picks(_ facts: AppFacts, at now: Date, spot: SmartSpot = .home, nudges: [ModuleNudge] = [], active: Set<String> = [], exam: Date? = nil,
                       habits: [ToolVisit] = [], hidden: Set<String> = []) -> [SmartPick] {
        return SmartPicks.list(spot: spot, facts: facts, nudges: nudges,
                               context: SmartContext(active: active, exam: exam, habits: habits, hidden: hidden), now: now, calendar: cal)
    }

    private func pick(_ id: String, _ list: [SmartPick]) -> SmartPick? { return list.first(where: { $0.moduleID == id }) }

    /// Dix heures tous les samedis : dit le jeudi, pas dès le lundi. Une fois en passant : dit tôt.
    func testAUsualBigDayIsNotRepeatedAllWeek() {
        let saturdays: [SessionFact] = [7, 14].map { worked($0, 9, 19) }
        let next: [ShiftFact] = [planned(21, 9, 19)]
        XCTAssertNil(pick("load_forecast", picks(facts(sessions: saturdays, shifts: next), at: at(16, 12))))
        XCTAssertNotNil(pick("load_forecast", picks(facts(sessions: saturdays, shifts: next), at: at(19, 12))))
        XCTAssertNotNil(pick("load_forecast", picks(facts(sessions: [worked(10, 9, 12)], shifts: next), at: at(16, 12))))
    }

    /// Cours puis taf chaque mardi, jamais badgés : le planning suffit à dire que c'est l'habitude.
    func testAPlannedBigDayIsUsualToo() {
        let tuesdays: [ShiftFact] = [3, 10, 17, 24].flatMap { [planned($0, 8, 16, activity: .education), planned($0, 17, 20)] }
        XCTAssertNil(pick("load_forecast", picks(facts(sessions: [worked(12, 9, 12)], shifts: tuesdays), at: at(18, 12))))
        XCTAssertNotNil(pick("load_forecast", picks(facts(sessions: [worked(12, 9, 12)], shifts: tuesdays), at: at(23, 12))))
    }

    /// Trois samedis pareils, rien de prévu après : la semaine est prête, même sans planning rentré. Refusée une fois, plus jamais.
    func testARepeatedWeekIsReadyToAdd() {
        let saturdays: [SessionFact] = [worked(31, 9, 15, month: 10), worked(7, 9, 15), worked(14, 9, 15)]
        let ready: SmartPick? = pick("pattern_detection", picks(facts(sessions: saturdays), at: at(19, 12)))
        XCTAssertEqual(ready?.title, "Ta semaine est prête")
        XCTAssertEqual(ready?.reason, "6 h, comme d'habitude")
        XCTAssertNil(pick("pattern_detection", picks(facts(sessions: saturdays), at: at(17, 12))))
        XCTAssertNil(pick("pattern_detection", picks(facts(sessions: saturdays, shifts: [planned(28, 9, 15)]), at: at(19, 12))))
        let refused: SmartContext = SmartContext(active: [], refusedPattern: 1)
        XCTAssertNil(pick("pattern_detection", SmartPicks.list(spot: .home, facts: facts(sessions: saturdays), nudges: [], context: refused, now: at(19, 12), calendar: cal)))
        // Avec un planning rentré : elle remplace le scan, pas les deux.
        let planning: [ShiftFact] = [planned(31, 9, 15, month: 10), planned(7, 9, 15), planned(14, 9, 15)]
        let both: [SmartPick] = picks(facts(shifts: planning), at: at(19, 12))
        XCTAssertNotNil(pick("pattern_detection", both))
        XCTAssertNil(pick("planning_ocr", both))
    }

    /// Deux nuits de suite font deux fois huit heures, pas une journée de seize.
    func testTwoNightsInARowAreNotABigDay() {
        let nights: [ShiftFact] = [17, 18].map { ShiftFact(start: at($0, 21), end: at($0 + 1, 5), placeID: shop.id) }
        XCTAssertNil(pick("load_forecast", picks(facts(sessions: [worked(12, 9, 12)], shifts: nights), at: at(16, 12))))
    }

    /// En congé, l'Accueil n'étale pas les chiffres du taf.
    func testNoWorkDiscoveriesOnADayOff() {
        var data: AppFacts = facts(sessions: (2...13).map { worked($0, 9, 12) })
        XCTAssertNotNil(ChiffreDuJourRules.today(facts: data, now: at(18, 12), calendar: cal))
        XCTAssertTrue(picks(data, at: at(18, 12)).contains { $0.score == 20 })
        data.leaves = [LeaveFact(startDay: at(16, 0), endDay: at(20, 0))]
        XCTAssertNil(ChiffreDuJourRules.today(facts: data, now: at(18, 12), calendar: cal))
        XCTAssertFalse(picks(data, at: at(18, 12)).contains { $0.score == 20 })
        XCTAssertTrue(picks(data, at: at(18, 12), spot: .stats).contains { $0.score == 20 }, "Les Bilans les gardent")
    }

    func testAFreeSaturdayNightIsSaidOnce() {
        func said(_ shifts: [ShiftFact], _ now: Date) -> SmartPick? {
            return SmartPicks.list(spot: .planning, facts: facts(sessions: [worked(10, 9, 12)], shifts: shifts), nudges: [], context: SmartContext(active: []), now: now, calendar: cal)
                .first { $0.moduleID == "meet_up" }
        }
        XCTAssertEqual(said([planned(18, 9, 12), planned(21, 9, 14)], at(19, 10))?.title, "Samedi soir est libre")
        XCTAssertNil(said([planned(21, 14, 21)], at(19, 10)))
        // Planning de la semaine inconnu, ou trop tôt pour en parler.
        XCTAssertNil(said([], at(19, 10)))
        XCTAssertNil(said([planned(18, 9, 12)], at(16, 10)))
    }

    func testTipsAreAskedAfterAShiftWhereTheyExist() {
        func said(_ name: String, active: Set<String> = []) -> SmartPick? {
            let place: PlaceFact = PlaceFact(name: name)
            var shift: SessionFact = worked(18, 18, 22)
            shift.placeID = place.id
            var all: AppFacts = facts(sessions: [shift])
            all.places = [place]
            return SmartPicks.list(spot: .pay, facts: all, nudges: [], context: SmartContext(active: active), now: at(18, 22, 20), calendar: cal).first { $0.moduleID == "tips" }
        }
        XCTAssertEqual(said("Bar des Halles")?.reason, "Bar des Halles")
        XCTAssertNil(said("Supermarché"))
        XCTAssertNil(said("Bar des Halles", active: ["tips"]))
    }

    func testTheLastPayIsShownAroundTheEnd() {
        func said(_ day: Int, _ end: Date?) -> SmartPick? {
            var all: AppFacts = facts()
            all.contracts = [ContractFact(kind: .cdd, start: at(1, 0), end: end, weeklyHours: 10)]
            return SmartPicks.list(spot: .contract, facts: all, nudges: [], context: SmartContext(active: []), now: at(day, 10), calendar: cal).first { $0.moduleID == "leaving_job" }
        }
        XCTAssertEqual(said(18, at(30, 0))?.title, "Ta dernière paie")
        XCTAssertNotNil(said(18, at(10, 0)))
        XCTAssertNil(said(2, at(30, 0)))
        XCTAssertNil(said(18, nil))
    }

    func testBedtimeIsSaidInTheEveningOnly() {
        let night: NightPlan = NightPlan(bed: at(18, 22, 45), wake: at(19, 6, 45), sleepMinutes: 480)
        func said(_ now: Date) -> SmartPick? {
            return SmartPicks.list(spot: .home, facts: facts(), nudges: [], context: SmartContext(active: ["short_night"], night: night), now: now, calendar: cal)
                .first { $0.moduleID == "short_night" }
        }
        XCTAssertEqual(said(at(18, 20))?.title, "Au lit à 22:45")
        XCTAssertNil(said(at(18, 15)))
        XCTAssertNil(said(at(18, 23)))
    }

    func testAnEndingContractSuggestsLookingForTheNextOne() {
        var ending: AppFacts = facts()
        ending.contracts = [ContractFact(start: at(1, 0, month: 1), end: at(28, 0), weeklyHours: 13)]
        XCTAssertEqual(pick("job_hunt", picks(ending, at: at(18, 15), active: ["job_hunt"]))?.reason, "Ton contrat finit dans 10 jours")
        // Coupée, elle se propose avec son interrupteur, jamais comme une fonction déjà là.
        XCTAssertNil(pick("job_hunt", picks(ending, at: at(18, 15))))
        // Un CDI derrière : rien à chercher.
        ending.contracts.append(ContractFact(start: at(29, 0), weeklyHours: 20))
        XCTAssertNil(pick("job_hunt", picks(ending, at: at(18, 15), active: ["job_hunt"])))
        XCTAssertNil(pick("job_hunt", picks(facts(), at: at(18, 15), active: ["job_hunt"])))
    }

    /// Le dessin de la carte dit le même fait que sa raison.
    func testTheCardDrawsItsReason() {
        let running: SessionFact = SessionFact(start: at(18, 14), placeID: shop.id)
        XCTAssertEqual(pick("end_of_day_countdown", picks(facts(sessions: [running]), at: at(18, 15), active: ["end_of_day_countdown"]))?.glance, .time(at(18, 14)))
        // 6 h 30 prévues sur 13 h la semaine d'après.
        let half: AppFacts = facts(shifts: [planned(24, 9, 15), ShiftFact(start: at(25, 9), end: at(25, 9, 30), activity: .work, placeID: shop.id)])
        XCTAssertEqual(pick("availability_planner", picks(half, at: at(18, 15)))?.glance, .share(0.5))
        XCTAssertEqual(SmartGlance.bars(of: [0, 300, 600]), .bars([0, 0.5, 1]))
        XCTAssertEqual(SmartGlance.bars(of: [0, 0]), .bars([0, 0]))
    }

    func testAnUnknownEndIsAskedOnlyWithoutPlanning() {
        let running: SessionFact = SessionFact(start: at(18, 14), placeID: shop.id)
        XCTAssertEqual(pick("end_of_day_countdown", picks(facts(sessions: [running]), at: at(18, 15), active: ["end_of_day_countdown"]))?.reason, "Au taf depuis 14:00")
        XCTAssertNil(pick("end_of_day_countdown", picks(facts(sessions: [running], shifts: [planned(18, 14, 18)]), at: at(18, 15), active: ["end_of_day_countdown"])))
        XCTAssertNil(pick("end_of_day_countdown", picks(facts(), at: at(18, 15), active: ["end_of_day_countdown"])))
    }

    func testNothingToSayWithoutData() {
        // Au premier jour, une seule porte d'entrée : la photo du planning. Et rien ailleurs.
        XCTAssertEqual(picks(AppFacts(), at: at(18, 15)).map { $0.moduleID }, ["planning_ocr"])
        for spot in SmartSpot.allCases where spot != .home { XCTAssertEqual(picks(AppFacts(), at: at(18, 15), spot: spot), []) }
        XCTAssertNil(pick("planning_ocr", picks(facts(shifts: [planned(18, 18, 20)]), at: at(18, 15))))
    }

    func testLateOnlyWhileTheShiftRunsWithoutSession() {
        let shift: ShiftFact = planned(18, 14, 18)
        XCTAssertNil(pick("delay_log", picks(facts(shifts: [shift]), at: at(18, 14, 1))))
        XCTAssertEqual(picks(facts(shifts: [shift]), at: at(18, 14, 10)).first?.reason, "Taf à 14:00")
        // Arrivé : plus rien à dire.
        let here: SessionFact = SessionFact(start: at(18, 14, 5), end: nil)
        XCTAssertNil(pick("delay_log", picks(facts(sessions: [here], shifts: [shift]), at: at(18, 14, 10))))
        XCTAssertNil(pick("delay_log", picks(facts(shifts: [shift]), at: at(18, 16))))
    }

    func testMinutesAfterThePlannedEnd() {
        let shift: ShiftFact = planned(18, 14, 18)
        let long: [SmartPick] = picks(facts(sessions: [worked(18, 14, 18, minute: 25)], shifts: [shift]), at: at(18, 19))
        XCTAssertEqual(pick("extra_time", long)?.title, "25 min en plus")
        XCTAssertEqual(pick("extra_time", long)?.reason, "Fini à 18:25, prévu 18:00")
        XCTAssertNil(pick("extra_time", picks(facts(sessions: [worked(18, 14, 18, minute: 9)], shifts: [shift]), at: at(18, 19))))
        XCTAssertNil(pick("extra_time", picks(facts(sessions: [worked(18, 14, 18, minute: 25)], shifts: [shift]), at: at(19, 9))))
    }

    func testScanTheNextWeekFromThursdayWhenItIsEmpty() {
        let data: AppFacts = facts(shifts: [planned(17, 14, 18)])
        XCTAssertNil(pick("planning_ocr", picks(data, at: at(18, 12))))
        XCTAssertEqual(pick("planning_ocr", picks(data, at: at(19, 12)))?.reason, "Rien de prévu dès lundi 23")
        XCTAssertNil(pick("planning_ocr", picks(facts(shifts: [planned(17, 14, 18), planned(24, 9, 22)]), at: at(19, 12))))
        // En congé toute la semaine : rien à scanner.
        var away: AppFacts = data
        away.leaves = [LeaveFact(startDay: at(23, 0), endDay: at(29, 0))]
        XCTAssertNil(pick("planning_ocr", picks(away, at: at(19, 12))))
    }

    func testAvailabilityWhenTheNextWeekIsShort() {
        let short: AppFacts = facts(shifts: [planned(17, 14, 18), planned(24, 14, 20)])
        XCTAssertEqual(pick("availability_planner", picks(short, at: at(18, 12)))?.reason, "6\u{00A0}h prévues sur 13\u{00A0}h")
        let enough: AppFacts = facts(shifts: [planned(24, 8, 20)])
        XCTAssertNil(pick("availability_planner", picks(enough, at: at(18, 12))))
    }

    func testPayslipInTheFirstDaysOfTheMonth() {
        let data: AppFacts = facts(sessions: [worked(12, 10, 14)])
        let found: SmartPick? = pick("payslip_check", picks(data, at: at(3, 10, month: 12)))
        XCTAssertEqual(found?.title, "Vérifie ta fiche de novembre")
        XCTAssertEqual(found?.reason, "4\u{00A0}h comptées")
        XCTAssertNil(pick("payslip_check", picks(data, at: at(16, 10, month: 12))))
        XCTAssertNil(pick("payslip_check", picks(data, at: at(1, 10, month: 12))), "Le 1er, personne n'a encore sa fiche")
        XCTAssertNil(pick("payslip_check", picks(data, at: at(3, 10, month: 12), hidden: [found?.id ?? ""])))
        // Une élision, pas « de avril ».
        let april: AppFacts = facts(sessions: [worked(12, 10, 14, month: 4)])
        XCTAssertEqual(pick("payslip_check", picks(april, at: at(3, 10, month: 5)))?.title, "Vérifie ta fiche d'avril")
    }

    /// Ce qui reste vrai des semaines ne squatte pas l'Accueil : la fin du mois dans sa dernière semaine, la fiche jusqu'au 10.
    func testTheHomeDoesNotRepeatTheSameCardForWeeks() {
        let data: AppFacts = facts(sessions: [worked(3, 10, 14)], shifts: [planned(28, 9, 12)])
        XCTAssertNil(pick("month_forecast", picks(data, at: at(19, 10))))
        XCTAssertNotNil(pick("month_forecast", picks(data, at: at(19, 10), spot: .pay)))
        XCTAssertNotNil(pick("month_forecast", picks(data, at: at(25, 10))))
        XCTAssertNil(pick("payslip_check", picks(data, at: at(12, 10, month: 12))))
        XCTAssertNotNil(pick("payslip_check", picks(data, at: at(12, 10, month: 12), spot: .pay)))
    }

    /// Quatre jours sans être touchée : la carte laisse sa place, et ne compte qu'une fois par jour.
    func testAnIgnoredCardGivesItsPlace() {
        let cal: Calendar = TestCalendar.paris
        var raw: String = ""
        for day in 1...4 {
            for hour in [8, 20] { raw = IgnoredPicks.adding(["travel_cost-a"], at: makeDate(cal, 2027, 1, day, hour, 0), calendar: cal, to: raw) }
        }
        XCTAssertEqual(IgnoredPicks.decode(raw).map { $0.count }, [4])
        XCTAssertTrue(IgnoredPicks.tired(raw, now: makeDate(cal, 2027, 1, 4, 21, 0), calendar: cal).isEmpty, "Jamais pendant qu'on la regarde")
        XCTAssertEqual(IgnoredPicks.tired(raw, now: makeDate(cal, 2027, 1, 5, 8, 0), calendar: cal), ["travel_cost-a"])
        XCTAssertTrue(IgnoredPicks.tired(raw, now: makeDate(cal, 2027, 5, 1, 8, 0), calendar: cal).isEmpty, "Elle peut revenir plus tard")
    }

    func testAnIgnoredCardStaysOnItsOwnScreen() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 12, 0)
        var facts: AppFacts = AppFacts()
        let first: UUID = UUID()
        let second: UUID = UUID()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 11, 1, 0, 0), weeklyHours: 8, employerID: UUID(), employerName: "Monop", placeIDs: [first]),
                           ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 8, employerID: UUID(), employerName: "Boulangerie", placeIDs: [second])]
        facts.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 11, 17, 0), end: makeDate(cal, 2027, 1, 11, 20, 0), placeID: first)]
        func ids(_ spot: SmartSpot, ignored: Set<String>) -> [String] {
            return SmartPicks.list(spot: spot, facts: facts, nudges: [], context: SmartContext(active: ["multi_employer"], ignored: ignored), now: now, calendar: cal).map { $0.id }
        }
        let jobs: String = "multi_employer-Boulangerie+Monop"
        XCTAssertTrue(ids(.home, ignored: []).contains(jobs))
        XCTAssertFalse(ids(.home, ignored: [jobs]).contains(jobs))
        XCTAssertTrue(ids(.contract, ignored: [jobs]).contains(jobs))
    }

    func testWorkOnAHoliday() {
        let list: [SmartPick] = picks(facts(shifts: [planned(25, 8, 13, month: 12)]), at: at(18, 10, month: 12))
        XCTAssertEqual(pick("premium_planner", list)?.reason, "Vendredi 25, 5\u{00A0}h")
        XCTAssertNil(pick("premium_planner", picks(facts(shifts: [planned(24, 8, 13, month: 12)]), at: at(18, 10, month: 12))))
    }

    func testRevisionGetsUrgentNearTheExam() {
        // Un créneau réservé qui commence ouvre le minuteur.
        let block: ShiftFact = ShiftFact(start: at(9, 15), end: at(9, 17), activity: .personal, note: StudySlotsRules.reservedNote)
        XCTAssertEqual(pick("focus", picks(facts(shifts: [block]), at: at(9, 15)))?.reason, "Jusqu'à 17:00")
        XCTAssertNil(pick("focus", picks(facts(shifts: [block]), at: at(9, 14))))
        XCTAssertNil(pick("focus", picks(facts(shifts: [ShiftFact(start: at(9, 15), end: at(9, 17))]), at: at(9, 15))))
        XCTAssertNil(pick("study_slots", picks(facts(), at: at(1, 9), exam: at(25, 9))))
        XCTAssertEqual(pick("study_slots", picks(facts(), at: at(9, 9), exam: at(25, 9)))?.reason, "Examen dans 16 jours")
        XCTAssertEqual(pick("study_slots", picks(facts(), at: at(24, 9), exam: at(25, 9)))?.reason, "Examen demain")
        XCTAssertFalse(pick("study_slots", picks(facts(), at: at(20, 9), exam: at(25, 9)))?.isInformative ?? true)
    }

    /// Un message de la fonction dit mieux la même chose : une seule carte par fonction.
    func testOneCardPerFeatureSortedByUrgency() {
        let nudge: ModuleNudge = ModuleNudge(id: "payslip", moduleID: "payslip_check", priority: 90, symbol: "doc", title: "Écart sur ta fiche", message: "3 h")
        let list: [SmartPick] = picks(facts(sessions: [worked(12, 10, 14)]), at: at(3, 10, month: 12), nudges: [nudge])
        XCTAssertEqual(list.filter { $0.moduleID == "payslip_check" }.map { $0.title }, ["Écart sur ta fiche"])
        XCTAssertEqual(list.map { $0.score }, list.map { $0.score }.sorted(by: >))
    }

    /// Une fonction qui sonne ne se propose pas ici tant qu'elle est coupée.
    func testSilentUntilTurnedOn() {
        let nudge: ModuleNudge = ModuleNudge(id: "n", moduleID: "wake_alarm", priority: 90, symbol: "alarm", title: "Réveil", message: "")
        XCTAssertNil(pick("wake_alarm", picks(facts(), at: at(18, 12), nudges: [nudge])))
        XCTAssertNotNil(pick("wake_alarm", picks(facts(), at: at(18, 12), nudges: [nudge], active: ["wake_alarm"])))
    }

    func testEachScreenOnlyShowsWhatConcernsIt() {
        let data: AppFacts = facts(sessions: [worked(12, 10, 14)], shifts: [planned(1, 8, 13, month: 12), planned(9, 14, 20, month: 12)])
        for spot in SmartSpot.allCases {
            guard let ids = spot.moduleIDs else { continue }
            for id in ids { XCTAssertNotNil(ModuleRegistry.definition(for: id), "\(spot) : \(id)") }
            for p in picks(data, at: at(3, 10, month: 12), spot: spot) { XCTAssertTrue(ids.contains(p.moduleID), "\(spot) : \(p.moduleID)") }
        }
        XCTAssertNotNil(pick("payslip_check", picks(data, at: at(3, 10, month: 12), spot: .pay)))
        XCTAssertNil(pick("payslip_check", picks(data, at: at(3, 10, month: 12), spot: .planning)))
    }

    func testDiscoveryIsNewAndChangesEachDay() {
        let many: [SessionFact] = (1...28).map { worked($0, 10, 14, month: 9) }
        let data: AppFacts = facts(sessions: many)
        let now: Date = at(18, 9)
        let first: [SmartPick] = picks(data, at: now, spot: .stats).filter { $0.score == 20 }
        XCTAssertEqual(first.count, 1)
        let next: [SmartPick] = picks(data, at: at(19, 9), spot: .stats).filter { $0.score == 20 }
        XCTAssertNotEqual(first.first?.moduleID, next.first?.moduleID)
        // Déjà ouverte : elle n'est plus à découvrir.
        let id: String = first.first?.moduleID ?? ""
        let after: [SmartPick] = picks(data, at: now, spot: .stats, habits: [ToolVisit(id: id, date: at(2, 9))]).filter { $0.score == 20 }
        XCTAssertNotEqual(after.first?.moduleID, id)
    }

    func testAHabitIsThreeDifferentWeeks() {
        let sundays: [ToolVisit] = [1, 8, 15].map { ToolVisit(id: "pay", date: at($0, 18)) }
        let now: Date = at(22, 19)
        XCTAssertEqual(ToolHabits.usual(sundays, active: ["pay"], now: now, calendar: cal).first?.reason, "Comme chaque dimanche")
        XCTAssertTrue(ToolHabits.usual(Array(sundays.dropLast()), active: ["pay"], now: now, calendar: cal).isEmpty)
        XCTAssertTrue(ToolHabits.usual(sundays, active: [], now: now, calendar: cal).isEmpty)
        XCTAssertTrue(ToolHabits.usual(sundays, active: ["pay"], now: at(22, 9), calendar: cal).isEmpty)
        XCTAssertTrue(ToolHabits.usual(sundays + [ToolVisit(id: "pay", date: at(22, 12))], active: ["pay"], now: now, calendar: cal).isEmpty)
    }

    func testVisitsAreKeptWithoutRepeats() {
        let once: String = ToolHabits.adding("pay", at: at(16, 9), to: "")
        XCTAssertEqual(ToolHabits.decode(once), [ToolVisit(id: "pay", date: at(16, 9))])
        XCTAssertEqual(ToolHabits.adding("pay", at: at(16, 9, 3), to: once), once)
        XCTAssertEqual(ToolHabits.decode(ToolHabits.adding("pay", at: at(16, 10), to: once)).count, 2)
        var raw: String = ""
        for i in 0..<300 { raw = ToolHabits.adding("pay", at: at(1, 0).addingTimeInterval(Double(i) * 3600), to: raw) }
        XCTAssertEqual(ToolHabits.decode(raw).count, ToolHabits.memory)
    }

    func testClassesSeenFillAnEmptyTimetable() {
        var data: AppFacts = AppFacts()
        data.sessions = [10, 11, 12].map { SessionFact(activity: .education, start: at($0, 8), end: at($0, 12)) }
        let empty: [SmartPick] = SmartPicks.list(spot: .study, facts: data, nudges: [], context: SmartContext(active: ["school_timetable"], needsCourses: true),
                                                 now: at(14, 10), calendar: cal)
        XCTAssertEqual(pick("school_timetable", empty)?.reason, "3 déjà suivis")
        let filled: [SmartPick] = SmartPicks.list(spot: .study, facts: data, nudges: [], context: SmartContext(active: ["school_timetable"]), now: at(14, 10), calendar: cal)
        XCTAssertNil(pick("school_timetable", filled))
    }

    func testGoingHomeRightAfterTheLastSession() {
        let data: AppFacts = facts(sessions: [worked(18, 14, 18)])
        XCTAssertEqual(pick("going_home", picks(data, at: at(18, 18, 10)))?.reason, "Fini à 18:00")
        XCTAssertNil(pick("going_home", picks(data, at: at(18, 19))), "trop tard")
        let busy: AppFacts = facts(sessions: [worked(18, 14, 18)], shifts: [ShiftFact(start: at(18, 18, 30), end: at(18, 21), placeID: market.id)])
        XCTAssertNil(pick("going_home", picks(busy, at: at(18, 18, 10))), "un autre créneau suit")
    }

    func testTheWidgetIsOfferedOnlyWithoutOne() {
        let data: AppFacts = facts(sessions: [worked(11, 14, 18)], shifts: [15, 16, 17].map { ShiftFact(start: at($0, 18), end: at($0, 21), placeID: market.id) })
        func offered(_ hasWidget: Bool) -> SmartPick? {
            let context: SmartContext = SmartContext(active: ["live_activity_widgets"], hasWidget: hasWidget)
            return pick("live_activity_widgets", SmartPicks.list(spot: .home, facts: data, nudges: [], context: context, now: at(14, 10), calendar: cal))
        }
        XCTAssertEqual(offered(false)?.reason, "3 créneaux à venir")
        XCTAssertNil(offered(true))
    }

    func testAGoodLeaveDateIsOfferedWhileItCanStillBeAsked() {
        func idea(in days: Int, cost: Int, rest: Int) -> LeaveIdea {
            let start: Date = cal.date(byAdding: .day, value: days, to: at(14, 0)) ?? at(14, 0)
            return LeaveIdea(start: start, end: start, restStart: start, restDays: rest, cost: cost, days: [])
        }
        func offered(_ ideas: [LeaveIdea]) -> SmartPick? {
            return pick("leave", SmartPicks.list(spot: .home, facts: facts(), nudges: [], context: SmartContext(active: ["leave"], leaveIdeas: ideas), now: at(14, 10), calendar: cal))
        }
        XCTAssertEqual(offered([idea(in: 20, cost: 6, rest: 12), idea(in: 25, cost: 2, rest: 6)])?.title, "Pose 2 jours, 6 de repos")
        XCTAssertNil(offered([idea(in: 25, cost: 5, rest: 9)]), "pas assez de repos")
        XCTAssertNil(offered([idea(in: 80, cost: 2, rest: 6)]), "trop loin")
        XCTAssertNil(offered([]))
    }

    // MARK: Tes réponses

    private func answered(_ facts: AppFacts, at now: Date, _ context: SmartContext) -> [SmartPick] {
        return SmartPicks.list(spot: .home, facts: facts, nudges: [], context: context, now: now, calendar: cal)
    }

    /// « Non » à « Tu y es ? » : l'Accueil ne demande plus si t'es en retard.
    func testARefusedShiftIsNotLate() {
        let shift: ShiftFact = planned(17, 9, 17)
        let known: AppFacts = facts(shifts: [shift])
        XCTAssertNotNil(pick("delay_log", answered(known, at: at(17, 9, 20), SmartContext(active: []))))
        let id: String = PlannedWorkDismissals.id(shift: shift.id, start: shift.start, end: shift.end)
        XCTAssertNil(pick("delay_log", answered(known, at: at(17, 9, 20), SmartContext(active: [], refusedShifts: [id]))))
    }

    func testANotedOverrunIsNotAskedAgain() {
        let late: SessionFact = worked(17, 9, 17, minute: 40)
        let known: AppFacts = facts(sessions: [late], shifts: [planned(17, 9, 17)])
        XCTAssertNotNil(pick("extra_time", answered(known, at: at(17, 18), SmartContext(active: []))))
        XCTAssertNil(pick("extra_time", answered(known, at: at(17, 18), SmartContext(active: [], notedOverruns: [late.id]))))
    }

    func testAFilledPayslipIsNotAskedAgain() {
        let known: AppFacts = facts(sessions: [worked(14, 9, 17, month: 10)])
        XCTAssertNotNil(pick("payslip_check", answered(known, at: at(5, 12), SmartContext(active: []))))
        XCTAssertNil(pick("payslip_check", answered(known, at: at(5, 12), SmartContext(active: [], filledSlips: ["boss|2026-10"]))))
        XCTAssertNotNil(pick("payslip_check", answered(known, at: at(5, 12), SmartContext(active: [], filledSlips: ["boss|2026-09"]))))
    }

    /// Trois croix sur la même fonction, trois jours différents : l'Accueil se tait.
    func testThreeCrossesSilenceAFeature() {
        var raw: String = ""
        for day in [10, 11] { raw = RefusedPicks.adding("delay_log", at: at(day, 12), calendar: cal, to: raw) }
        XCTAssertTrue(RefusedPicks.modules(raw, now: at(12, 12), calendar: cal).isEmpty)
        raw = RefusedPicks.adding("delay_log", at: at(12, 12), calendar: cal, to: raw)
        XCTAssertEqual(RefusedPicks.modules(raw, now: at(12, 13), calendar: cal), ["delay_log"])
        XCTAssertNil(pick("delay_log", answered(facts(shifts: [planned(17, 9, 17)]), at: at(17, 9, 20), SmartContext(active: [], refusedModules: ["delay_log"]))))
        XCTAssertTrue(RefusedPicks.modules(raw, now: at(20, 12, month: 12).addingTimeInterval(90 * 86_400), calendar: cal).isEmpty, "Trois mois plus tard, elle peut revenir")
    }
}
