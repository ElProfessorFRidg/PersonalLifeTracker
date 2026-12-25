import XCTest
@testable import PersonalLifeTracker

/// Le widget « Pour toi » : propositions préparées d'avance, sans montant.
final class WidgetPicksTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func pick(_ id: String) -> WidgetPick { return WidgetPick(moduleID: id, title: id, reason: "", symbol: "star", toneName: "work") }

    func testProposalsFollowTheHourThenExpire() {
        let moments: [WidgetPickMoment] = [WidgetPickMoment(from: nov16(18, 0), picks: [pick("soir")]),
                                           WidgetPickMoment(from: nov17(7, 0), picks: [pick("matin")])]
        XCTAssertEqual(WidgetPickMoment.current(moments, at: nov16(17, 0)), [], "pas encore")
        XCTAssertEqual(WidgetPickMoment.current(moments, at: nov16(19, 0)).map { $0.moduleID }, ["soir"])
        XCTAssertEqual(WidgetPickMoment.current(moments, at: nov17(7, 0)).map { $0.moduleID }, ["matin"])
        XCTAssertEqual(WidgetPickMoment.current(moments, at: nov17(19, 1)), [], "rien de préparé depuis plus de douze heures")
    }

    func testMomentsStartAtARoundHour() {
        let found: [Date] = WidgetPickMoment.moments(now: nov16(19, 10), days: 2, calendar: cal)
        XCTAssertEqual(found, [nov16(18, 0), nov17(0, 0), nov17(7, 0), nov17(12, 0), nov17(18, 0)])
        XCTAssertEqual(found, WidgetPickMoment.moments(now: nov16(19, 40), days: 2, calendar: cal))
    }

    func testAnAmountNeverReachesTheHomeScreen() {
        let money: SmartPick = SmartPick("pay_date", key: "a", title: "Ta paie arrive", reason: "≈ 412 €", score: 70, tone: .work)
        XCTAssertEqual(WidgetSnapshotBuilder.pick(money, symbol: "eurosign").reason, "")
        let hours: SmartPick = SmartPick("month_forecast", key: "a", title: "Ta fin de mois", reason: "Encore 4 créneaux", score: 40, tone: .danger)
        XCTAssertEqual(WidgetSnapshotBuilder.pick(hours, symbol: "chart.bar"),
                       WidgetPick(moduleID: "month_forecast", title: "Ta fin de mois", reason: "Encore 4 créneaux", symbol: "chart.bar", toneName: "danger"))
    }

    func testAWidgetRowOpensItsFunction() throws {
        for module in ModuleRegistry.all {
            let url: URL = try XCTUnwrap(WidgetLink.url(for: module.id))
            XCTAssertEqual(WidgetLink.moduleID(url), module.id)
        }
        XCTAssertNil(WidgetLink.moduleID(URL(fileURLWithPath: "/tmp/planning.pdf")))
    }

    func testASnapshotFromAnOlderVersionStillReads() throws {
        let snapshot: WidgetSnapshot = WidgetSnapshotBuilder.build(facts: AppFacts(), moduleEnabled: true, showPlace: true, now: nov16(19, 10), calendar: cal)
        var object: [String: Any] = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object["picks"] = nil
        let old: WidgetContent = WidgetContent.from(data: try JSONSerialization.data(withJSONObject: object))
        guard case .ready(let read) = old else { return XCTFail("illisible") }
        XCTAssertTrue(read.picks(at: nov16(19, 10)).isEmpty)
    }
}
