import XCTest
@testable import PersonalLifeTracker

final class ToolTwinsTests: XCTestCase {
    /// Le même écran n'a qu'une tuile. Sa jumelle éteinte, la fonction garde la sienne.
    func testTwinsShareOneTile() {
        XCTAssertEqual(ToolTwins.visible(["multi_employer", "multi_site", "pay"]), ["multi_employer", "pay"])
        XCTAssertEqual(ToolTwins.visible(["multi_site", "pay"]), ["multi_site", "pay"])
    }

    /// Une tuile en moins, seulement si l'écran gardé mène à l'autre.
    func testTheKeptScreenLeadsToTheHiddenOne() {
        for hidden in ["multi_site"] {
            for main in ToolTwins.table[hidden] ?? [] { XCTAssertTrue(ToolLinks.after(main).contains(hidden), hidden) }
        }
    }

    /// Aucune fonction ne peut disparaître : celle qui remplace existe et reste visible.
    func testNothingIsLost() {
        let known: Set<String> = Set(ModuleRegistry.all.map { $0.id })
        for (hidden, mains) in ToolTwins.table {
            XCTAssertTrue(known.contains(hidden), hidden)
            XCTAssertTrue(Set(mains).isSubset(of: known), hidden)
            XCTAssertFalse(ToolTwins.visible(Set(mains + [hidden])).isEmpty)
        }
    }
}
