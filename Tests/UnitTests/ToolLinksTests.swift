import XCTest
@testable import PersonalLifeTracker

final class ToolLinksTests: XCTestCase {
    /// Chaque lien mène à une vraie fonction, jamais à elle-même, jamais deux fois à la même.
    func testEveryLinkLeadsSomewhere() {
        for (id, next) in ToolLinks.table {
            XCTAssertNotNil(ModuleRegistry.definition(for: id), id)
            XCTAssertFalse(next.contains(id), id)
            XCTAssertEqual(Set(next).count, next.count, id)
            XCTAssertLessThanOrEqual(next.count, ToolLinks.limit, id)
            for other in next { XCTAssertNotNil(ModuleRegistry.definition(for: other), "\(id) vers \(other)") }
        }
    }

    func testUnknownScreensStayQuiet() {
        XCTAssertTrue(ToolLinks.after("core").isEmpty)
        XCTAssertEqual(ToolLinks.after("wake_alarm").first, "travel_departure")
        XCTAssertEqual(ToolLinks.after("weekly_review").first, "data_trust")
    }
}
