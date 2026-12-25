import XCTest
@testable import PersonalLifeTracker

/// Les favoris choisis carte par carte.
final class ToolSortingTests: XCTestCase {
    private func next(pinned: [String] = [], seen: Set<String> = [], recent: [String] = [], active: Set<String> = [], isStudent: Bool = false) -> [String] {
        return ToolSorting.next(pinned: pinned, seen: seen, recent: recent, active: active, isStudent: isStudent)
    }

    func testARoundIsShortAndNeverRepeats() {
        let first: [String] = next(recent: ["savings", "savings", "pay"])
        XCTAssertEqual(first.count, ToolSorting.round)
        XCTAssertEqual(first.first, "savings")
        XCTAssertEqual(Set(first).count, first.count)
        XCTAssertFalse(first.contains("pay"))
        XCTAssertTrue(Set(next(seen: Set(first))).isDisjoint(with: first))
        XCTAssertFalse(next(pinned: ["month_forecast"]).contains("month_forecast"))
        XCTAssertEqual(next(seen: Set(ToolSorting.everyday + ToolSorting.school), isStudent: true), [])
    }

    func testSchoolComesFirstForAStudent() {
        XCTAssertEqual(Array(next(isStudent: true).prefix(5)), ToolSorting.school)
        XCTAssertTrue(Set(next()).isDisjoint(with: ToolSorting.school))
    }

    /// Celles qui sonnent ne s'allument pas en glissant une carte.
    func testOneThatRingsWaitsForItsSwitch() {
        XCTAssertFalse(next().contains("holiday_outlook"))
        XCTAssertTrue(next(active: ["holiday_outlook"]).contains("holiday_outlook"))
    }

    func testEveryCardExists() {
        for id in ToolSorting.everyday + ToolSorting.school {
            XCTAssertNotNil(ModuleRegistry.definition(for: id), id)
        }
    }
}
