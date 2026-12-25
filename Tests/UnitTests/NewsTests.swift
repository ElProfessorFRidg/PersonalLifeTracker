import XCTest
@testable import PersonalLifeTracker

final class NewsTests: XCTestCase {
    @MainActor func testEveryLineLeadsSomewhereReal() {
        XCTAssertEqual(Set(News.items.map { $0.id }).count, News.items.count)
        for item in News.items {
            XCTAssertTrue(item.moduleID != nil || item.demo != nil, item.id)
            if let id = item.moduleID { XCTAssertTrue(ModuleScreens.hasScreen(id), id) }
        }
    }

    func testAnnouncedOnceToThoseWhoKnowTheApp() {
        XCTAssertTrue(News.isWaiting(seen: "", sessions: 3))
        XCTAssertTrue(News.isWaiting(seen: "2026-11", sessions: 3))
        XCTAssertFalse(News.isWaiting(seen: News.edition, sessions: 3))
        XCTAssertFalse(News.isWaiting(seen: "", sessions: 0))
    }
}
