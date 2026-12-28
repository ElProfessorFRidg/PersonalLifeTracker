import XCTest
@testable import PersonalLifeTracker

/// Une fiche de paie saisie nourrit le reste. Résultats attendus calculés à la main.
final class SlipFeedsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func slip(_ gross: Int?, _ net: Int?) -> ArgentPayslip {
        var one: ArgentPayslip = ArgentPayslip()
        one.grossCents = gross
        one.netCents = net
        return one
    }

    func testTheNetOfASlipIsWhatYouGot() {
        let key: String = "a|2026-11"
        XCTAssertEqual(SlipFeeds.received([:], key: key, before: nil, after: slip(100_000, 78_000)), [key: 78_000])
        // Fiche corrigée, puis effacée.
        XCTAssertEqual(SlipFeeds.received([key: 78_000], key: key, before: slip(nil, 78_000), after: slip(nil, 79_000)), [key: 79_000])
        XCTAssertEqual(SlipFeeds.received([key: 78_000], key: key, before: slip(nil, 78_000), after: nil), [:])
        // Un montant noté à la main reste.
        XCTAssertEqual(SlipFeeds.received([key: 80_000], key: key, before: nil, after: slip(100_000, 78_000)), [key: 80_000])
    }

    /// 1 000 € et 500 € de brut, 780 € et 400 € de net : 1 180 / 1 500 = 0,787. L'acompte (50 %) ne compte pas.
    func testRatioComesFromTheLastSlips() {
        var data: ArgentPayslipData = ArgentPayslipData()
        XCTAssertNil(SlipFeeds.ratio(data))
        data.slips = ["a|2026-10": slip(100_000, 78_000), "a|2026-11": slip(50_000, 40_000), "a|2026-12": slip(100_000, 50_000), "a|2026-09": slip(nil, 70_000)]
        XCTAssertEqual(SlipFeeds.ratio(data) ?? 0, 0.787, accuracy: 0.0001)
    }

    func testTotalNeedsEveryJob() {
        let month: Date = makeDate(cal, 2026, 11, 1, 0, 0)
        XCTAssertEqual(SlipFeeds.total(["a|2026-11": 40_000, "b|2026-11": 10_000], employerKeys: ["a", "b"], month: month, calendar: cal), 50_000)
        XCTAssertNil(SlipFeeds.total(["a|2026-11": 40_000], employerKeys: ["a", "b"], month: month, calendar: cal))
        XCTAssertNil(SlipFeeds.total([:], employerKeys: [], month: month, calendar: cal))
    }

    func testYourOwnRatioStays() throws {
        let name: String = "slip-ratio-tests"
        let defaults: UserDefaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        PayPreferences.followSlips(0.8, defaults: defaults)
        XCTAssertEqual(PayPreferences.netRatio(defaults: defaults), 0.8)
        PayPreferences.followSlips(0.81, defaults: defaults)
        XCTAssertEqual(PayPreferences.netRatio(defaults: defaults), 0.81)
        PayPreferences.followSlips(nil, defaults: defaults)
        XCTAssertEqual(PayPreferences.netRatio(defaults: defaults), PayPreferences.defaultNetRatio)
        defaults.set(0.77, forKey: PayPreferences.Key.netRatio)
        PayPreferences.followSlips(0.8, defaults: defaults)
        XCTAssertEqual(PayPreferences.netRatio(defaults: defaults), 0.77)
    }

    func testAskGivesTheRealAmount() {
        let now: Date = makeDate(cal, 2027, 1, 6, 17, 30)
        let kept: AskKeptData = AskKeptData(received: { (interval: DateInterval) -> Int? in interval.start == makeDate(TestCalendar.paris, 2026, 11, 1, 0, 0) ? 81_200 : nil })
        func ask(_ question: String) -> String {
            return AskRules.answer(question, facts: AppFacts(), now: now, calendar: cal, kept: kept) { String(format: "%.2f €", $0) }.text
        }
        XCTAssertEqual(ask("combien j'ai touché en novembre"), "812.00 € net en novembre 2026.")
        XCTAssertFalse(ask("combien j'ai touché en octobre").contains("812"))
    }
}
