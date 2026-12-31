import XCTest
@testable import PersonalLifeTracker

/// Contrat fini : repasser au magasin en client n'est pas une journée de taf.
final class FormerJobTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()

    private func day(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date { return makeDate(cal, 2026, month, day, hour, 0) }

    private func former(_ deals: [FormerJob.Deal], work: Date? = nil, shift: Date? = nil, now: Date) -> Bool {
        return FormerJob.isFormer(place: shop, deals: deals, lastWork: work, lastShift: shift, now: now, calendar: cal)
    }

    func testTheJobIsOverTwoDaysAfterTheLastOne() {
        let ended: FormerJob.Deal = FormerJob.Deal(end: day(11, 30, 0), placeIDs: [shop])
        XCTAssertFalse(former([ended], now: day(11, 30, 22)))
        XCTAssertFalse(former([ended], now: day(12, 1, 1)))
        XCTAssertTrue(former([ended], now: day(12, 2)))
        XCTAssertFalse(former([], now: day(12, 2)))
        // Un autre contrat ici, ou sans lieu noté, continue.
        XCTAssertFalse(former([ended, FormerJob.Deal(end: nil, placeIDs: [])], now: day(12, 2)))
        XCTAssertFalse(former([ended, FormerJob.Deal(end: day(12, 31), placeIDs: [shop])], now: day(12, 2)))
        // Le nouveau taf est ailleurs.
        XCTAssertTrue(former([ended, FormerJob.Deal(end: nil, placeIDs: [UUID()])], now: day(12, 2)))
    }

    func testWorkingAgainMakesItYourJobAgain() {
        let ended: FormerJob.Deal = FormerJob.Deal(end: day(11, 30, 0), placeIDs: [shop])
        XCTAssertTrue(former([ended], work: day(11, 28), shift: day(11, 30), now: day(12, 10)))
        XCTAssertFalse(former([ended], work: day(12, 5), now: day(12, 10)))
        XCTAssertFalse(former([ended], shift: day(12, 12), now: day(12, 10)))
    }

    private func visit(minutes: Double, off: OffWork = .formerJob) -> ClassificationResult {
        let context: VisitContext = VisitContext(placeKey: "ancien", placeType: .courses, alsoWorksHere: true, start: day(12, 10), durationSeconds: minutes * 60, off: off)
        return VisitClassifier.classify(context, habits: HabitModel(), now: day(12, 10, 20), calendar: cal)
    }

    func testShortVisitsAreIgnoredAndLongOnesAsked() {
        XCTAssertEqual(visit(minutes: 10).activity, .shopping)
        XCTAssertFalse(visit(minutes: 10).needsConfirmation)
        XCTAssertEqual(visit(minutes: 60).activity, .unknown)
        XCTAssertTrue(visit(minutes: 60).needsConfirmation)
        XCTAssertEqual(visit(minutes: 300).activity, .work)
        XCTAssertTrue(visit(minutes: 300).needsConfirmation)
        XCTAssertFalse(visit(minutes: 10, off: .leave).needsConfirmation)
        XCTAssertTrue(visit(minutes: 60, off: .leave).reason.contains("en congé"))
    }
}
