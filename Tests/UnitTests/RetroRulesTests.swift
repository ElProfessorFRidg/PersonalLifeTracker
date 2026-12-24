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

    private func value(_ retro: Retro?, _ id: String) -> String? {
        return retro?.pages.first(where: { $0.id == id })?.value.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    private func text(_ retro: Retro?, _ id: String) -> String? {
        return retro?.pages.first(where: { $0.id == id })?.text.replacingOccurrences(of: "\u{00A0}", with: " ")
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

    func testOneAlreadySeenDoesNotComeBack() {
        let f: AppFacts = facts([taf(11, 10, hours: 4), taf(11, 12, hours: 5)])
        let first: Retro? = RetroRules.waiting(facts: f, seen: [], now: nov16(9, 0), calendar: cal)
        XCTAssertEqual(first?.title, "Ta semaine")
        XCTAssertNil(RetroRules.waiting(facts: f, seen: [first?.id ?? ""], now: nov16(9, 0), calendar: cal))
    }

    // MARK: Semaine

    /// Du 9 au 15 : 4 h + 5 h = 9 h en deux jours. Du 2 au 8 : 6 h. Contrat de 7 h : 2 h en plus.
    func testWeekTellsHoursGapAndWhatComesNext() {
        let contract: ContractFact = ContractFact(start: day(9, 1), weeklyHours: 7)
        let next: ShiftFact = ShiftFact(start: nov17(18, 0), end: nov17(21, 0))
        let f: AppFacts = facts([taf(10, 20, hours: 3), taf(11, 4, hours: 6), taf(11, 10, hours: 4), taf(11, 12, hours: 5)], shifts: [next], contracts: [contract])
        let retro: Retro? = RetroRules.waiting(facts: f, seen: [], now: nov16(9, 0), calendar: cal)
        XCTAssertEqual(retro?.pages.map { $0.id }, ["taf", "contrat", "record", "suite"])
        XCTAssertEqual(value(retro, "taf"), "9 h")
        XCTAssertEqual(text(retro, "taf"), "en 2 jours, 3 h de plus que la semaine d'avant.")
        XCTAssertEqual(value(retro, "contrat"), "2 h en plus")
        XCTAssertEqual(text(retro, "record"), "C'était jeudi 12 novembre.")
        XCTAssertEqual(text(retro, "suite"), "de taf la semaine suivante, à partir de mardi 18:00.")
        XCTAssertEqual(retro?.summary.map { $0.value.replacingOccurrences(of: "\u{00A0}", with: " ") }, ["9 h", "2", "5 h"])
    }

    /// Une session sans réponse n'est pas comptée, et c'est dit. L'écart avec le contrat attend la réponse.
    func testWaitingSessionIsLeftOutAndSaid() {
        let contract: ContractFact = ContractFact(start: day(9, 1), weeklyHours: 7)
        let f: AppFacts = facts([taf(11, 10, hours: 4), taf(11, 11, hours: 3), taf(11, 12, hours: 5, confirmed: false)], contracts: [contract])
        let retro: Retro? = RetroRules.waiting(facts: f, seen: [], now: nov16(9, 0), calendar: cal)
        XCTAssertEqual(value(retro, "taf"), "7 h")
        XCTAssertEqual(text(retro, "taf"), "en 2 jours. 1 session à confirmer n'est pas comptée.")
        XCTAssertNil(value(retro, "contrat"))
    }

    func testAnEmptyWeekHasNoRetro() {
        XCTAssertNil(RetroRules.waiting(facts: facts([taf(11, 10, hours: 4)]), seen: [], now: nov16(9, 0), calendar: cal))
    }

    // MARK: Année

    /// Octobre : 8 fois 4 h = 32 h. Novembre : 2 fois 5 h = 10 h. Rien de l'année d'avant, et l'année n'est pas finie : pas de comparaison.
    func testYearStillRunning() {
        let october: [SessionFact] = (1...8).map { taf(10, $0, hours: 4) }
        let f: AppFacts = facts(october + [taf(11, 10, hours: 5), taf(11, 12, hours: 5)])
        let interval: DateInterval = FactPeriods.year(day(12, 24), calendar: cal)
        let retro: Retro? = RetroRules.make(.year, interval: interval, facts: f, gross: nil, now: day(12, 24, 9), calendar: cal)
        XCTAssertEqual(retro?.title, "Ton année 2026")
        XCTAssertEqual(value(retro, "taf"), "42 h")
        XCTAssertEqual(text(retro, "taf"), "en 10 jours.")
        XCTAssertEqual(value(retro, "mois"), "Octobre")
        XCTAssertEqual(value(retro, "lieu"), "Épicerie")
        XCTAssertNil(value(retro, "brut"))
        XCTAssertEqual(retro?.ending, "Bien joué. L'année n'est pas finie, profites-en.")
        // Ce qui se partage ne dit ni où ni combien.
        XCTAssertEqual(retro?.summary.map { $0.title }, ["Taf", "Jours travaillés", "Plus longue journée"])
    }

    func testMonthTitleElides() {
        XCTAssertEqual(RetroRules.title(.month, interval: FactPeriods.month(day(10, 5), calendar: cal), calendar: cal), "Ton mois d'octobre")
        XCTAssertEqual(RetroRules.title(.month, interval: FactPeriods.month(day(12, 5), calendar: cal), calendar: cal), "Ton mois de décembre")
    }

    // MARK: Rappels

    private func reminders(_ f: AppFacts, week: Bool = true, now: Date) -> [ModuleReminder] {
        return RetroRules.reminders(facts: f, announcesWeek: week, now: now, calendar: cal)
    }

    /// Deux sessions cette semaine, du taf mardi prochain : dimanche 22 à 18 h, et lundi 30 pour le mois.
    func testRemindersFallOnTheEveningTheRetroOpens() {
        let f: AppFacts = facts([taf(11, 16, hours: 4), taf(11, 17, hours: 4)], shifts: [ShiftFact(start: day(11, 24, 18), end: day(11, 24, 21))])
        let list: [ModuleReminder] = reminders(f, now: day(11, 18, 9))
        XCTAssertEqual(list.map { $0.key }, ["month0", "week0"])
        XCTAssertEqual(list.map { $0.date }, [day(11, 30, 18), day(11, 22, 18)])
        XCTAssertEqual(list.first?.title, "Ton mois de novembre en chiffres")
        XCTAssertTrue(list.last?.body.hasPrefix("Et la suivante : 3 h 00 de taf") ?? false)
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
        XCTAssertNil(free(short))
        XCTAssertEqual(free(long)?.value, "3 jours")
    }
}
