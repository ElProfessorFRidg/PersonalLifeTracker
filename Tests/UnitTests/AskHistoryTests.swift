import XCTest
@testable import PersonalLifeTracker

final class AskHistoryTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private let now: Date = Date(timeIntervalSince1970: 1_800_000_000)

    func testAQuestionAskedTwiceComesBack() {
        var history: AskHistory = AskHistory().adding("j'ai quoi demain", now: now)
        XCTAssertEqual(history.usual(now: now), [])
        history = history.adding("J'ai quoi demain ?", now: now)
        XCTAssertEqual(history.usual(now: now), ["J'ai quoi demain ?"], "La même question, écrite autrement")
        XCTAssertEqual(history.entries.count, 1)
    }

    func testTheMostAskedFirstAndOldOnesLeave() {
        var history: AskHistory = AskHistory()
        for _ in 0..<2 { history = history.adding("ma paie", now: now) }
        for _ in 0..<4 { history = history.adding("je finis quand", now: now.addingTimeInterval(-day)) }
        for _ in 0..<9 { history = history.adding("vieille question", now: now.addingTimeInterval(-90 * day)) }
        XCTAssertEqual(history.usual(now: now), ["Je finis quand", "Ma paie"])
    }

    func testItStaysSmall() {
        var history: AskHistory = AskHistory()
        for index in 0..<100 { history = history.adding("question \(index)", now: now) }
        XCTAssertEqual(history.entries.count, AskHistory.limit)
        XCTAssertEqual(history.adding(String(repeating: "a", count: 80), now: now), history)
        XCTAssertEqual(history.adding("  ? ", now: now), history)
    }
}
