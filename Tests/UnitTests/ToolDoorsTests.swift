import XCTest
@testable import PersonalLifeTracker

final class ToolDoorsTests: XCTestCase {
    private func door(_ id: String) -> ToolDoor { return ToolDoor(moduleID: id, title: id) }

    func testWhatHelpsNowComesFirstWithoutRepeating() {
        let found: [ToolDoor] = ToolDoors.choose(picks: [door("pay_date"), door("savings")], recents: [door("notes")],
                                                 active: ["pay_date", "savings", "notes"])
        XCTAssertEqual(found.map { $0.moduleID }, ["pay_date", "savings"])
        let again: [ToolDoor] = ToolDoors.choose(picks: [door("notes")], recents: [door("notes"), door("savings")], active: ["notes", "savings"])
        XCTAssertEqual(again.map { $0.moduleID }, ["notes", "savings"])
    }

    func testASwitchedOffFunctionHasNoDoor() {
        XCTAssertEqual(ToolDoors.choose(picks: [door("wake_alarm")], recents: [door("notes")], active: ["notes"]).map { $0.moduleID }, ["notes"])
        XCTAssertTrue(ToolDoors.choose(picks: [], recents: [], active: ["notes"]).isEmpty)
    }

    func testTheTypeOfAShortcutLeadsBackToItsFunction() {
        XCTAssertEqual(ToolDoors.moduleID(type: ToolDoors.type(for: "savings")), "savings")
        XCTAssertNil(ToolDoors.moduleID(type: "plt.quick.start"))
        XCTAssertNil(ToolDoors.moduleID(type: ToolDoors.type(for: "inconnue")))
    }

    func testEveryFunctionCanBeFoundByAWord() {
        for module in ModuleRegistry.all {
            let words: [String] = ToolDoors.words(for: module)
            XCTAssertFalse(words.isEmpty, module.id)
            XCTAssertEqual(words.count, Set(words).count, module.id)
        }
    }

    func testTheIndexIsRedoneOnlyWhenSomethingChanges() {
        XCTAssertEqual(ToolDoors.signature(ids: ["b", "a"], version: "1"), ToolDoors.signature(ids: ["a", "b"], version: "1"))
        XCTAssertNotEqual(ToolDoors.signature(ids: ["a"], version: "1"), ToolDoors.signature(ids: ["a"], version: "2"))
        XCTAssertNotEqual(ToolDoors.signature(ids: ["a"], version: "1"), ToolDoors.signature(ids: ["a", "b"], version: "1"))
    }
}
