import XCTest
@testable import PersonalLifeTracker

/// Contrat de 13 h (780 min). Attendus calculés à la main.
final class HoursGapTests: XCTestCase {
    private func text(_ gap: HoursGap?) -> String? {
        return gap?.text.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    func testFinishedWeekIsMoreLessOrEven() {
        XCTAssertEqual(text(HoursGap.of(done: 900, contract: 780, isFinished: true)), "2 h en plus")
        XCTAssertEqual(text(HoursGap.of(done: 540, contract: 780, isFinished: true)), "4 h en moins")
        XCTAssertEqual(text(HoursGap.of(done: 780, contract: 780, isFinished: true)), "Pile ton contrat")
    }

    /// 4 h faites et 5 h prévues : 4 h manquent au planning. Sans rien de prévu, il reste du temps : pas encore « en moins ».
    func testRunningWeekCountsWhatIsPlanned() {
        XCTAssertEqual(text(HoursGap.of(done: 240, planned: 300, contract: 780, isFinished: false)), "4 h en moins")
        XCTAssertEqual(text(HoursGap.of(done: 240, planned: 540, contract: 780, isFinished: false)), "Pile ton contrat")
        XCTAssertEqual(text(HoursGap.of(done: 649, planned: 288, contract: 780, isFinished: false)), "2 h 37 en plus")
        XCTAssertEqual(text(HoursGap.of(done: 240, contract: 780, isFinished: false)), "Reste 9 h")
    }

    /// Une réponse manque : la semaine en cours compte le créneau, la semaine finie ne conclut pas.
    func testWaitingShiftIsNeverCalledMissing() {
        XCTAssertEqual(HoursGap.of(done: 240, waiting: 300, planned: 240, contract: 780, isFinished: false), .even)
        XCTAssertNil(HoursGap.of(done: 480, waiting: 300, contract: 780, isFinished: true))
    }

    func testNothingToCompare() {
        XCTAssertNil(HoursGap.of(done: 240, contract: nil, isFinished: true))
        XCTAssertNil(HoursGap.of(done: 0, contract: 780, isFinished: true))
        XCTAssertNil(HoursGap.of(done: 240, contract: 780, isFinished: true, isLackExcused: true))
        XCTAssertEqual(HoursGap.of(done: 840, contract: 780, isFinished: true, isLackExcused: true), .more(60))
    }

    func testShiftGapIsSignedAndIgnoresAFewMinutes() {
        XCTAssertEqual(HoursGap.short(15), "+15\u{00A0}min")
        XCTAssertEqual(HoursGap.short(-90), "\u{2212}1\u{00A0}h\u{00A0}30")
        XCTAssertNil(HoursGap.short(4))
        XCTAssertNil(HoursGap.short(nil))
        XCTAssertEqual(HoursGap.spoken(-90), "1\u{00A0}h\u{00A0}30 en moins")
    }

    /// +2 h, −4 h, une semaine de congé, pile, +1 h : 3 h en plus, 4 h en moins, 1 h en moins au total, sur 4 semaines.
    func testTallyAddsWeeksUp() throws {
        let tally: HoursTally = try XCTUnwrap(HoursTally.of([.more(120), .less(240), nil, .even, .more(60)]))
        XCTAssertEqual(tally, HoursTally(weeks: 4, more: 180, less: 240))
        XCTAssertEqual(text(tally.net), "1 h en moins")
        XCTAssertNil(HoursTally.of([.more(120), nil]))
    }
}
