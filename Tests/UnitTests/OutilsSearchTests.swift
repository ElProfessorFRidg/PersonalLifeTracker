import XCTest
@testable import PersonalLifeTracker

final class OutilsSearchTests: XCTestCase {

    func testSmallWordsAreDropped() {
        XCTAssertEqual(OutilsSearch.essential("combien je gagne"), "gagne")
        XCTAssertEqual(OutilsSearch.essential("mes heures d'école"), "heures école")
        XCTAssertEqual(OutilsSearch.essential("de la"), "de la")
        XCTAssertEqual(OutilsSearch.essential("paie"), "paie")
    }

    func testASentenceFindsTheSameToolAsItsMainWord() {
        let sentence: [String] = ModuleCatalog.ranked(query: OutilsSearch.essential("je prends le bus")).map { $0.id }
        let word: [String] = ModuleCatalog.ranked(query: "prends bus").map { $0.id }
        XCTAssertEqual(sentence, word)
        XCTAssertTrue(ModuleCatalog.ranked(query: OutilsSearch.essential("mon bus")).map { $0.id }.contains("travel_departure"))
    }

    func testRecentToolsKeepTheLastOpenedFirstWithoutDuplicates() {
        XCTAssertEqual(RecentTools.added("pay", to: "leave,pay,recaps"), "pay,leave,recaps")
        XCTAssertEqual(RecentTools.added("pay", to: ""), "pay")
        let full: String = (1...8).map { "m\($0)" }.joined(separator: ",")
        let next: [String] = RecentTools.decode(RecentTools.added("new", to: full))
        XCTAssertEqual(next.count, RecentTools.limit)
        XCTAssertEqual(next.first, "new")
        XCTAssertFalse(next.contains("m8"))
    }
}
