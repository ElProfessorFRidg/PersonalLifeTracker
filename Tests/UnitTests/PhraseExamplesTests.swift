import XCTest
@testable import PersonalLifeTracker

/// Une phrase montrée en exemple doit marcher si on la tape telle quelle.
final class PhraseExamplesTests: XCTestCase {
    func testEveryExampleIsUnderstood() {
        let cal: Calendar = TestCalendar.paris
        var facts: AppFacts = AppFacts()
        for offset in 0..<14 {
            let now: Date = makeDate(cal, 2027, 1, 10 + offset, offset % 2 == 0 ? 9 : 22, 0)
            facts.shifts = offset % 3 == 0 ? [] : [ShiftFact(start: makeDate(cal, 2027, 1, 13 + offset, 14, 0), end: makeDate(cal, 2027, 1, 13 + offset, 18, 0), activity: .work)]
            let list: [String] = PhraseExamples.list(facts: facts, isStudent: offset % 2 == 0, categories: ["Repas"], now: now, calendar: cal)
            XCTAssertEqual(list.count, 6)
            XCTAssertEqual(Set(list).count, 6)
            for line in list where !line.contains("?") {
                XCTAssertNotNil(QuickWish.read(line, categories: ["Repas"], facts: facts, isRunning: false, now: now, calendar: cal), "\(line), le \(10 + offset)")
            }
        }
    }
}
