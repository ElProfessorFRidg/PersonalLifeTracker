import XCTest
@testable import PersonalLifeTracker

final class NewsTests: XCTestCase {
    @MainActor func testEveryLineLeadsSomewhereReal() {
        XCTAssertEqual(Set(News.items.map { $0.id }).count, News.items.count)
        XCTAssertEqual(Set(News.editions.map { $0.id }).count, News.editions.count)
        for edition in News.editions { XCTAssertFalse(edition.items.isEmpty, edition.title) }
        for item in News.items {
            XCTAssertTrue(item.moduleID != nil || item.demo != nil, item.id)
            XCTAssertFalse(item.id.contains(","), item.id)
            XCTAssertLessThanOrEqual(item.title.count, 52, item.title)
            if let id = item.moduleID { XCTAssertTrue(ModuleScreens.hasScreen(id), id) }
        }
    }

    func testAnnouncedOnceToThoseWhoKnowTheApp() {
        let all: Int = News.items.count
        XCTAssertEqual(News.waiting(stored: "", sessions: 3).count, all)
        XCTAssertEqual(News.waiting(stored: "", sessions: 0).count, 0)
        let read: String = News.items.map { $0.id }.joined(separator: ",")
        XCTAssertEqual(News.waiting(stored: read, sessions: 3), [])
    }

    /// Le défaut d'avant : une liste ouverte une fois n'annonçait plus jamais rien.
    func testANewLineComesBackEvenAfterReading() {
        let read: String = News.items.dropFirst().map { $0.id }.joined(separator: ",")
        XCTAssertEqual(News.fresh(stored: read).map { $0.id }, [News.items[0].id])
        let old: [String] = News.fresh(stored: "2026-12").map { $0.id }
        XCTAssertTrue(old.contains("lexicon"))
        XCTAssertFalse(old.contains("back"))
    }

    func testALongEditionOpensOnItsFirstLines() {
        let items: [NewsItem] = (0..<9).map { NewsItem(id: "\($0)", title: "x") }
        let long: NewsEdition = NewsEdition(title: "Longue", items: items)
        XCTAssertEqual(long.first.map { $0.id }, ["0", "1", "2", "3", "4", "5"])
        XCTAssertEqual(long.others.count, 3)
        // Jamais « 1 autre » : la ligne prend la même place.
        XCTAssertTrue(NewsEdition(title: "Courte", items: Array(items.prefix(7))).others.isEmpty)
    }

    func testReadingMarksEverything() throws {
        let suite: String = "PLTNews.\(UUID().uuidString)"
        let defaults: UserDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertFalse(News.fresh(stored: News.stored(in: defaults)).isEmpty)
        News.markRead(in: defaults)
        XCTAssertTrue(News.fresh(stored: News.stored(in: defaults)).isEmpty)
    }
}
