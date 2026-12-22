import XCTest
@testable import PersonalLifeTracker

/// Décembre 2026 commence un mardi. Taux 10 € de l'heure, base exacte.
final class PayDailyCumulativeTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private var first: Date { return makeDate(cal, 2026, 12, 1, 0, 0) }
    private var rates: [PayRateEntry] { return [PayRateEntry(effectiveDate: first, hourlyGross: 10)] }

    private func work(_ day: Int, _ from: Int, _ to: Int) -> PaySessionInput {
        return PaySessionInput(start: makeDate(cal, 2026, 12, day, from, 0), end: makeDate(cal, 2026, 12, day, to, 0))
    }

    private func detail(_ sessions: [PaySessionInput], ratio: Double = 0.79, rules: ConventionRules = ConventionRules(),
                        premiums: [PayPremium] = [], rates: [PayRateEntry]? = nil, now: Date) -> PayDetailResult {
        return PayCalculator.monthDetail(year: 2026, month: 12, sessions: sessions, rates: rates ?? self.rates, base: .exact,
                                         netRatio: PayMath.decimal(ratio), rules: rules, premiums: premiums, now: now, calendar: cal)
    }

    func testCumulGoesUpOnWorkedDaysAndStaysFlatOtherwise() {
        // 1er : 4 h = 40 €. 3 : 6 h = 60 €. Brut 100 €, net 79 €.
        let now: Date = makeDate(cal, 2026, 12, 4, 12, 0)
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(detail: detail([work(1, 9, 13), work(3, 9, 15)], now: now),
                                                                 monthStart: first, today: now, calendar: cal)
        XCTAssertEqual(curve.netCents, [3160, 3160, 7900, 7900])
        XCTAssertEqual(curve.projectedCents, [])
    }

    func testFewerThanTwoPaidDaysGivesNoCurve() {
        let now: Date = makeDate(cal, 2026, 12, 20, 12, 0)
        let one: PayCumulativeCurve = PayDailyCumulative.curve(detail: detail([work(1, 9, 13)], now: now),
                                                               monthStart: first, today: now, calendar: cal)
        XCTAssertTrue(one.isEmpty)
        let none: PayCumulativeCurve = PayDailyCumulative.curve(detail: detail([], now: now), monthStart: first, today: now, calendar: cal)
        XCTAssertTrue(none.isEmpty)
    }

    func testSundayMajorationWeighsOnItsOwnDay() {
        // Samedi 5 : 40 €. Dimanche 6 : 40 € + 100 % = 80 €. Brut 120 €, net à 0,80 = 96 €.
        var rules: ConventionRules = ConventionRules()
        rules.sunday = PackPercentRule(percent: 100, source: "test")
        let now: Date = makeDate(cal, 2026, 12, 6, 20, 0)
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(
            detail: detail([work(5, 9, 13), work(6, 9, 13)], ratio: 0.8, rules: rules, now: now),
            monthStart: first, today: now, calendar: cal)
        XCTAssertEqual(curve.netCents, [0, 0, 0, 0, 3200, 9600])
    }

    func testLastPointIncludesPremiums() {
        // Net 79 € + 20 € de prime nette = 99 €, répartis 40 / 60 comme le brut.
        let premium: PayPremium = PayPremium(employerKey: "e", name: "Transport", amountCents: 2000, frequency: .monthly, basis: .net)
        let now: Date = makeDate(cal, 2026, 12, 2, 12, 0)
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(
            detail: detail([work(1, 9, 13), work(2, 5, 11)], premiums: [premium], now: now),
            monthStart: first, today: now, calendar: cal)
        XCTAssertEqual(curve.netCents, [3960, 9900])
    }

    func testProjectionContinuesToTheEndOfTheMonth() {
        // Fait 100 € brut au 4. Prévu le 10 : 4 h = 40 €. Fin de mois : 140 € brut, 110,60 € net.
        let now: Date = makeDate(cal, 2026, 12, 4, 12, 0)
        let done: [PaySessionInput] = [work(1, 9, 13), work(3, 9, 15)]
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(detail: detail(done, now: now),
                                                                 projection: detail(done + [work(10, 9, 13)], now: now),
                                                                 monthStart: first, today: now, calendar: cal)
        XCTAssertEqual(curve.netCents.count + curve.projectedCents.count, 31)
        XCTAssertEqual(Array(curve.projectedCents.prefix(6)), [7900, 7900, 7900, 7900, 7900, 11060])
        XCTAssertEqual(curve.projectedCents.last, 11060)
    }

    func testShiftLaterTodayCountsInTheProjectionOnly() {
        // Le 4 à 8:00, créneau prévu le soir même : 4 h = 40 €. Net fait 79 €, fin de mois 110,60 €.
        let now: Date = makeDate(cal, 2026, 12, 4, 8, 0)
        let done: [PaySessionInput] = [work(1, 9, 13), work(3, 9, 15)]
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(detail: detail(done, now: now),
                                                                 projection: detail(done + [work(4, 14, 18)], now: now),
                                                                 monthStart: first, today: now, calendar: cal)
        XCTAssertEqual(curve.netCents, [3160, 3160, 7900, 7900])
        XCTAssertEqual(curve.projectedCents.first, 11060)
        XCTAssertEqual(curve.projectedCents.last, 11060)
    }

    func testDaysBeforeTheFirstRateAreNotPaid() {
        // Taux connu le 3 seulement : le 1er n'est pas payé, il reste 2 jours payés (3 et 4), 10 € brut chacun.
        let late: [PayRateEntry] = [PayRateEntry(effectiveDate: makeDate(cal, 2026, 12, 3, 0, 0), hourlyGross: 10)]
        let now: Date = makeDate(cal, 2026, 12, 4, 20, 0)
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(
            detail: detail([work(1, 9, 13), work(3, 9, 10), work(4, 9, 10)], ratio: 0.8, rates: late, now: now),
            monthStart: first, today: now, calendar: cal)
        XCTAssertEqual(curve.netCents, [0, 0, 800, 1600])
    }
}
