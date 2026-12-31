import XCTest
@testable import PersonalLifeTracker

/// Ce que les listes montrent : les durées arrondies à zéro, les nouveautés rangées par thème.
final class ShownListsTests: XCTestCase {
    /// Rangées par thème, aucune nouveauté ne se perd ni ne se répète.
    func testAHugeEditionIsSortedByTheme() {
        for edition in News.editions where !edition.themes.isEmpty {
            XCTAssertEqual(Set(edition.themes.flatMap { $0.items.map { $0.id } }), Set(edition.others.map { $0.id }), edition.title)
            XCTAssertEqual(edition.themes.reduce(0) { $0 + $1.items.count }, edition.others.count, edition.title)
        }
        let few: [NewsItem] = (0..<9).map { NewsItem(id: "\($0)", title: "x") }
        XCTAssertTrue(NewsEdition(title: "Longue", items: few).themes.isEmpty)
        let many: [NewsItem] = (0..<30).map { NewsItem(id: "\($0)", title: "x", moduleID: $0 % 2 == 0 ? "pay" : nil) }
        XCTAssertEqual(NewsEdition(title: "Énorme", items: many).themes.map { $0.name }, ["Argent", NewsTheme.everywhere])
    }

    /// 25 min de courses de 15:49 à 16:14 : l'arrondi donne zéro, l'écran dit 25 min. Le taf garde son arrondi.
    func testAnErrandNeverReadsZero() {
        XCTAssertEqual(SessionDurations.shown(0, exact: 1500, activity: .shopping), 1500)
        XCTAssertEqual(SessionDurations.shown(0, exact: 1500, activity: .work), 0)
        XCTAssertEqual(SessionDurations.shown(3600, exact: 1500, activity: .shopping), 3600)
        let errand: SessionFact = SessionFact(activity: .shopping, start: nov16(15, 49), end: nov16(16, 14))
        XCTAssertEqual(errand.countedMinutes(base: .fullHours, now: nov16(20, 0), calendar: TestCalendar.utc), 0)
    }
}
