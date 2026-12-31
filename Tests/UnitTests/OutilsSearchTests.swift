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
        // Le mot entier d'abord : « cours » n'est pas « courses », « caf » n'est pas « café ».
        let first: [(String, String)] = [("caf", "job_perks"), ("courses", "shopping_list"), ("jour de paie", "until_payday"), ("démission", "leaving_job"), ("uber", "travel_cost"),
                                         ("acompte", "work_messages"), ("job d'été", "job_hunt"), ("deuxième job", "multi_employer"), ("18 ans", "rest_alert"), ("stress", "rough_day"),
                                         ("quand je finis", "end_of_day_countdown"), ("focus", "focus"), ("grippe", "leave")]
        for (query, id) in first { XCTAssertEqual(ModuleCatalog.ranked(query: OutilsSearch.essential(query)).first?.id, id, query) }
        XCTAssertNotEqual(ModuleCatalog.ranked(query: "cours").first?.id, "shopping_list")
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

    /// L'index rend exactement ce que donne la comparaison texte par texte, dans le même ordre.
    func testTheWordIndexFindsTheSameItems() {
        let items: [BLSearchItem] = [
            BLSearchItem(id: "1", kind: .employer, title: "Taf, mardi 12 décembre 2026", subtitle: "18:00 · Supérette du Canal", extra: "note"),
            BLSearchItem(id: "2", kind: .employer, title: "Cours, mardi 5 janvier 2027", subtitle: "08:00 · Fac de lettres"),
            BLSearchItem(id: "3", kind: .employer, title: "Supérette", subtitle: "12 quai de la Loire", extra: "lieu"),
            BLSearchItem(id: "4", kind: .employer, title: "Prévu : Taf", subtitle: "10:30  Épicerie-du-Pont L'été", extra: "planning")
        ]
        let index: BLSearchIndex = BLSearchIndex(items)
        for query in ["su", "SUPERETTE", "superrette", "mardi 12", "12", "decembre", "épicerie pont", "été", "erette", "rien du tout", "", "  ", "'", "quai fac"] {
            let slow: [BLSearchItem] = items.filter { BilansSearch.matches(query: query, text: "\($0.title) \($0.subtitle) \($0.extra)") }
            XCTAssertEqual(index.search(query), slow, "« \(query) »")
        }
        XCTAssertEqual(index.search("mardi 12").map { $0.id }, ["1"])
        XCTAssertEqual(index.search("taf", limit: 1).map { $0.id }, ["1"], "la limite garde les premiers")
    }
}
