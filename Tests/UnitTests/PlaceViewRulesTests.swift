import XCTest
@testable import PersonalLifeTracker

final class PlaceViewRulesTests: XCTestCase {
    private var calendar: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? TimeZone(secondsFromGMT: 3600)!
        return c
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func testTouchText() {
        XCTAssertNil(PlaceViewRules.touchText(names: []))
        XCTAssertEqual(PlaceViewRules.touchText(names: ["Lycée"]), "Touche Lycée")
        XCTAssertEqual(PlaceViewRules.touchText(names: ["Lycée", "Gare"]), "Touche Lycée et Gare")
        XCTAssertEqual(PlaceViewRules.touchText(names: ["Lycée", "Gare", "Marché"]), "Touche Lycée et 2 autres")
    }

    func testMonthCountsWorkAndStudyOnly() {
        let inputs: [DaySessionInput] = [
            DaySessionInput(start: date(12, 3, 18), end: date(12, 3, 22), activity: .work),
            DaySessionInput(start: date(12, 4, 8), end: date(12, 4, 10), activity: .education),
            DaySessionInput(start: date(12, 5, 8), end: date(12, 5, 9), activity: .shopping),
            DaySessionInput(start: date(11, 20, 8), end: date(11, 20, 12), activity: .work)
        ]
        let total: PlaceViewRules.MonthTotal = PlaceViewRules.countedMonth(inputs: inputs, base: .exact, now: date(12, 22, 12), calendar: calendar)
        XCTAssertEqual(total.visits, 2)
        XCTAssertEqual(total.seconds, 6 * 3600)
        XCTAssertFalse(total.hasProvisional)
    }

    func testMonthRemovesUnpaidBreak() {
        let pause: BreakInterval = BreakInterval(start: date(12, 3, 20), end: date(12, 3, 20, 30))
        let inputs: [DaySessionInput] = [
            DaySessionInput(start: date(12, 3, 18), end: date(12, 3, 22), activity: .work, unpaid: [pause])
        ]
        let total: PlaceViewRules.MonthTotal = PlaceViewRules.countedMonth(inputs: inputs, base: .exact, now: date(12, 22, 12), calendar: calendar)
        XCTAssertEqual(total.seconds, 3 * 3600 + 1800)
    }

    func testAddressIsDroppedOnlyAfterARealMove() {
        XCTAssertEqual(PlaceViewRules.address(previous: "1 rue A", typed: "1 rue A", movedMeters: 40), "1 rue A")
        XCTAssertEqual(PlaceViewRules.address(previous: "1 rue A", typed: "1 rue A", movedMeters: 101), "")
        XCTAssertEqual(PlaceViewRules.address(previous: "1 rue A", typed: " 2 rue B ", movedMeters: 900), "2 rue B")
    }

    func testSuggestedNameComesFromTheShopThenFromTheType() {
        XCTAssertEqual(PlaceViewRules.suggestedName(found: "Supérette du Canal", address: "12 quai du Canal, Ville", type: .taf, existingNames: []),
                       "Supérette du Canal")
        XCTAssertEqual(PlaceViewRules.suggestedName(found: "12 quai du Canal", address: "12 quai du Canal, Ville", type: .taf, existingNames: []), "Taf")
        XCTAssertEqual(PlaceViewRules.suggestedName(found: "Fac de lettres", address: "3 rue des Lettres", type: .domicile, existingNames: []), "Domicile")
        XCTAssertEqual(PlaceViewRules.suggestedName(found: nil, address: "", type: .taf, existingNames: ["taf"]), "Taf 2")
        XCTAssertNil(PlaceViewRules.suggestedName(found: nil, address: "", type: nil, existingNames: []))
    }

    func testDraftIssueFollowsTheScreenOrder() {
        XCTAssertEqual(PlaceViewRules.draftIssue(positionChosen: false, name: "", existingNames: [], hasType: false), .position)
        XCTAssertEqual(PlaceViewRules.draftIssue(positionChosen: true, name: "   ", existingNames: [], hasType: false), .name(.empty))
        XCTAssertEqual(PlaceViewRules.draftIssue(positionChosen: true, name: "gare", existingNames: ["Gare"], hasType: true), .name(.duplicate))
        XCTAssertEqual(PlaceViewRules.draftIssue(positionChosen: true, name: "Gare", existingNames: [], hasType: false), .type)
        XCTAssertNil(PlaceViewRules.draftIssue(positionChosen: true, name: "Gare", existingNames: ["Lycée"], hasType: true))
    }
}
