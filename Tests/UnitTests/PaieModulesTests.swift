import XCTest
@testable import PersonalLifeTracker

/// Modules Argent. Attendus calculés à la main (détail en commentaire). Taux et règles sont des données de test.
final class PaieModulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        return makeDate(cal, y, m, day, h, min)
    }

    private func session(_ start: Date, _ end: Date?) -> PaySessionInput {
        return PaySessionInput(start: start, end: end)
    }

    private let tenEuros: [PayRateEntry] = [PayRateEntry(effectiveDate: Date(timeIntervalSince1970: 0), hourlyGross: 10)]

    private var plain: ArgentConfig {
        var c: ArgentConfig = ArgentConfig()
        c.netRatio = Decimal(string: "0.8")!
        return c
    }

    private func job(_ sessions: [PaySessionInput]) -> ArgentJob {
        var j: ArgentJob = ArgentJob()
        j.contract = ContractFact(start: d(2026, 1, 1), weeklyHours: 10)
        j.rates = tenEuros
        j.sessions = sessions
        return j
    }

    private func interval(_ a: Date, _ b: Date) -> DateInterval {
        return DateInterval(start: a, end: b)
    }

    // MARK: périodes de paie

    func testPeriodFrom26To25() {
        let p = ArgentPeriod.interval(containing: d(2026, 12, 22, 10, 0), closingDay: 25, calendar: cal)
        XCTAssertEqual(p.start, d(2026, 11, 26))
        XCTAssertEqual(p.end, d(2026, 12, 26))
        XCTAssertEqual(ArgentPeriod.rangeText(p, calendar: cal), "du 26 novembre au 25 décembre")
        let whole: DateInterval = DateInterval(start: makeDate(cal, 2026, 12, 1, 0, 0), end: makeDate(cal, 2027, 1, 1, 0, 0))
        XCTAssertEqual(ArgentPeriod.rangeText(whole, calendar: cal), "décembre")
        XCTAssertEqual(ArgentPeriod.daysBeforeClosing(p, now: d(2026, 12, 22, 10, 0), calendar: cal), 3)
    }

    func testClosingDayBelongsToThePeriodAndTheNextDayDoesNot() {
        XCTAssertEqual(ArgentPeriod.interval(containing: d(2026, 12, 25, 23, 59), closingDay: 25, calendar: cal).end, d(2026, 12, 26))
        XCTAssertEqual(ArgentPeriod.interval(containing: d(2026, 12, 26), closingDay: 25, calendar: cal).start, d(2026, 12, 26))
    }

    func testClosingDayZeroIsTheCivilMonthAndShortMonthsAreClamped() {
        let civil = ArgentPeriod.interval(containing: d(2026, 2, 10), closingDay: 0, calendar: cal)
        XCTAssertEqual(civil.start, d(2026, 2, 1))
        XCTAssertEqual(civil.end, d(2026, 3, 1))
        // Clôture le 30 : février s'arrête au 28, la période suivante commence le 1er mars.
        let march = ArgentPeriod.interval(containing: d(2026, 3, 5), closingDay: 30, calendar: cal)
        XCTAssertEqual(march.start, d(2026, 3, 1))
        XCTAssertEqual(march.end, d(2026, 3, 31))
    }

    func testNightSessionIsCutAtTheClosingMidnight() {
        // 25 nov. 22:00 à 26 nov. 02:00 : 2 h de chaque côté de la clôture, 20 EUR chacune.
        let s = [session(d(2026, 11, 25, 22, 0), d(2026, 11, 26, 2, 0))]
        let before = ArgentEstimate.compute(sessions: s, rates: tenEuros, config: plain, base: .exact,
                                            interval: interval(d(2026, 10, 26), d(2026, 11, 26)), now: d(2026, 12, 1), calendar: cal)
        let after = ArgentEstimate.compute(sessions: s, rates: tenEuros, config: plain, base: .exact,
                                           interval: interval(d(2026, 11, 26), d(2026, 12, 26)), now: d(2026, 12, 1), calendar: cal)
        XCTAssertEqual(before.seconds, 7200)
        XCTAssertEqual(before.grossCents, 2000)
        XCTAssertEqual(after.grossCents, 2000)
        XCTAssertEqual(after.netCents, 1600)
    }

    // MARK: date de paie

    func testPayDateMovesOffWeekendsAndHolidays() {
        // 25 décembre 2026 : vendredi férié. Avant : jeudi 24. Après : lundi 28.
        var rule = ArgentPayDayRule(day: 25, monthOffset: 0, shift: .previous)
        XCTAssertEqual(ArgentPayDay.date(closingMonth: d(2026, 12, 1), rule: rule, calendar: cal), d(2026, 12, 24))
        rule.shift = .next
        XCTAssertEqual(ArgentPayDay.date(closingMonth: d(2026, 12, 1), rule: rule, calendar: cal), d(2026, 12, 28))
        rule.shift = .none
        XCTAssertEqual(ArgentPayDay.date(closingMonth: d(2026, 12, 1), rule: rule, calendar: cal), d(2026, 12, 25))
    }

    func testNextPaymentUsesTheFollowingMonth() {
        // Virement le 5 du mois suivant : le 22 décembre, le prochain est le 5 janvier 2027 (mardi), paie de décembre.
        let rule = ArgentPayDayRule(day: 5, monthOffset: 1, shift: .previous)
        let next = ArgentPayDay.next(after: d(2026, 12, 22), rule: rule, calendar: cal)
        XCTAssertEqual(next.date, d(2027, 1, 5))
        XCTAssertEqual(next.closingMonth, d(2026, 12, 1))
    }

    // MARK: épargne, frais, trajet

    func testSavingsPace() {
        // Reste 300 EUR à 8 EUR net de l'heure : 37,5 h. 100 EUR par mois : 3 mois.
        let goal = ArgentGoal(name: "Console", targetCents: 40_000, savedCents: 10_000, monthlyCents: 10_000,
                              targetDate: d(2027, 2, 2))
        XCTAssertEqual(ArgentSavings.hoursNeeded(remainingCents: goal.remainingCents, netHourlyCents: 800) ?? 0, 37.5, accuracy: 1e-9)
        XCTAssertEqual(ArgentSavings.reachDate(goal: goal, now: d(2026, 12, 22, 15, 0), calendar: cal), d(2027, 3, 22))
        // 22 décembre au 2 février : 42 jours, 6 semaines : 6,25 h par semaine.
        XCTAssertEqual(ArgentSavings.weeklyHoursNeeded(goal: goal, netHourlyCents: 800, now: d(2026, 12, 22), calendar: cal) ?? 0,
                       6.25, accuracy: 1e-9)
        XCTAssertNil(ArgentSavings.hoursNeeded(remainingCents: 100, netHourlyCents: 0))
    }

    func testTransportIsNotCountedTwice() {
        let day: Date = Date(timeIntervalSince1970: 0)
        let list: [ArgentExpense] = [ArgentExpense(date: day, cents: 200, category: "Transport"), ArgentExpense(date: day, cents: 500, category: "Repas")]
        XCTAssertEqual(ArgentExpenses.besidesTravel(list, travelCents: 300).map { $0.cents }, [500])
        XCTAssertEqual(ArgentExpenses.besidesTravel(list, travelCents: nil).count, 2)
        XCTAssertEqual(ArgentExpenses.besidesTravel(list, travelCents: 0).count, 2)
    }

    func testExpensesSubtractReimbursements() {
        let list = [ArgentExpense(date: d(2026, 12, 3), cents: 900, category: "Repas"),
                    ArgentExpense(date: d(2026, 12, 4), cents: 3000, category: "Tenue", reimbursable: true, reimbursedCents: 3000),
                    ArgentExpense(date: d(2026, 11, 30), cents: 500, category: "Repas")]
        let december = interval(d(2026, 12, 1), d(2027, 1, 1))
        XCTAssertEqual(ArgentExpenses.ownCents(list, in: december), 900)
        XCTAssertEqual(ArgentExpenses.byCategory(ArgentExpenses.list(list, in: december)),
                       [ArgentCategoryTotal(category: "Tenue", cents: 3000), ArgentCategoryTotal(category: "Repas", cents: 900)])
    }

    func testOwedKeepsOnlyWhatHasNotComeBackOldestFirst() {
        let list = [ArgentExpense(date: d(2026, 12, 3), cents: 900, category: "Repas"),
                    ArgentExpense(date: d(2026, 12, 4), cents: 3000, category: "Tenue", reimbursable: true, reimbursedCents: 3000),
                    ArgentExpense(date: d(2026, 12, 2), cents: 2000, category: "Transport", reimbursable: true),
                    ArgentExpense(date: d(2026, 11, 30), cents: 500, category: "Parking", reimbursable: true, reimbursedCents: 200)]
        let owed = ArgentExpenses.owed(list)
        XCTAssertEqual(owed.map { $0.category }, ["Parking", "Transport"])
        XCTAssertEqual(owed.reduce(0) { $0 + $1.ownCents }, 2300)
    }

    func testTravelCost() {
        // 12 km aller, 0,20 EUR le km : 4,80 EUR l'aller-retour, 10 jours = 48 EUR, moins 20 EUR remboursés.
        var data = ArgentTravelData(mode: .car, oneWayKm: 12, costPerKm: 0.2, refundCents: 2000)
        XCTAssertEqual(ArgentTravel.roundTripCents(data), 480)
        XCTAssertEqual(ArgentTravel.monthlyCents(data, days: 10), 2800)
        data.costPerKm = 0
        XCTAssertNil(ArgentTravel.monthlyCents(data, days: 10))
        data.mode = .bike
        XCTAssertEqual(ArgentTravel.monthlyCents(data, days: 10), 0)
    }

    func testWalkingSavesTheCar() {
        // 10 km aller à 0,636 EUR le km : 12,72 EUR l'aller-retour, 10 jours.
        var data = ArgentTravelData(mode: .bike, oneWayKm: 10)
        XCTAssertEqual(ArgentTravel.savedCents(data, days: 10), 12_720)
        data.mode = .transit
        data.passCents = 9080
        data.refundCents = 4540
        XCTAssertEqual(ArgentTravel.savedCents(data, days: 10), 12_720 - 4540)
        XCTAssertNil(ArgentTravel.savedCents(data, days: 1), "Un seul trajet ne vaut pas l'abonnement")
        data.mode = .car
        XCTAssertNil(ArgentTravel.savedCents(data, days: 10))
        XCTAssertNil(ArgentTravel.savedCents(ArgentTravelData(mode: .walk), days: 10))
    }

    func testCommuteIsEstimatedFromThePositions() {
        let car = ArgentTravel.estimate(straightKm: 10, mode: .car)
        XCTAssertEqual(car?.km, 13)
        XCTAssertEqual(car?.minutes, 26)
        XCTAssertEqual(ArgentTravel.estimate(straightKm: 1, mode: .walk)?.minutes, 16)
        XCTAssertEqual(ArgentTravel.estimate(straightKm: 0.1, mode: .bike)?.km, 1)
        XCTAssertNil(ArgentTravel.estimate(straightKm: 0, mode: .car))
    }

    func testTrueHourlyRate() {
        // 80 EUR nets pour 10 h : 8 EUR. Frais 10 EUR, 2 jours x 30 min aller (2 h) : 70 EUR / 12 h = 5,83 EUR.
        let r = ArgentTrueRate.compute(netCents: 8000, costCents: 1000, workSeconds: 36_000, sessionCount: 2, workDays: 2,
                                       oneWayMinutes: 30, prepMinutes: 0)
        XCTAssertEqual(r?.contractRateCents, 800)
        XCTAssertEqual(r?.trueRateCents, 583)
        // 8 € : 1 € de frais, 1,17 € de trajet, 5,83 € qui restent.
        XCTAssertEqual(r?.costsPerHourCents, 100)
        XCTAssertEqual(r?.tripPerHourCents, 117)
        XCTAssertEqual(r?.isBitten, true)
        XCTAssertNil(ArgentTrueRate.compute(netCents: 0, costCents: 0, workSeconds: 0, sessionCount: 0, workDays: 0,
                                            oneWayMinutes: 0, prepMinutes: 0))
    }

    // MARK: seuil fiscal

    func testTaxThresholds() {
        // 2025 : publié (5 405). 2026 : 3 x moyenne (5 x 1823,03 + 6 x 1867,02 + 1897,35) / 12 = 5 553,66.
        XCTAssertEqual(ArgentTaxThreshold.known(year: 2025)?.cents, 540_500)
        XCTAssertEqual(ArgentTaxThreshold.known(year: 2026)?.cents, 555_400)
        XCTAssertNil(ArgentTaxThreshold.known(year: 2030))
        XCTAssertEqual(ArgentTaxThreshold.level(incomeCents: 79_999, thresholdCents: 100_000), 0)
        XCTAssertEqual(ArgentTaxThreshold.level(incomeCents: 80_000, thresholdCents: 100_000), 1)
        XCTAssertEqual(ArgentTaxThreshold.level(incomeCents: 95_000, thresholdCents: 100_000), 2)
        XCTAssertEqual(ArgentTaxThreshold.level(incomeCents: 100_001, thresholdCents: 100_000), 3)
    }

    func testTaxYearFollowsThePaymentMonth() {
        // 2 h en décembre 2025 (16 EUR nets) et 1 h en décembre 2026 (8 EUR). Payé le mois suivant :
        // 2026 ne compte que décembre 2025. Payé le même mois : seulement décembre 2026.
        var j = job([session(d(2025, 12, 10, 9, 0), d(2025, 12, 10, 11, 0)), session(d(2026, 12, 10, 9, 0), d(2026, 12, 10, 10, 0))])
        j.contract = ContractFact(start: d(2025, 1, 1))
        let next = ArgentTaxThreshold.yearIncome(year: 2026, job: j, config: plain, base: .exact, closingDay: 0, monthOffset: 1,
                                                 now: d(2026, 12, 22), calendar: cal)
        let same = ArgentTaxThreshold.yearIncome(year: 2026, job: j, config: plain, base: .exact, closingDay: 0, monthOffset: 0,
                                                 now: d(2026, 12, 22), calendar: cal)
        XCTAssertEqual(next, 1600)
        XCTAssertEqual(same, 800)
    }

    /// Circulaire Cnav 2025-33 : 1 803 € le trimestre en 2026, 7 212 € les quatre.
    func testPensionQuartersFollowTheOfficialAmounts() {
        XCTAssertEqual(PensionQuarters.of(grossCents: 180_299, year: 2026), PensionQuarters(validated: 0, missingCents: 1, quarterCents: 180_300))
        XCTAssertEqual(PensionQuarters.of(grossCents: 360_600, year: 2026)?.validated, 2)
        XCTAssertEqual(PensionQuarters.of(grossCents: 900_000, year: 2026), PensionQuarters(validated: 4, missingCents: nil, quarterCents: 180_300))
        XCTAssertEqual(PensionQuarters.of(grossCents: 0, year: 2025)?.quarterCents, 178_200)
        XCTAssertNil(PensionQuarters.of(grossCents: 500_000, year: 2030))
        XCTAssertEqual(PensionQuarters.of(grossCents: 0, year: 2027)?.quarterCents, 187_650)
        XCTAssertEqual(PensionQuarters.of(grossCents: 0, year: 2027)?.isProvisional, false)
        XCTAssertNil(PensionQuarters.of(grossCents: 0, year: 2028))
    }

    // MARK: prévision, primes, simulateur, direct

    func testForecastWithPlanning() {
        // Fait : 2 h (16 EUR nets). Prévu : 3 h (24 EUR). Frais 5 EUR. Probable 35, bas 16 + 19,20 - 5 = 30,20.
        var j = job([session(d(2026, 12, 10, 9, 0), d(2026, 12, 10, 11, 0))])
        j.shifts = [ShiftFact(start: d(2026, 12, 28, 9, 0), end: d(2026, 12, 28, 12, 0))]
        let f = ArgentForecast.compute(job: j, config: plain, base: .exact, interval: interval(d(2026, 12, 1), d(2027, 1, 1)),
                                       deductionsCents: 500, now: d(2026, 12, 22), calendar: cal)
        XCTAssertFalse(f.usesAverage)
        XCTAssertEqual(f.realisedNetCents, 1600)
        XCTAssertEqual(f.toComeNetCents, 2400)
        XCTAssertEqual(f.likelyCents, 3500)
        XCTAssertEqual(f.lowCents, 3020)
        XCTAssertEqual(f.highCents, 3500)
    }

    func testTheCurveEndsOnTheForecast() {
        var j = job([session(d(2026, 12, 10, 9, 0), d(2026, 12, 10, 11, 0))])
        j.shifts = [ShiftFact(start: d(2026, 12, 28, 9, 0), end: d(2026, 12, 28, 12, 0))]
        let month: DateInterval = interval(d(2026, 12, 1), d(2027, 1, 1))
        func curve(_ j: ArgentJob, config: ArgentConfig? = nil) -> EarningsCurve? {
            let c: ArgentConfig = config ?? plain
            let f = ArgentForecast.compute(job: j, config: c, base: .exact, interval: month, deductionsCents: 500, now: d(2026, 12, 22), calendar: cal)
            return EarningsCurve.make(f, job: j, config: c, base: .exact, interval: month, now: d(2026, 12, 22), calendar: cal)
        }
        let drawn: EarningsCurve? = curve(j)
        XCTAssertEqual(drawn?.cents.count, 32)
        XCTAssertEqual(drawn?.today, 22)
        XCTAssertEqual(drawn?.cents[9], 0)
        XCTAssertEqual(drawn?.cents[10] ?? 0, 1600, accuracy: 0.01)
        XCTAssertEqual(drawn?.cents[27] ?? 0, 1600, accuracy: 0.01)
        XCTAssertEqual(drawn?.total ?? 0, 4000, accuracy: 0.01)
        XCTAssertNil(curve(job([])), "rien à dessiner")
        // Sans planning : une marche le samedi 26, comme d'habitude.
        let saturdays: [PaySessionInput] = [5, 12, 19].map { session(d(2026, 12, $0, 9, 0), d(2026, 12, $0, 14, 0)) }
        let usual: EarningsCurve? = curve(job(saturdays))
        XCTAssertEqual(usual?.cents[25] ?? 0, 12_000, accuracy: 0.01)
        XCTAssertEqual(usual?.cents[26] ?? 0, 16_000, accuracy: 0.01)
        XCTAssertNil(curve(j, config: monthlyPlain), "un salaire mensuel ne monte pas jour par jour")
    }

    /// Sans planning, seuls tes jours habituels comptent : les samedis, pas un bout de chaque jour.
    func testForecastWithoutPlanningUsesYourUsualDays() {
        // Samedis 5, 12 et 19 décembre, 5 h (40 EUR nets). Mercredi 23 : reste le samedi 26. Une semaine vide avant ne compte pas.
        let saturdays: [PaySessionInput] = [5, 12, 19].map { session(d(2026, 12, $0, 9, 0), d(2026, 12, $0, 14, 0)) }
        func forecast(_ j: ArgentJob, now: Date) -> ArgentForecast {
            return ArgentForecast.compute(job: j, config: plain, base: .exact, interval: interval(d(2026, 12, 1), d(2027, 1, 1)),
                                          deductionsCents: 0, now: now, calendar: cal)
        }
        let f: ArgentForecast = forecast(job(saturdays), now: d(2026, 12, 23, 10, 0))
        XCTAssertTrue(f.usesAverage)
        XCTAssertEqual(f.toComeNetCents, 4000)
        XCTAssertEqual(f.lowCents, 12_000)
        // Déjà ses 5 h cette semaine, un autre jour : le samedi n'est pas compté en plus.
        let early: ArgentJob = job(saturdays + [session(d(2026, 12, 22, 9, 0), d(2026, 12, 22, 14, 0))])
        XCTAssertEqual(forecast(early, now: d(2026, 12, 23, 10, 0)).toComeNetCents, 0)
        // Un contrat fini le 24 ne paie plus le 26.
        var ending: ArgentJob = job(saturdays)
        ending.contract?.end = d(2026, 12, 24)
        XCTAssertEqual(forecast(ending, now: d(2026, 12, 23, 10, 0)).toComeNetCents, 0)
        // Le planning de cette semaine est connu et ne prévoit rien : on le croit.
        var known: ArgentJob = job(saturdays)
        known.shifts = [ShiftFact(start: d(2026, 12, 21, 9, 0), end: d(2026, 12, 21, 12, 0))]
        XCTAssertEqual(forecast(known, now: d(2026, 12, 23, 10, 0)).toComeNetCents, 0)
    }

    func testPremiumPlannerListsSundaysAndHolidays() {
        // Dimanche +50 %, férié +100 % (les 11), 4 h à 10 EUR : dimanche 20 EUR, 25 décembre 40 EUR.
        var c = plain
        c.rules.sunday = PackPercentRule(percent: 50, source: "test", sourceDate: nil)
        c.rules.publicHoliday = PackHolidayRule(scope: "all", percent: 100, source: "test", sourceDate: nil)
        let days = ArgentPremiumPlanner.days(from: d(2026, 12, 22), count: 5, startHour: 9, hours: 4, job: job([]),
                                             config: c, calendar: cal)
        XCTAssertEqual(days.map { $0.day }, [d(2026, 12, 25), d(2026, 12, 27)])
        XCTAssertEqual(days.map { $0.extraGrossCents }, [4000, 2000])
    }

    /// Le planning répond tout seul : ses vraies heures comptent, sans rien cocher, et un congé n'en rapporte pas.
    func testPremiumPlannerUsesThePlanning() {
        var c = plain
        c.rules.sunday = PackPercentRule(percent: 50, source: "test", sourceDate: nil)
        c.rules.publicHoliday = PackHolidayRule(scope: "all", percent: 100, source: "test", sourceDate: nil)
        var j = job([])
        j.shifts = [ShiftFact(start: d(2026, 12, 25, 18, 0), end: d(2026, 12, 25, 21, 0)),
                    ShiftFact(start: d(2026, 12, 27, 9, 0), end: d(2026, 12, 27, 11, 0))]
        func days() -> [ArgentSpecialDay] {
            return ArgentPremiumPlanner.days(from: d(2026, 12, 25, 12, 0), count: 5, startHour: 9, hours: 4, job: j, config: c, calendar: cal)
        }
        XCTAssertEqual(days().map { $0.extraGrossCents }, [3000, 1000])
        XCTAssertEqual(days().map { $0.planned.count }, [1, 1])
        j.leaves = [LeaveFact(startDay: d(2026, 12, 27), endDay: d(2026, 12, 27))]
        XCTAssertEqual(days().map { $0.planned.count }, [1, 0])
    }

    /// Barème 2026 (revenus 2025), et sa majoration de 20 % telle qu'imprimée dans la brochure.
    func testMileageScaleFindsTheCarBack() {
        XCTAssertEqual(ArgentMileage.powers.map { ArgentMileage.rate(power: $0, isElectric: false) }, [0.529, 0.606, 0.636, 0.665, 0.697])
        XCTAssertEqual(ArgentMileage.powers.map { ArgentMileage.rate(power: $0, isElectric: true) }, [0.635, 0.727, 0.763, 0.798, 0.836])
        XCTAssertEqual(ArgentMileage.car(for: 0.763)?.power, 5)
        XCTAssertEqual(ArgentMileage.car(for: 0.763)?.isElectric, true)
        XCTAssertNil(ArgentMileage.car(for: 0.5))
    }

    func testSimulatorProposesTheUsualHoursOfTheDay() throws {
        let shift: ShiftFact = ShiftFact(start: d(2026, 12, 19, 18, 0), end: d(2026, 12, 19, 21, 30))
        let usual: [ArgentSimSlot] = ArgentSimulator.usual(weekday: 5, weekStart: d(2026, 12, 21), shifts: [shift], now: d(2026, 12, 22), calendar: cal)
        XCTAssertEqual(usual.map { $0.label }, ["18:00 à 21:30"])
        let made: [PaySessionInput] = ArgentSimulator.sessions(usual, weekStart: d(2026, 12, 21), calendar: cal)
        XCTAssertEqual(made.first?.start, d(2026, 12, 26, 18, 0))
        XCTAssertEqual(made.first?.end, d(2026, 12, 26, 21, 30))
        // Ce samedi est déjà pris à ces heures : rien à proposer.
        let taken: ShiftFact = ShiftFact(start: d(2026, 12, 26, 18, 0), end: d(2026, 12, 26, 21, 30))
        XCTAssertTrue(ArgentSimulator.usual(weekday: 5, weekStart: d(2026, 12, 21), shifts: [shift, taken], now: d(2026, 12, 22), calendar: cal).isEmpty)
        // Un scénario enregistré avant garde ses heures rondes.
        let old: Data = Data(#"{"id":"a","weekday":5,"startHour":14,"hours":3}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(ArgentSimSlot.self, from: old).label, "14:00 à 17:00")
    }

    func testSimulatorAddsSlotsWithoutTouchingRealData() {
        // Semaine du 21 décembre : 2 h réelles + 3 h imaginées samedi.
        let j = job([session(d(2026, 12, 21, 9, 0), d(2026, 12, 21, 11, 0))])
        let r = ArgentSimulator.week(job: j, config: plain, slots: [ArgentSimSlot(weekday: 5, startHour: 14, hours: 3)], rate: nil,
                                     base: .exact, weekStart: d(2026, 12, 21), now: d(2026, 12, 22), calendar: cal)
        XCTAssertEqual(r.current.grossCents, 2000)
        XCTAssertEqual(r.simulated.grossCents, 5000)
        XCTAssertEqual(j.sessions.count, 1)
    }

    /// Le montant en cours suit le chrono, même en heures pleines : 1 h 14 vaut 1 h 14, pas 1 h 29.
    func testLiveGainMatchesTheTimer() {
        let start: Date = d(2026, 12, 22, 20, 14)
        let now: Date = d(2026, 12, 22, 21, 28)
        let timer: Int = SessionDurations.worked(base: .fullHours, start: start, end: nil, chosenStart: nil, chosenEnd: nil,
                                                 unpaid: [], now: now, calendar: cal).seconds
        let g: ArgentEstimate? = ArgentLive.gain(job: job([session(start, nil)]), config: plain, base: .fullHours, now: now, calendar: cal)
        XCTAssertEqual(timer, 74 * 60)
        XCTAssertEqual(g?.grossCents, 1233)
        XCTAssertEqual(g?.seconds, timer)
    }

    func testLiveGain() {
        let j = job([session(d(2026, 12, 22, 9, 0), nil)])
        let g = ArgentLive.gain(job: j, config: plain, base: .exact, now: d(2026, 12, 22, 10, 30), calendar: cal)
        XCTAssertEqual(g?.grossCents, 1500)
        XCTAssertEqual(g?.netCents, 1200)
        XCTAssertNil(ArgentLive.gain(job: job([]), config: plain, base: .exact, now: d(2026, 12, 22), calendar: cal))
    }

    // MARK: fiche de paie et régularisation

    func testPayslipLines() {
        var expected = ArgentEstimate()
        expected.seconds = 36_000
        expected.baseGrossCents = 12_510
        expected.grossCents = 12_510
        // 9 h payées au lieu de 10 (écart d'1 h : possible), taux 12,31 sous le SMIC de 12,51, base juste, brut 20 EUR plus bas.
        let slip = ArgentPayslip(paidMinutes: 540, rate: 12.31, baseCents: 12_510, grossCents: 10_510)
        let lines = ArgentPayslipCheck.lines(slip: slip, expected: expected, expectedRate: Decimal(string: "12.51"),
                                             smic: Decimal(string: "12.51"), rules: ConventionRules(),
                                             money: { (c: Int) -> String in "\(c)" })
        XCTAssertEqual(lines.map { $0.status }, [.possible, .likely, .match, .likely])
        XCTAssertEqual(lines.first?.ratio ?? 0, 0.9, accuracy: 0.0001)
        XCTAssertEqual(lines[2].ratio, 1)
        XCTAssertNotNil(ArgentPayslipCheck.message(month: "décembre 2026", lines: lines))
        XCTAssertNil(ArgentPayslipCheck.message(month: "décembre 2026", lines: []))
    }

    func testReconciliationSeesBothDirections() {
        func row(_ done: Int, _ paid: Int?) -> ArgentReconciliationRow {
            return ArgentReconciliationRow(key: "k\(done)", title: "", contractMinutes: 0, doneMinutes: done, paidMinutes: paid)
        }
        let under = [row(700, 600), row(500, nil), row(800, 700)]
        XCTAssertEqual(ArgentReconciliation.totalGapMinutes(under), 200)
        XCTAssertEqual(ArgentReconciliation.persistentSign(under, months: 2, thresholdMinutes: 60), 1)
        XCTAssertEqual(ArgentReconciliation.persistentSign([row(500, 600), row(400, 700)], months: 2, thresholdMinutes: 60), -1)
        XCTAssertEqual(ArgentReconciliation.persistentSign([row(700, 600), row(500, 600)], months: 2, thresholdMinutes: 60), 0)
        // Un mois sans aucune heure dans l'app n'est pas un défaut de travail : ni écart, ni total, ni alerte.
        let empty = row(0, 600)
        XCTAssertFalse(empty.hasData)
        XCTAssertNil(empty.gapMinutes)
        XCTAssertEqual(ArgentReconciliation.totalGapMinutes([empty] + under), 200)
        XCTAssertEqual(ArgentReconciliation.persistentSign([empty, row(0, 700)], months: 2, thresholdMinutes: 60), 0)
    }

    /// 13 h par semaine : 13 x 52 / 12 = 56 h 20 en février comme en mars. Un mois entamé par le contrat n'a pas de chiffre.
    func testMonthlyContractHoursNeverDependOnTheLengthOfTheMonth() {
        func hours(_ from: Date, _ to: Date) -> Int? {
            return ArgentReconciliation.contractMinutes(weeklyHours: 13, interval: interval(from, to), start: d(2026, 1, 15), end: d(2026, 10, 20), calendar: cal)
        }
        XCTAssertEqual(hours(d(2026, 2, 1), d(2026, 3, 1)), 3380)
        XCTAssertEqual(hours(d(2026, 3, 1), d(2026, 4, 1)), 3380)
        XCTAssertNil(hours(d(2026, 1, 1), d(2026, 2, 1)))
        XCTAssertNil(hours(d(2026, 10, 1), d(2026, 11, 1)))
    }

    /// Ta fiche dit comment tu es payé : base de 56,33 h chaque mois, ou les heures faites.
    func testPayslipTellsMonthlyPayFromHourlyPay() {
        let monthly: ArgentPayslip = ArgentPayslip(paidMinutes: 3500, rate: 12.5, baseCents: 70_417)
        XCTAssertTrue(ArgentMonthlyPay.isMonthly(monthly, weeklyHours: 13))
        XCTAssertTrue(ArgentMonthlyPay.isMonthly(ArgentPayslip(paidMinutes: 3380), weeklyHours: 13))
        XCTAssertFalse(ArgentMonthlyPay.isMonthly(ArgentPayslip(paidMinutes: 3000), weeklyHours: 13))
        XCTAssertFalse(ArgentMonthlyPay.isMonthly(ArgentPayslip(paidMinutes: 3380), weeklyHours: 0))
        let data: ArgentPayslipData = ArgentPayslipData(slips: ["a|2026-10": monthly, "b|2026-10": ArgentPayslip(paidMinutes: 3000)])
        XCTAssertTrue(ArgentMonthlyPay.isMonthly(data, employerKey: "a", weeklyHours: 13))
        XCTAssertFalse(ArgentMonthlyPay.isMonthly(data, employerKey: "b", weeklyHours: 13))
    }

    /// Contrat 10 h à 10 EUR : base 43 h 20 (433,33 EUR). Une semaine de 12 h ajoute 2 h, un créneau manqué sans solde en retire 3.
    func testMonthlyPayslipIsBasePlusExtraHours() {
        var j: ArgentJob = job([session(d(2026, 11, 10, 8, 0), d(2026, 11, 10, 20, 0)), session(d(2026, 11, 17, 8, 0), d(2026, 11, 17, 12, 0))])
        j.unpaidLeave = [ShiftFact(start: d(2026, 11, 24, 9, 0), end: d(2026, 11, 24, 12, 0))]
        let month: DateInterval = interval(d(2026, 11, 1), d(2026, 12, 1))
        let now: Date = d(2026, 12, 5)
        let extra: Int = ArgentMonthlyPay.extraMinutes(job: j, config: plain, base: .exact, weeklyHours: 10, interval: month, now: now, calendar: cal)
        XCTAssertEqual(extra, 120)
        XCTAssertEqual(ArgentMonthlyPay.absentMinutes(job: j, interval: month, now: now), 180)
        let done: ArgentEstimate = ArgentEstimate.compute(sessions: j.paid, rates: j.rates, config: plain, base: .exact, interval: month, now: now, calendar: cal)
        let e: ArgentEstimate = ArgentMonthlyPay.expected(done, extraMinutes: extra, absentMinutes: 180, weeklyHours: 10, rate: 10, config: plain)
        XCTAssertEqual(e.seconds, (2600 + 120 - 180) * 60)
        XCTAssertEqual(e.baseGrossCents, 43_333)
        XCTAssertEqual(e.grossCents, 43_333 - 1000)
    }

    // MARK: le salaire du mois, partout pareil

    private var monthlyPlain: ArgentConfig {
        var c: ArgentConfig = plain
        c.isMonthly = true
        return c
    }

    /// 10 h par semaine à 10 EUR, 0,8 net : 346,66 EUR nets dès le 5 du mois, avec 4 h faites ou aucune.
    func testMonthlySalaryDoesNotFollowTheHoursDone() {
        let november: DateInterval = interval(d(2026, 11, 1), d(2026, 12, 1))
        func pay(_ j: ArgentJob, _ config: ArgentConfig, _ period: DateInterval, now: Date) -> ArgentEstimate {
            return ArgentMonthlyPay.estimate(job: j, config: config, base: .exact, interval: period, now: now, calendar: cal)
        }
        let worked: ArgentJob = job([session(d(2026, 11, 3, 8, 0), d(2026, 11, 3, 12, 0))])
        XCTAssertEqual(pay(worked, monthlyPlain, november, now: d(2026, 11, 5)).netCents, 34_666)
        XCTAssertEqual(pay(job([]), monthlyPlain, november, now: d(2026, 11, 5)).netCents, 34_666)
        XCTAssertEqual(pay(worked, plain, november, now: d(2026, 11, 5)).netCents, 3200)
        // Une semaine reste comptée à l'heure.
        XCTAssertEqual(pay(worked, monthlyPlain, interval(d(2026, 11, 2), d(2026, 11, 9)), now: d(2026, 11, 9)).netCents, 3200)
        // Une année additionne ses mois commencés, celui de l'heure d'été et celui de l'heure d'hiver compris.
        XCTAssertEqual(pay(worked, monthlyPlain, interval(d(2026, 1, 1), d(2027, 1, 1)), now: d(2026, 11, 5)).netCents, 34_666 * 11)
        // Contrat commencé le 2 : ce mois-là suit les heures.
        var late: ArgentJob = worked
        late.contract?.start = d(2026, 11, 2)
        XCTAssertNil(ArgentMonthlyPay.statement(job: late, config: monthlyPlain, base: .exact, interval: november, now: d(2026, 11, 5), calendar: cal))
        XCTAssertEqual(pay(late, monthlyPlain, november, now: d(2026, 11, 5)).netCents, 3200)
    }

    /// Le planning ne bouge la fin de mois que s'il dépasse le contrat : 12 h prévues pour 10 h, soit 2 h en plus (16 EUR nets).
    func testMonthlyForecastOnlyAddsExtraHours() {
        var j: ArgentJob = job([session(d(2026, 11, 3, 8, 0), d(2026, 11, 3, 18, 0))])
        func forecast() -> ArgentForecast {
            return ArgentForecast.compute(job: j, config: monthlyPlain, base: .exact, interval: interval(d(2026, 11, 1), d(2026, 12, 1)),
                                          deductionsCents: 0, now: d(2026, 11, 12), calendar: cal)
        }
        XCTAssertTrue(forecast().isMonthly)
        XCTAssertEqual(forecast().likelyCents, 34_666)
        XCTAssertEqual(forecast().usualNetCents, 0)
        j.shifts = [ShiftFact(start: d(2026, 11, 17, 8, 0), end: d(2026, 11, 17, 18, 0))]
        XCTAssertEqual(forecast().toComeNetCents, 0)
        j.shifts.append(ShiftFact(start: d(2026, 11, 18, 8, 0), end: d(2026, 11, 18, 10, 0)))
        XCTAssertEqual(forecast().toComeNetCents, 1600)
    }

    /// 4 h chaque mardi. Un créneau noté le 1er décembre ne vide pas les semaines du 16 et du 23.
    func testAFarShiftDoesNotEmptyTheWeeksBefore() {
        func hours(_ shifts: [Date]) -> [Int] {
            var j: ArgentJob = job([session(d(2026, 11, 3, 8, 0), d(2026, 11, 3, 12, 0)), session(d(2026, 11, 10, 8, 0), d(2026, 11, 10, 12, 0))])
            j.shifts = shifts.map { ShiftFact(start: $0, end: $0.addingTimeInterval(4 * 3600)) }
            return ArgentUsualWeek.minutesToCome(usual: [0, 240, 0, 0, 0, 0, 0], job: j, config: plain, base: .exact, interval: interval(d(2026, 11, 1), d(2026, 12, 1)),
                                                 now: d(2026, 11, 12), calendar: cal).map { cal.component(.day, from: $0.day) }
        }
        XCTAssertEqual(hours([]), [17, 24])
        XCTAssertEqual(hours([d(2026, 12, 9, 8, 0)]), [17, 24])
        XCTAssertEqual(hours([d(2026, 11, 18, 8, 0)]), [24])
        // Une semaine vide entre deux semaines données : du repos.
        XCTAssertEqual(hours([d(2026, 11, 18, 8, 0), d(2026, 12, 1, 8, 0)]), [])
    }

    /// Le créneau type d'un dimanche : le tien, pas 9 h à 15 h pour tout le monde.
    func testTheTypicalSundayComesFromYourHours() {
        XCTAssertNil(ArgentPremiumPlanner.typical(job: job([]), now: d(2026, 11, 12), calendar: cal))
        let weekdays: [PaySessionInput] = [3, 5, 10].map { session(d(2026, 11, $0, 17, 50), d(2026, 11, $0, 21, 0)) }
        let evening = ArgentPremiumPlanner.typical(job: job(weekdays), now: d(2026, 11, 12), calendar: cal)
        XCTAssertEqual(evening?.startHour, 18)
        XCTAssertEqual(evening?.hours, 3)
        // Le 8 novembre 2026 est un dimanche.
        let sunday = ArgentPremiumPlanner.typical(job: job(weekdays + [session(d(2026, 11, 8, 10, 0), d(2026, 11, 8, 17, 0))]), now: d(2026, 11, 12), calendar: cal)
        XCTAssertEqual(sunday?.startHour, 10)
        XCTAssertEqual(sunday?.hours, 7)
    }

    /// Ton choix passe avant la fiche. Sans choix ni fiche, ce sont tes heures.
    func testYourChoiceComesBeforeThePayslip() {
        let slips: ArgentPayslipData = ArgentPayslipData(slips: ["a|2026-10": ArgentPayslip(paidMinutes: 3380)])
        func isMonthly(_ basis: ArgentPayBasisData, _ key: String, hours: Double = 13) -> Bool {
            return basis.isMonthly(employerKey: key, weeklyHours: hours, slips: slips)
        }
        XCTAssertTrue(isMonthly(ArgentPayBasisData(), "a"))
        XCTAssertFalse(isMonthly(ArgentPayBasisData(), "b"))
        XCTAssertFalse(isMonthly(ArgentPayBasisData(monthly: ["a": false]), "a"))
        XCTAssertTrue(isMonthly(ArgentPayBasisData(monthly: ["b": true]), "b"))
        XCTAssertFalse(isMonthly(ArgentPayBasisData(monthly: ["b": true]), "b", hours: 0))
    }

    // MARK: ce que le contrat paie

    /// Un planning en photo n'a pas de lieu, un lieu supprimé n'est plus à personne : payés par ton seul employeur. À deux, un seul les prend.
    func testSessionWithoutPlaceIsPaidByTheOnlyEmployer() {
        let shop: UUID = UUID()
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: d(2026, 9, 1), weeklyHours: 13, hourlyGross: 12, employerID: UUID(), placeIDs: [shop])]
        facts.sessions = [SessionFact(start: d(2026, 11, 6, 7, 0), end: d(2026, 11, 6, 11, 0)),
                          SessionFact(start: d(2026, 11, 7, 7, 0), end: d(2026, 11, 7, 11, 0), placeID: UUID()),
                          SessionFact(start: d(2026, 11, 8, 7, 0), end: d(2026, 11, 8, 11, 0), placeID: shop)]
        func paid() -> [Date] { return ArgentJob.from(facts: facts, now: d(2026, 11, 20), calendar: cal).sessions.map { $0.start } }
        XCTAssertEqual(paid(), [d(2026, 11, 6, 7, 0), d(2026, 11, 7, 7, 0), d(2026, 11, 8, 7, 0)])
        facts.contracts.append(ContractFact(start: d(2026, 8, 1), end: d(2026, 11, 6), employerID: UUID()))
        // Le 6, l'autre contrat vit encore et n'a pas de lieu : c'est lui qui paie.
        XCTAssertEqual(paid(), [d(2026, 11, 7, 7, 0), d(2026, 11, 8, 7, 0)])
    }

    /// Congé payé hier sur un créneau de 4 h : la paie le garde. Maladie, ou créneau finalement fait : rien de plus.
    func testPastPaidLeaveKeepsItsPay() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: d(2026, 9, 1), weeklyHours: 13, hourlyGross: 12)]
        facts.shifts = [ShiftFact(start: d(2026, 11, 19, 9, 0), end: d(2026, 11, 19, 13, 0)), ShiftFact(start: d(2026, 11, 26, 9, 0), end: d(2026, 11, 26, 13, 0))]
        facts.leaves = [LeaveFact(startDay: d(2026, 11, 19), endDay: d(2026, 11, 27))]
        func job() -> ArgentJob { return ArgentJob.from(facts: facts, now: d(2026, 11, 20), calendar: cal) }
        XCTAssertEqual(job().paidLeave.map { $0.start }, [d(2026, 11, 19, 9, 0)])
        XCTAssertEqual(job().plannedSessions(after: d(2026, 11, 20)).map { $0.start }, [d(2026, 11, 26, 9, 0)])
        // Pendant le créneau du 26 : il reste 1 h, comptée une fois.
        let during: Date = d(2026, 11, 26, 12, 0)
        XCTAssertTrue(ArgentJob.from(facts: facts, now: during, calendar: cal).plannedSessions(after: during).isEmpty, "congé payé, déjà compté en entier")
        var working: AppFacts = facts
        working.leaves = []
        XCTAssertEqual(ArgentJob.from(facts: working, now: during, calendar: cal).plannedSessions(after: during),
                       [PaySessionInput(id: facts.shifts[1].id, start: during, end: d(2026, 11, 26, 13, 0), chosenStart: during)])
        facts.sessions = [SessionFact(start: d(2026, 11, 19, 9, 0), end: d(2026, 11, 19, 13, 0))]
        XCTAssertTrue(job().paidLeave.isEmpty)
        facts.sessions = []
        facts.leaves[0].kind = LeaveKindChoice.sick.rawValue
        XCTAssertTrue(job().paidLeave.isEmpty)
        XCTAssertEqual(job().unpaidLeave.count, 2)
    }

    // MARK: saisie et messages d'Accueil

    func testParsing() {
        XCTAssertEqual(ArgentParse.cents("0"), 0)
        XCTAssertEqual(ArgentParse.cents("12,5"), 1250)
        XCTAssertNil(ArgentParse.cents(""))
        XCTAssertEqual(ArgentParse.minutes("151,67"), 9100)
        XCTAssertNil(ArgentParse.minutes("-1"))
        XCTAssertEqual(ArgentParse.text(cents: 1205), "12,05")
    }

    func testSavingIsProposedJustAfterPayDay() {
        var savings = ArgentSavingsData()
        savings.goals = [ArgentGoal(name: "Vélo", targetCents: 100, savedCents: 100), ArgentGoal(name: "Permis", targetCents: 100_000)]
        let pay = ArgentPayDateData(rules: ["none": ArgentPayDayRule(day: 10, monthOffset: 1, shift: .none)])
        func nudge(_ day: Int) -> ModuleNudge? {
            return ArgentNudges.saveNow(data: savings, pay: pay, employerKey: "none", now: d(2026, 12, day, 9), calendar: cal)
        }
        XCTAssertNil(nudge(9))
        XCTAssertEqual(nudge(10)?.id, "savings-pay-2026-11")
        XCTAssertEqual(nudge(13)?.message, "Jour de paie, Permis")
        XCTAssertNil(nudge(14))
        savings.goals.removeLast()
        XCTAssertNil(nudge(10))
    }

    func testTransitRefundIsHalfAndSmallerBelowHalfTime() {
        // L'exemple de service-public : 73 € et 15 h par semaine, 31,29 €.
        XCTAssertEqual(TransitRefund.dueCents(passCents: 7300, weeklyHours: 15), 3129)
        XCTAssertEqual(TransitRefund.dueCents(passCents: 7300, weeklyHours: 17.5), 3650)
        XCTAssertEqual(TransitRefund.dueCents(passCents: 7300, weeklyHours: 35), 3650)
        XCTAssertEqual(TransitRefund.dueCents(passCents: 7300, weeklyHours: 0), 3650)
        XCTAssertEqual(TransitRefund.dueCents(passCents: 0, weeklyHours: 35), 0)
        var data = ArgentTravelData(mode: .transit, passCents: 7300, refundCents: 0)
        XCTAssertNotNil(ArgentNudges.transit(data: data, weeklyHours: 15))
        data.refundCents = 3100
        XCTAssertEqual(TransitRefund.missingCents(data, weeklyHours: 15), 0)
        XCTAssertEqual(TransitRefund.missingCents(data, weeklyHours: 35), 550)
        data.mode = .car
        XCTAssertNil(ArgentNudges.transit(data: data, weeklyHours: 35))
    }

    func testOwedMoneyAddsUpEverySource() {
        XCTAssertEqual(OwedMoney.lines(gapMinutes: 0, netPerHour: 950, expenses: [], travel: ArgentTravelData(), weeklyHours: 12), [])
        // 45 min d'écart : un arrondi. Sans taux, pas de montant inventé.
        XCTAssertEqual(OwedMoney.lines(gapMinutes: 45, netPerHour: 950, expenses: [], travel: ArgentTravelData(), weeklyHours: 12), [])
        XCTAssertEqual(OwedMoney.lines(gapMinutes: 180, netPerHour: 0, expenses: [], travel: ArgentTravelData(), weeklyHours: 12), [])
        let expenses = [ArgentExpense(date: d(2026, 12, 1), cents: 2000, category: "Tenue", reimbursable: true, reimbursedCents: 500),
                        ArgentExpense(date: d(2026, 12, 2), cents: 900, category: "Repas")]
        let lines = OwedMoney.lines(gapMinutes: 180, netPerHour: 950, expenses: expenses, travel: ArgentTravelData(mode: .transit, passCents: 7300), weeklyHours: 15)
        XCTAssertEqual(lines.map { $0.cents }, [2850, 1500, 3129])
        XCTAssertEqual(OwedMoney.totalCents(lines), 7479)
        XCTAssertEqual(lines.first?.detail.replacingOccurrences(of: "\u{00A0}", with: " "), "3 h d'écart")
    }

    func testExtraTimeSaidUnpaidIsOwedOnlyOnce() {
        let entries: [CTExtraEntry] = [CTExtraEntry(date: d(2026, 11, 12), label: "Rangement", minutes: 40, paid: "no"),
                                       CTExtraEntry(date: d(2026, 12, 3), label: "Briefing", minutes: 60, paid: "no"),
                                       CTExtraEntry(date: d(2026, 12, 4), label: "Briefing", minutes: 30, paid: "yes"),
                                       CTExtraEntry(date: d(2026, 12, 5), label: "Briefing", minutes: 15)]
        XCTAssertEqual(OwedMoney.extraMinutes(entries, slips: ArgentPayslipData(), calendar: cal), 100)
        var slip: ArgentPayslip = ArgentPayslip()
        slip.paidMinutes = 2400
        XCTAssertEqual(OwedMoney.extraMinutes(entries, slips: ArgentPayslipData(slips: ["none|2026-11": slip]), calendar: cal), 60)
        let lines = OwedMoney.lines(gapMinutes: 0, netPerHour: 900, expenses: [], travel: ArgentTravelData(), weeklyHours: 12, extraMinutes: 60)
        XCTAssertEqual(lines.map { $0.moduleID }, ["extra_time"])
        XCTAssertEqual(lines.first?.cents, 900)
    }

    /// 12,00 € au lieu de 12,31 € en novembre, puis de 12,51 € en décembre.
    func testSmicGapFollowsEachDate() {
        var job: ArgentJob = ArgentJob()
        job.contract = ContractFact(kind: .cdi, start: d(2026, 11, 1), weeklyHours: 12)
        job.rates = [PayRateEntry(effectiveDate: d(2026, 11, 1), hourlyGross: 12)]
        job.sessions = [PaySessionInput(start: d(2026, 11, 10, 9, 0), end: d(2026, 11, 10, 19, 0)),
                        PaySessionInput(start: d(2026, 12, 10, 9, 0), end: d(2026, 12, 10, 19, 0)),
                        PaySessionInput(start: d(2026, 12, 11, 9, 0), end: d(2026, 12, 11, 19, 0), isConfirmed: false)]
        let now: Date = d(2026, 12, 20)
        XCTAssertEqual(SmicGap.of(job, base: .exact, birth: nil, now: now, calendar: cal), SmicGap(grossCents: 310 + 510, rateCents: 1200, smicCents: 1251))
        XCTAssertEqual(ArgentNudges.smic(SmicGap.of(job, base: .exact, birth: nil, now: now, calendar: cal))?.message, "12,00\u{00A0}€ au lieu de 12,51\u{00A0}€")
        XCTAssertNil(ArgentNudges.smic(nil))
        // Dix-huit ans le 1er décembre : novembre avait un autre minimum.
        XCTAssertEqual(SmicGap.of(job, base: .exact, birth: d(2008, 12, 1), now: now, calendar: cal)?.grossCents, 510)
        XCTAssertNil(SmicGap.of(job, base: .exact, birth: d(2009, 12, 1), now: now, calendar: cal))
        // Payé au SMIC en vrai : le taux noté est relevé à chaque date, et plus rien ne manque.
        let fixed: [PayRateEntry] = SmicGap.corrections(job.rates, birth: nil, now: now, calendar: cal)
        XCTAssertEqual(fixed.map { PayMath.roundedCents($0.hourlyGross) }, [1231, 1251])
        XCTAssertEqual(fixed.map { $0.effectiveDate }, [d(2026, 11, 1), d(2026, 12, 1)])
        var paid: ArgentJob = job
        paid.rates = fixed
        XCTAssertNil(SmicGap.of(paid, base: .exact, birth: nil, now: now, calendar: cal))
        // Le SMIC réduit, celui de la DREETS pour décembre 2026.
        XCTAssertEqual([17, 18, 19].map { SmicGap.floor(on: now, birth: d(2027 - $0, 1, 1), calendar: cal) }, [10.01, 11.26, 12.51].map { PayMath.decimal($0) })
        job.contract?.kind = .stage
        XCTAssertNil(SmicGap.of(job, base: .exact, birth: nil, now: now, calendar: cal))
        job.contract?.kind = .cdi
        job.rates = [PayRateEntry(effectiveDate: d(2026, 11, 1), hourlyGross: PayMath.decimal(12.51))]
        XCTAssertNil(SmicGap.of(job, base: .exact, birth: nil, now: now, calendar: cal))
        XCTAssertEqual(OwedMoney.lines(gapMinutes: 0, netPerHour: 0, expenses: [], travel: ArgentTravelData(), weeklyHours: 12, smicCents: 648).map { $0.moduleID }, ["work_messages"])
    }

    func testOwedMoneyIsRecalledAfterTwoWeeks() {
        var data = ArgentExpensesData()
        data.expenses = [ArgentExpense(date: d(2026, 12, 1), cents: 900, category: "Tenue", reimbursable: true)]
        XCTAssertNil(ArgentNudges.owed(data: data, now: d(2026, 12, 14), calendar: cal))
        XCTAssertEqual(ArgentNudges.owed(data: data, now: d(2026, 12, 15), calendar: cal)?.id, "expenses-owed-2026-12")
        data.expenses[0].reimbursedCents = 900
        XCTAssertNil(ArgentNudges.owed(data: data, now: d(2026, 12, 20), calendar: cal))
    }

    func testClosingNudgeOnlyInTheLastThreeDays() {
        let data = ArgentPeriodData(closingDays: ["none": 25], reminder: false)
        XCTAssertNil(ArgentNudges.closing(data: data, employerKey: "none", now: d(2026, 12, 21), calendar: cal))
        XCTAssertEqual(ArgentNudges.closing(data: data, employerKey: "none", now: d(2026, 12, 22), calendar: cal)?.id,
                       "pay_period-2026-12")
        XCTAssertNil(ArgentNudges.closing(data: ArgentPeriodData(), employerKey: "none", now: d(2026, 12, 31), calendar: cal))
    }
}
