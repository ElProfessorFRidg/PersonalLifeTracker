import XCTest
@testable import PersonalLifeTracker

/// Mercredi 23 décembre 2026, 14:20 (UTC), 13 h au contrat. Attendus calculés à la main.
final class PlanningHorizonTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private var now: Date { return at(12, 23, 14, 20) }

    private func at(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        return makeDate(utc, month == 1 ? 2027 : 2026, month, day, hour, minute)
    }

    private func work(_ month: Int, _ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: at(month, day, from), end: at(month, day, to), activity: .work, placeID: shop)
    }

    /// 12 fait, 13 malade, 19 et 20 oubliés, 21 fait, 27, 28, 29 et 8 janvier à venir.
    private var facts: AppFacts {
        var f: AppFacts = AppFacts()
        f.base = .exact
        f.places = [PlaceFact(id: shop, name: "Épicerie du Pont")]
        f.contracts = [ContractFact(start: at(11, 2), weeklyHours: 13)]
        f.shifts = [work(12, 12, 14, 18), work(12, 13, 8, 13), work(12, 19, 14, 18), work(12, 20, 8, 13), work(12, 21, 17, 21),
                    work(12, 27, 8, 13), work(12, 28, 6, 11), work(12, 29, 6, 10), work(1, 8, 16, 20)]
        f.sessions = [SessionFact(start: at(12, 12, 14), end: at(12, 12, 18), placeID: shop),
                      SessionFact(start: at(12, 21, 17), end: at(12, 21, 21), placeID: shop)]
        f.leaves = [LeaveFact(startDay: at(12, 13), endDay: at(12, 13), kind: "sick")]
        return f
    }

    private var classes: [ClassSlot] {
        return [ClassSlot(subject: "Lycée", start: at(1, 8, 8), end: at(1, 8, 17), placeUID: nil)]
    }

    private func weeks(_ facts: AppFacts, from first: Date? = nil, count: Int = 5) -> [PlanningWeekSummary] {
        let seen: PlaceVisitObservation = PlaceVisitObservation(arrival: at(12, 19, 13, 55), departure: at(12, 19, 18, 6), accuracy: 20)
        return PlanningHorizon.weeks(from: first ?? at(12, 7), count: count, facts: facts, classes: classes,
                                     visits: { [shop] in $0 == shop ? [seen] : [] }, skipped: [], ignoredConflicts: [], now: now, calendar: utc)
    }

    func testFiveWeeksOfHours() {
        let list: [PlanningWeekSummary] = weeks(facts)
        XCTAssertEqual(list.map { $0.id }, [at(12, 7), at(12, 14), at(12, 21), at(12, 28), at(1, 4)])
        XCTAssertEqual(list.map { $0.doneMinutes }, [240, 0, 240, 0, 0])
        XCTAssertEqual(list.map { $0.waitingMinutes }, [0, 540, 0, 0, 0])
        XCTAssertEqual(list.map { $0.upcomingMinutes }, [0, 0, 300, 540, 240])
        // Les barres de Stats et de Mon contrat montrent ces heures à leur jour.
        XCTAssertEqual(list[1].waitingByDay(now), [at(12, 19): 240, at(12, 20): 300])
        XCTAssertTrue(list[0].waitingByDay(now).isEmpty)
        // 4 + 5 sur 13 : il reste 4 h à placer cette semaine, et autant la suivante.
        XCTAssertEqual(list[2].contractMinutes, 780)
        XCTAssertEqual(list[2].freeMinutes, 240)
        XCTAssertEqual(list[3].freeMinutes, 240)
        XCTAssertEqual(list[4].studyMinutes, 540)
    }

    /// Le 19 a été vu par la position, le 20 non. Le conflit du 8 janvier est marqué.
    func testWaitingSeenAndConflict() {
        let list: [PlanningWeekSummary] = weeks(facts)
        XCTAssertEqual(list[1].waiting.map { $0.start }, [at(12, 19, 14), at(12, 20, 8)])
        XCTAssertEqual(list[1].waiting.map { $0.seen }, [DateInterval(start: at(12, 19, 13, 55), end: at(12, 19, 18, 6)), nil])
        XCTAssertEqual(list[4].lines.filter { $0.isConflict }.map { $0.start }, [at(1, 8, 16)])
    }

    func testNextWorkAndMonth() {
        let list: [PlanningWeekSummary] = weeks(facts)
        XCTAssertEqual(PlanningHorizon.next(in: list, now: now)?.start, at(12, 27, 8))
        let december: PlanningMonthSummary = PlanningHorizon.month(of: now, weeks: list, facts: facts, now: now, calendar: utc)
        // Fait : le 12 et le 21. À confirmer : 19 et 20. À venir : 27, 28 et 29.
        XCTAssertEqual(december, PlanningMonthSummary(doneMinutes: 480, waitingMinutes: 540, upcomingMinutes: 840))
        let january: PlanningMonthSummary = PlanningHorizon.month(of: at(1, 8), weeks: list, facts: facts, now: now, calendar: utc)
        XCTAssertEqual(january, PlanningMonthSummary(doneMinutes: 0, waitingMinutes: 0, upcomingMinutes: 240))
    }

    /// 19:15, service de 18 à 21 h que rien ne pointe : le passé attend une réponse, le reste est prévu, et la semaine garde ses 6 h.
    func testAnUnclockedRunningShiftKeepsTheWeekWhole() {
        let during: Date = at(12, 22, 19, 15)
        var f: AppFacts = AppFacts()
        f.contracts = [ContractFact(start: at(11, 2), weeklyHours: 6)]
        f.shifts = [work(12, 22, 18, 21), work(12, 26, 18, 21)]
        let week: PlanningWeekSummary = PlanningHorizon.weeks(from: at(12, 21), count: 1, facts: f, classes: [], visits: { _ in [] }, skipped: [],
                                                               ignoredConflicts: [], now: during, calendar: utc)[0]
        XCTAssertEqual([week.doneMinutes, week.waitingMinutes, week.upcomingMinutes], [0, 75, 285])
        XCTAssertEqual(week.gap, HoursGap.even)
        XCTAssertEqual(f.unclocked(at: during, calendar: utc)?.start, at(12, 22, 18))
        XCTAssertNil(f.unclocked(at: at(12, 22, 21, 5), calendar: utc))
        // L'heure de fin se dit partout comme si c'était pointé.
        let clocked: AppFacts = f.clocked(f.shifts[0])
        XCTAssertEqual(QuoCountdownRules.nextEnd(facts: clocked, now: during, calendar: utc), at(12, 22, 21))
        XCTAssertEqual(QuoTravelRules.leaving(facts: clocked, now: during, calendar: utc), at(12, 22, 21))
        XCTAssertEqual(OutilsValues.endOfDay(facts: clocked, now: during, calendar: utc)?.text, "21:00")
        XCTAssertEqual(QuoCountdownRules.nextEnd(facts: f, now: at(12, 26, 9), calendar: utc), at(12, 26, 21), "Le rappel est prêt avant le service.")
        XCTAssertNil(QuoCountdownRules.nextEnd(facts: f, now: at(12, 22, 22), calendar: utc), "Samedi est encore loin.")
        f.sessions = [SessionFact(start: at(12, 22, 18), end: at(12, 22, 19))]
        XCTAssertNil(f.unclocked(at: during, calendar: utc), "Parti plus tôt : ce service a déjà sa session.")
    }

    /// 19:15, service de 18 à 21 h en cours : Planning, Stats et les outils gardent tous les 1 h 45 qui restent.
    func testTheRestOfTheRunningShiftCountsEverywhere() {
        let during: Date = at(12, 22, 19, 15)
        var f: AppFacts = AppFacts()
        f.base = .exact
        f.contracts = [ContractFact(start: at(11, 2), weeklyHours: 13)]
        f.shifts = [work(12, 22, 18, 21), work(12, 26, 18, 21)]
        f.sessions = [SessionFact(start: at(12, 22, 18), end: nil, placeID: shop)]
        let list: [PlanningWeekSummary] = PlanningHorizon.weeks(from: at(12, 21), count: 1, facts: f, classes: [], visits: { _ in [] }, skipped: [],
                                                                ignoredConflicts: [], now: during, calendar: utc)
        XCTAssertEqual(list[0].doneMinutes, 75)
        XCTAssertEqual(list[0].upcomingMinutes, 105 + 180)
        XCTAssertEqual(PlanningHorizon.month(of: during, weeks: list, facts: f, now: during, calendar: utc),
                       PlanningMonthSummary(doneMinutes: 75, waitingMinutes: 0, upcomingMinutes: 285))
        let days: [Date] = PlanningRules.days(ofWeekStarting: at(12, 21), calendar: utc)
        XCTAssertEqual(StatsWeekPlan.remaining(days: days, shifts: f.shifts, activity: .work, now: during, calendar: utc).reduce(0, +), 285 * 60)
        XCTAssertEqual(OutilsValues.monthEnd(facts: f, now: during, calendar: utc)?.text, "encore 4 h 45")
        XCTAssertEqual(ArgentJob.from(facts: f, now: during, calendar: utc).plannedSessions(after: during).map { $0.start }, [during, at(12, 26, 18)])
    }

    /// Sans contrat, rien n'est « à placer ». Au-delà du contrat non plus.
    func testFreeHoursNeedAContract() {
        var free: AppFacts = facts
        free.contracts = []
        XCTAssertEqual(weeks(free).map { $0.freeMinutes }, [nil, nil, nil, nil, nil])
        var full: AppFacts = facts
        full.shifts.append(work(12, 30, 6, 20))
        XCTAssertEqual(weeks(full)[3].freeMinutes, 0)
    }

    /// Quatre semaines avant et huit après au moins, plus loin si le planning y va, jamais plus d'un an et demi en arrière.
    func testRangeFollowsThePlanning() {
        let empty: (first: Date, count: Int) = PlanningHorizon.range(facts: AppFacts(), now: now, calendar: utc)
        XCTAssertEqual(empty.first, at(11, 23))
        XCTAssertEqual(empty.count, 13)
        var far: AppFacts = AppFacts()
        far.shifts = [work(10, 5, 8, 12), ShiftFact(start: makeDate(utc, 2027, 3, 1, 8, 0), end: makeDate(utc, 2027, 3, 1, 12, 0))]
        let wide: (first: Date, count: Int) = PlanningHorizon.range(facts: far, now: now, calendar: utc)
        // Du 5 octobre au 1er mars : 11 semaines avant, 10 après, et celle-ci.
        XCTAssertEqual(wide.first, at(10, 5))
        XCTAssertEqual(wide.count, 22)
        far.sessions = [SessionFact(start: makeDate(utc, 2020, 1, 6, 8, 0), end: makeDate(utc, 2020, 1, 6, 12, 0))]
        XCTAssertEqual(PlanningHorizon.range(facts: far, now: now, calendar: utc).count, 78 + 10 + 1)
    }

    func testWeekTitles() {
        let titles: [String] = [at(12, 14), at(12, 21), at(12, 28), at(1, 4)].map { PlanningHorizon.title($0, now: now, calendar: utc) }
        XCTAssertEqual(titles, ["Semaine dernière", "Cette semaine", "Semaine prochaine", "4 au 10 janvier"])
    }

    /// Nuit du dimanche 27 à 22 h au lundi 28 à 6 h : une seule ligne, dans la semaine du 21, et 8 h une seule fois dans le mois.
    /// Les heures à venir se partagent à minuit, comme celles déjà faites : le même total que Mon contrat et l'Accueil.
    func testSundayNightIsOneLineSharedBetweenTwoWeeks() {
        var f: AppFacts = AppFacts()
        f.shifts = [ShiftFact(start: at(12, 27, 22), end: at(12, 28, 6), activity: .work), ShiftFact(start: at(12, 13, 22), end: at(12, 14, 6), activity: .work)]
        let list: [PlanningWeekSummary] = PlanningHorizon.weeks(from: at(12, 7), count: 4, facts: f, classes: [], visits: { _ in [] }, skipped: [],
                                                                ignoredConflicts: [], now: now, calendar: utc)
        XCTAssertEqual(list.map { $0.lines.count }, [1, 0, 1, 0])
        XCTAssertEqual(list.map { $0.waitingMinutes }, [480, 0, 0, 0])
        XCTAssertEqual(list.map { $0.upcomingMinutes }, [0, 0, 120, 360])
        let month: PlanningMonthSummary = PlanningHorizon.month(of: now, weeks: list, facts: f, now: now, calendar: utc)
        XCTAssertEqual(month, PlanningMonthSummary(doneMinutes: 0, waitingMinutes: 480, upcomingMinutes: 480))
    }

    /// Contrat de 13 h. Semaine du 7 : 4 h faites, 5 h en maladie, le contrat attend 8 h. Du 14 : 9 h sans réponse. Du 21 : 4 h faites et 5 h prévues.
    /// Du 28 : 9 h prévues. Du 4 janvier : 4 h prévues.
    func testGapOfEachWeek() {
        let list: [PlanningWeekSummary] = weeks(facts, from: at(12, 7))
        XCTAssertEqual(list.map { $0.gap }, [.less(240), nil, .less(240), .less(240), .less(540)])
        // Une seule semaine finie avec une réponse : pas encore de total.
        XCTAssertNil(PlanningHorizon.tally(list))
    }

    /// 15 h, 9 h, puis 13 h faites : 2 h en plus, 4 h en moins, 2 h en moins au total sur 3 semaines. La semaine en cours n'y entre pas.
    func testTallyOfFinishedWeeks() {
        var f: AppFacts = AppFacts()
        f.base = .exact
        f.contracts = [ContractFact(start: at(11, 2), weeklyHours: 13)]
        f.sessions = [SessionFact(start: at(11, 30, 6), end: at(11, 30, 21)), SessionFact(start: at(12, 8, 8), end: at(12, 8, 17)),
                      SessionFact(start: at(12, 15, 8), end: at(12, 15, 21)), SessionFact(start: at(12, 22, 8), end: at(12, 22, 12))]
        XCTAssertEqual(PlanningHorizon.tally(weeks(f, from: at(11, 30), count: 6)), HoursTally(weeks: 3, more: 120, less: 240))
    }

    /// Contrat commencé le jeudi 3 décembre, 17 h faites dès cette semaine-là : 4 h en plus, comme dans Mon contrat. La semaine d'avant ne compte pas.
    func testFirstWeekOfTheContractCounts() {
        var f: AppFacts = AppFacts()
        f.base = .exact
        f.contracts = [ContractFact(start: at(12, 3), weeklyHours: 13)]
        f.sessions = [SessionFact(start: at(11, 25, 8), end: at(11, 25, 21)), SessionFact(start: at(12, 4, 6), end: at(12, 4, 23)),
                      SessionFact(start: at(12, 8, 8), end: at(12, 8, 21)), SessionFact(start: at(12, 15, 8), end: at(12, 15, 21))]
        let list: [PlanningWeekSummary] = weeks(f, from: at(11, 23), count: 5)
        XCTAssertEqual(list.map { $0.gap }, [nil, .more(240), .even, .even, nil])
        XCTAssertEqual(PlanningHorizon.tally(list), HoursTally(weeks: 3, more: 240, less: 0))
        // Moins de 13 h cette semaine-là : rien n'est réclamé.
        f.sessions[1] = SessionFact(start: at(12, 4, 6), end: at(12, 4, 10))
        XCTAssertNil(weeks(f, from: at(11, 30), count: 1)[0].gap)
    }
}
