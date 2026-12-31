import XCTest
@testable import PersonalLifeTracker

final class ToolLinksTests: XCTestCase {
    /// Chaque lien mène à une vraie fonction, et on ne tourne jamais en rond.
    func testEveryLinkLeadsSomewhere() {
        for (id, next) in ToolLinks.table {
            XCTAssertNotNil(ModuleRegistry.definition(for: id), id)
            XCTAssertNotNil(ModuleRegistry.definition(for: next), "\(id) vers \(next)")
            var step: String? = next
            for _ in 0..<ToolLinks.table.count { if let one = step { XCTAssertNotEqual(one, id, "on revient sur \(id)"); step = ToolLinks.table[one] } }
            XCTAssertNil(step, id)
        }
    }

    func testUnknownScreensStayQuiet() {
        XCTAssertTrue(ToolLinks.after("core").isEmpty)
        XCTAssertEqual(ToolLinks.after("travel_departure"), ["wake_alarm"])
        XCTAssertEqual(ToolLinks.after("weekly_review").first, "day_replay")
    }
}
