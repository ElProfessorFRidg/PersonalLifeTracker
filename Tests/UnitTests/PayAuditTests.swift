import XCTest
@testable import PersonalLifeTracker

/// Les erreurs de calcul trouvées en relisant tous les algos, une par test. Attendus calculés à la main, à 12 € brut de l'heure.
/// Les règles de majoration sont des données de test.
final class PayAuditTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0, _ min: Int = 0) -> Date { return makeDate(cal, y, m, day, h, min) }
    private func span(_ a: Date, _ b: Date) -> DateInterval { return DateInterval(start: a, end: b) }
    private let rate: [PayRateEntry] = [PayRateEntry(effectiveDate: Date(timeIntervalSince1970: 0), hourlyGross: 12)]

    private func config(_ premiums: [PayPremium] = []) -> ArgentConfig {
        var c: ArgentConfig = ArgentConfig()
        c.netRatio = 1
        c.premiums = premiums
        return c
    }

    private func premium(_ cents: Int, _ frequency: PremiumFrequency, month: Date? = nil) -> PayPremium {
        return PayPremium(employerKey: "none", name: "Prime", amountCents: cents, frequency: frequency, anchorDate: month)
    }

    private func estimate(_ sessions: [PaySessionInput], _ premiums: [PayPremium], _ interval: DateInterval, base: CalculationBase = .exact) -> ArgentEstimate {
        return ArgentEstimate.compute(sessions: sessions, rates: rate, config: config(premiums), base: base, interval: interval, now: d(2027, 6, 1), calendar: cal)
    }

    // MARK: deux jobs

    /// Un contrat sans lieu ne reprend pas les heures faites au lieu de l'autre.
    func testHoursArePaidByOneJobOnly() {
        let place: UUID = UUID()
        let a: ContractFact = ContractFact(start: d(2026, 8, 3), weeklyHours: 10, employerID: UUID())
        let b: ContractFact = ContractFact(start: d(2026, 1, 5), weeklyHours: 20, employerID: UUID(), placeIDs: [place])
        func paid(_ c: ContractFact, _ where_: UUID?) -> Bool { return ArgentWorkedRules.isPaid(place: where_, start: d(2026, 11, 3, 9), by: c, among: [a, b], calendar: cal) }
        XCTAssertFalse(paid(a, place))
        XCTAssertTrue(paid(b, place))
        // Sans lieu, ou dans un lieu supprimé : un seul des deux, jamais zéro.
        for unknown in [nil, UUID()] as [UUID?] {
            XCTAssertTrue(paid(a, unknown))
            XCTAssertFalse(paid(b, unknown))
        }
    }

    /// Un job quitté le 10 garde sa dernière paie jusqu'à la fin du mois.
    func testAJobEndedThisMonthStillCounts() {
        var facts: AppFacts = AppFacts()
        let old: UUID = UUID(), new: UUID = UUID()
        facts.contracts = [ContractFact(start: d(2026, 6, 1), end: d(2026, 12, 10), weeklyHours: 10, hourlyGross: 12, employerID: UUID(), employerName: "Avant", placeIDs: [old]),
                           ContractFact(start: d(2026, 12, 11), weeklyHours: 10, hourlyGross: 12, employerID: UUID(), employerName: "Après", placeIDs: [new])]
        facts.sessions = [SessionFact(start: d(2026, 12, 5, 9), end: d(2026, 12, 5, 13), placeID: old),
                          SessionFact(start: d(2026, 12, 14, 9), end: d(2026, 12, 14, 12), placeID: new)]
        let now: Date = d(2026, 12, 20)
        let month: DateInterval = FactPeriods.month(now, calendar: cal)
        let jobs: [ArgentJob] = ArgentJob.every(facts: facts, during: month, now: now, calendar: cal)
        XCTAssertEqual(jobs.map { $0.employerName }, ["Avant", "Après"])
        XCTAssertEqual(jobs.map { $0.sessions.count }, [1, 1])
        XCTAssertEqual(ArgentJob.every(facts: facts, now: now, calendar: cal).count, 1)
        XCTAssertEqual(ArgentJob.every(facts: facts, during: FactPeriods.month(d(2027, 1, 20), calendar: cal), now: d(2027, 1, 20), calendar: cal).map { $0.employerName }, ["Après"])
    }

    // MARK: congés payés

    /// Une semaine de congé payé sans planning vaut les heures du contrat : 12 h x 12 €.
    func testAPaidWeekWithoutPlanningIsPaid() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: d(2026, 9, 1), weeklyHours: 12, hourlyGross: 12, employerID: shop)]
        facts.leaves = [LeaveFact(startDay: d(2026, 11, 16), endDay: d(2026, 11, 22), employerID: shop)]
        let job: ArgentJob = ArgentJob.from(facts: facts, now: d(2026, 12, 1), calendar: cal)
        XCTAssertEqual(job.paidLeave.count, 6)
        for base in [CalculationBase.exact, .fullHours] {
            XCTAssertEqual(ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: config([premium(500, .perDay), premium(500, .perSession)]), base: base,
                                                  interval: span(d(2026, 11, 1), d(2026, 12, 1)), now: d(2026, 12, 1), calendar: cal).grossCents, 14_400)
        }
        // Un planning donné pour cette semaine-là : lui seul compte.
        facts.shifts = [ShiftFact(start: d(2026, 11, 17, 9), end: d(2026, 11, 17, 13), employerID: shop)]
        XCTAssertEqual(ArgentJob.from(facts: facts, now: d(2026, 12, 1), calendar: cal).paidLeave.count, 1)
    }

    // MARK: heures en plus

    /// 15 h jusqu'au 29 novembre, 24 h ensuite. La semaine de 20 h d'avant garde ses heures complémentaires : 1 h 30 à 10 %, 3 h 30 à 25 %.
    func testAnAmendmentDoesNotRewriteThePast() {
        let pack: ConventionPack = ConventionPack(id: "t", name: "T", rules: ConventionRules(
            overtime: PackOvertimeRule(weeklyThresholdMinutes: 2100, bands: [PackOvertimeBand(overMinutes: nil, percent: 25)], source: "Test"),
            complementary: PackComplementaryRule(firstPercent: 10, beyondPercent: 25, source: "Test")))
        let before: ContractFact = ContractFact(start: d(2026, 9, 1), end: d(2026, 11, 29), weeklyHours: 15, employerID: shop)
        let after: ContractFact = ContractFact(start: d(2026, 11, 30), weeklyHours: 24, employerID: shop)
        let week: [PaySessionInput] = (16...19).map { PaySessionInput(start: d(2026, 11, $0, 9), end: d(2026, 11, $0, 14)) }
        func extra(_ contract: ContractFact, _ history: [ContractFact]) -> Int {
            var c: ArgentConfig = config()
            c.rules = ConventionOverrides.effectiveRules(pack: pack, overrides: ConventionRules(), contract: contract, history: history, calendar: cal)
            return ArgentEstimate.compute(sessions: week, rates: rate, config: c, base: .exact, interval: span(d(2026, 11, 1), d(2026, 12, 1)),
                                          now: d(2026, 12, 10), calendar: cal).majorationCents
        }
        XCTAssertEqual(extra(before, [before]), 1230)
        XCTAssertEqual(extra(after, [before, after]), 1230)
        let saved: Data? = try? JSONEncoder().encode(ConventionOverrides.effectiveRules(pack: pack, overrides: ConventionRules(), contract: after, history: [before, after], calendar: cal))
        XCTAssertEqual(saved.flatMap { try? JSONDecoder().decode(ConventionRules.self, from: $0) }?.steps, [])
    }

    // MARK: primes

    /// Clôture le 25 : le 13e mois de décembre est sur la paie du 26 novembre au 25 décembre.
    func testAYearlyPremiumFollowsThePayslipMonth() {
        let bonus: PayPremium = premium(100_000, .annual, month: d(2026, 12, 1))
        XCTAssertEqual(estimate([], [bonus], span(d(2026, 11, 26), d(2026, 12, 26))).grossCents, 100_000)
        XCTAssertEqual(estimate([], [bonus], span(d(2026, 12, 26), d(2027, 1, 26))).grossCents, 0)
        XCTAssertEqual(estimate([], [bonus], span(d(2026, 12, 1), d(2027, 1, 1))).grossCents, 100_000)
    }

    /// Une pause coupe la session en deux morceaux, pas en deux primes.
    func testABreakDoesNotDoubleASessionPremium() {
        let one: PaySessionInput = PaySessionInput(start: d(2026, 11, 17, 9), end: d(2026, 11, 17, 17), unpaid: [BreakInterval(start: d(2026, 11, 17, 12), end: d(2026, 11, 17, 12, 30))])
        XCTAssertEqual(estimate([one], [premium(500, .perSession)], span(d(2026, 11, 1), d(2026, 12, 1))).premiumGrossCents, 500)
    }

    /// Six mois : la prime du mois compte six fois, et le total est la somme des mois.
    func testALongPeriodAddsItsMonths() {
        var job: ArgentJob = ArgentJob()
        job.rates = rate
        job.sessions = (1...6).map { PaySessionInput(start: d(2026, $0, 12, 9), end: d(2026, $0, 12, 19)) }
        func pay(_ a: Date, _ b: Date) -> Int {
            return ArgentMonthlyPay.estimate(job: job, config: config([premium(2_000, .monthly)]), base: .exact, interval: span(a, b), now: d(2026, 7, 1), calendar: cal).grossCents
        }
        XCTAssertEqual(pay(d(2026, 1, 1), d(2026, 7, 1)), 84_000)
        XCTAssertEqual((1...6).reduce(0) { $0 + pay(d(2026, $1, 1), d(2026, $1 + 1, 1)) }, 84_000)
    }

    /// Une prime de l'heure due tous les jours ne fait pas gagner plus un dimanche.
    func testAnEverydayPremiumIsNotASundayBonus() {
        var job: ArgentJob = ArgentJob()
        job.rates = rate
        let days: [ArgentSpecialDay] = ArgentPremiumPlanner.days(from: d(2026, 11, 17), count: 7, startHour: 9, hours: 7, job: job, config: config([premium(100, .perHour)]), calendar: cal)
        XCTAssertEqual(days.filter { $0.isSunday }.map { $0.extraGrossCents }, [0])
    }

    // MARK: en heures pleines

    /// L'argent de la session en cours suit le chrono, à la minute.
    func testLiveMoneyFollowsTheTimerInFullHours() throws {
        var job: ArgentJob = ArgentJob()
        job.rates = rate
        job.sessions = [PaySessionInput(start: d(2026, 11, 17, 14), end: nil)]
        func gain(_ now: Date) -> ArgentEstimate? { return ArgentLive.gain(job: job, config: config(), base: .fullHours, now: now, calendar: cal) }
        XCTAssertEqual(gain(d(2026, 11, 17, 14, 12))?.grossCents, 240)
        XCTAssertEqual(gain(d(2026, 11, 17, 14, 50))?.grossCents, 1_000)
    }

    /// Fait plus reste à faire : 4 h du début à la fin du créneau, jamais 4 h 12 ni 3 h 50.
    func testTheForecastStaysStillDuringAShift() {
        for minute in [12, 50] {
            let now: Date = d(2026, 11, 17, 14, minute)
            var job: ArgentJob = ArgentJob()
            job.rates = rate
            job.sessions = [PaySessionInput(start: d(2026, 11, 17, 14), end: nil)]
            job.shifts = [ShiftFact(start: d(2026, 11, 17, 14), end: d(2026, 11, 17, 18))]
            let all: ArgentEstimate = ArgentEstimate.compute(sessions: job.sessions + job.plannedSessions(after: now), rates: rate, config: config(), base: .fullHours,
                                                             interval: span(d(2026, 11, 1), d(2026, 12, 1)), now: now, calendar: cal)
            XCTAssertEqual(all.seconds, 4 * 3600)
        }
    }

    /// Dimanche 18 h à 0 h 10, compté 6 h : tout reste au dimanche, dans Mon contrat comme dans Stats.
    func testASundayNightDoesNotSpillIntoMonday() {
        var facts: AppFacts = AppFacts()
        facts.base = .fullHours
        facts.contracts = [ContractFact(start: d(2026, 9, 1), weeklyHours: 13, employerID: shop)]
        facts.sessions = [SessionFact(start: d(2026, 11, 22, 18), end: d(2026, 11, 23, 0, 10))]
        func done(_ now: Date) -> Int? {
            return OutilsValues.contractHours(facts: facts, now: now, calendar: cal)?.done.map { Int($0) }
        }
        XCTAssertEqual(done(d(2026, 11, 22, 23, 59)).map { $0 > 350 }, true)
        XCTAssertEqual(done(d(2026, 11, 24, 12)), 0)
        let stats: StatsResult = StatsAggregator.aggregate(period: .month, reference: d(2026, 11, 24), inputs: [DaySessionInput(start: d(2026, 11, 22, 18), end: d(2026, 11, 23, 0, 10), activity: .work)],
                                                           base: .fullHours, now: d(2026, 11, 24), calendar: cal)
        XCTAssertEqual(stats.workSeconds, 6 * 3600)
        XCTAssertEqual(stats.workDayCount, 1)
    }

    // MARK: habitudes

    /// 23 h 30 et 0 h 30 : minuit en moyenne, pas midi. Suivi commencé cette semaine : cinq jours, pas un virgule trois.
    func testAveragesAroundMidnightAndInTheFirstWeek() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: d(2026, 11, 14, 18), end: d(2026, 11, 14, 23, 30)), SessionFact(start: d(2026, 11, 21, 18), end: d(2026, 11, 22, 0, 30))]
        let saturdays: BLRegularity = BilansStats.regularity(facts: facts, activity: .work, weeks: 4, now: d(2026, 11, 23), calendar: cal)
        XCTAssertEqual(saturdays.weekdays.map { $0.meanArrival }, [18 * 60])
        XCTAssertEqual(saturdays.weekdays.map { $0.meanDeparture }, [0])
        facts.sessions = (16...20).map { SessionFact(start: d(2026, 11, $0, 9), end: d(2026, 11, $0, 12)) }
        XCTAssertEqual(BilansStats.regularity(facts: facts, activity: .work, weeks: 4, now: d(2026, 11, 21), calendar: cal).daysPerWeek, 5, accuracy: 0.001)
        XCTAssertEqual(BilansStats.regularity(facts: facts, activity: .work, weeks: 4, now: d(2026, 12, 12), calendar: cal).daysPerWeek, 1.25, accuracy: 0.001)
    }

    /// Une demi-heure de pause notée : 8 h dans la journée, aucun bloc trop long.
    func testABreakCountsForMinors() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: d(2026, 11, 17, 9), end: d(2026, 11, 17, 17, 30), unpaid: [BreakInterval(start: d(2026, 11, 17, 13), end: d(2026, 11, 17, 13, 30))])]
        let spans: [CTWorkSpan] = ContratWork.spans(facts: facts, now: d(2026, 11, 18), calendar: cal)
        XCTAssertEqual(spans.map { $0.minutes }, [480])
        XCTAssertEqual(ContratWork.ageLoad(spans, calendar: cal).day, 480)
        XCTAssertEqual((spans.first?.blocks ?? []).map { Int($0.duration) }, [14_400, 14_400])
    }

    /// Paie du 31 janvier au 28 février : le dernier jour a son point.
    func testTheCurveReachesTheLastDay() {
        let period: DateInterval = ArgentPeriod.interval(closingMonth: d(2027, 2, 1), closingDay: 30, calendar: cal)
        XCTAssertEqual(period.start, d(2027, 1, 31))
        let sessions: [PaySessionInput] = [PaySessionInput(start: d(2027, 2, 1, 9), end: d(2027, 2, 1, 12)), PaySessionInput(start: d(2027, 2, 28, 9), end: d(2027, 2, 28, 12))]
        let detail: PayDetailResult = PayCalculator.monthDetail(year: 2027, month: 2, sessions: sessions, rates: rate, base: .exact, netRatio: 1,
                                                                rules: ConventionRules(), premiums: [], period: period, now: d(2027, 3, 5), calendar: cal)
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(detail: detail, monthStart: period.start, periodEnd: period.end, today: d(2027, 3, 5), calendar: cal)
        XCTAssertEqual(curve.netCents.count, 29)
        XCTAssertEqual(curve.netCents.suffix(2).map { $0 }, [3_600, 7_200])
    }

    // MARK: les mêmes jours et les mêmes heures partout

    /// Clôture le 25 : « décembre » va du 26 novembre au 25 décembre. Une semaine ne bouge pas.
    func testThePayMonthHasTheSameDatesEverywhere() {
        let key: String = shop.uuidString
        let december: DateInterval = FactPeriods.month(d(2026, 12, 10), calendar: cal)
        let shifted: DateInterval = span(d(2026, 11, 26), d(2026, 12, 26))
        XCTAssertEqual(PayMonth.interval(key, closings: [key: 25], now: d(2026, 12, 10), calendar: cal), shifted)
        XCTAssertEqual(PayMonth.interval(key, closings: [:], now: d(2026, 12, 10), calendar: cal), december)
        XCTAssertEqual(PayMonth.paid(december, employerKey: key, closings: [key: 25], calendar: cal), shifted)
        XCTAssertEqual(PayMonth.paid(december, employerKey: "none", closings: [key: 25], calendar: cal), december)
        let week: DateInterval = FactPeriods.week(d(2026, 12, 10), calendar: cal)
        XCTAssertEqual(PayMonth.paid(week, employerKey: key, closings: [key: 25], calendar: cal), week)
    }

    /// Seuil d'impôt : les deux jobs de l'année, et le montant vraiment reçu quand il est noté.
    func testTheTaxYearAddsEveryJobAndUsesWhatWasReceived() {
        let one: UUID = UUID(), two: UUID = UUID(), a: UUID = UUID(), b: UUID = UUID()
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: d(2026, 1, 1), end: d(2026, 5, 31), weeklyHours: 10, hourlyGross: 12, employerID: one, placeIDs: [a]),
                           ContractFact(start: d(2026, 6, 1), weeklyHours: 10, hourlyGross: 12, employerID: two, placeIDs: [b])]
        facts.sessions = [SessionFact(start: d(2026, 3, 4, 9), end: d(2026, 3, 4, 19), placeID: a), SessionFact(start: d(2026, 9, 2, 9), end: d(2026, 9, 2, 19), placeID: b)]
        func net(_ received: [String: Int]) -> Int {
            var dates: ArgentPayDateData = ArgentPayDateData()
            dates.received = received
            return ArgentTaxThreshold.everyJob(year: 2026, facts: facts, closings: [:], payDates: dates, now: d(2026, 12, 1), calendar: cal) { _ in config() }.netCents
        }
        XCTAssertEqual(net([:]), 24_000)
        XCTAssertEqual(net([one.uuidString + "|2026-03": 11_500]), 23_500)
    }

    /// L'échange concerne le service du soir : celui du matin reste au planning.
    func testASwapTouchesOneShift() {
        let morning: ShiftFact = ShiftFact(start: d(2026, 11, 17, 9), end: d(2026, 11, 17, 12))
        let evening: ShiftFact = ShiftFact(start: d(2026, 11, 17, 17), end: d(2026, 11, 17, 21))
        func given(_ at: Date, _ minutes: Int) -> UUID? {
            return EchSwapRules.given(EchSwap(date: at, person: "Léa", direction: .gave, minutes: minutes), among: [morning, evening], calendar: cal)?.id
        }
        XCTAssertEqual(given(d(2026, 11, 17, 17), 180), evening.id)
        XCTAssertEqual(given(d(2026, 11, 17, 14), 240), evening.id)
        XCTAssertEqual(given(d(2026, 11, 17, 14), 170), morning.id)
        XCTAssertNil(given(d(2026, 11, 18, 14), 240))
    }

    /// Trois retours de 20 minutes : l'app connaît le trajet. Deux : elle demande encore à la carte.
    func testTheWayHomeUsesRealTrips() {
        let work: UUID = UUID(), home: UUID = UUID()
        var facts: AppFacts = AppFacts()
        func trip(_ day: Int) -> [SessionFact] {
            return [SessionFact(start: d(2026, 11, day, 9), end: d(2026, 11, day, 12), placeID: work),
                    SessionFact(activity: .unknown, start: d(2026, 11, day, 12, 20), end: d(2026, 11, day, 20), placeID: home)]
        }
        facts.sessions = trip(2) + trip(3)
        XCTAssertNil(QuoTravelRules.measured(from: work, to: home, facts: facts))
        facts.sessions += trip(4)
        XCTAssertEqual(QuoTravelRules.measured(from: work, to: home, facts: facts), 20)
        XCTAssertNil(QuoTravelRules.measured(from: home, to: work, facts: facts))
    }

    /// Un lieu supprimé ne garde pas le créneau en otage : ton seul taf prend la place.
    func testAShiftForgetsADeletedPlace() {
        var facts: AppFacts = AppFacts()
        facts.places = [PlaceFact(id: shop, name: "Taf", type: .taf)]
        facts.shifts = [ShiftFact(start: d(2026, 11, 17, 9), end: d(2026, 11, 17, 12), placeID: UUID())]
        XCTAssertEqual(facts.withShiftPlaces(calendar: cal).shifts.first?.placeID, shop)
    }

    /// Deux lieux fusionnés : le trajet réglé pour celui qui part reste.
    func testMergedPlacesKeepTheTravelSetting() {
        let old: UUID = UUID()
        var settings: TravelSettings = TravelSettings()
        settings.setMinutes(12, for: old)
        settings.merge([old], into: shop)
        XCTAssertEqual(settings.minutes(for: shop), 12)
        XCTAssertNil(settings.places[old.uuidString])
        settings.setMinutes(30, for: old)
        settings.merge([old], into: shop)
        XCTAssertEqual(settings.minutes(for: shop), 12)
    }
}
