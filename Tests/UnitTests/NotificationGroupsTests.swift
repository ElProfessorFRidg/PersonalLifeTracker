import XCTest
@testable import PersonalLifeTracker

final class NotificationGroupsTests: XCTestCase {
    private let names: [String: String] = ["arrival": "Arrivées", "departure": "Départs", "pay_date": "Date de paie", "pay_period": "Période de paie",
                                           "breaks": "Pauses", "age_rules": "Âge", "homework": "Devoirs"]

    private func groups(_ types: [String]) -> [NotificationGroups.Group] {
        return NotificationGroups.make(types) { names[$0] ?? $0 }
    }

    func testEachThemeHoldsItsOwn() {
        let all: [NotificationGroups.Group] = groups(["departure", "homework", "breaks", "pay_period", "arrival", "pay_date", "age_rules"])
        XCTAssertEqual(all.map { $0.theme }, ["Lieux et détection", "Paie", "Contrat", "Études"])
        XCTAssertEqual(all[0].types, ["arrival", "departure"])
        XCTAssertEqual(all[1].types, ["pay_date", "pay_period"])
        XCTAssertEqual(all[2].types, ["age_rules", "breaks"], "Un accent ne range pas à la fin")
        XCTAssertEqual(all.flatMap { $0.types }.count, 7)
    }

    func testNoEmptyTheme() {
        XCTAssertEqual(groups([]), [])
        XCTAssertEqual(groups(["homework"]).map { $0.theme }, ["Études"])
    }

    func testTheButtonFollowsWhatStillRings() {
        let pay: NotificationGroups.Group = NotificationGroups.Group(theme: "Paie", types: ["pay_date", "pay_period"])
        XCTAssertTrue(pay.isRinging(muted: []))
        XCTAssertTrue(pay.isRinging(muted: ["pay_date"]))
        XCTAssertFalse(pay.isRinging(muted: ["pay_date", "pay_period", "breaks"]))
    }
}
