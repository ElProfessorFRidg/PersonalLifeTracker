import XCTest
import SwiftData
@testable import PersonalLifeTracker

final class SessionQuickAnswerTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    func testDoubtfulEndOffersFullHourThenExact() {
        let options: [SessionQuickAnswer] = SessionQuickAnswer.options(start: nov16(12, 4), end: nov16(12, 29), calendar: cal)
        XCTAssertEqual(options.map { $0.kind }, [.fullHours, .exact])
        XCTAssertEqual(options.map { $0.seconds }, [3600, 1500])
        XCTAssertEqual(options.first?.chosenEnd, nov16(13, 0))
    }

    func testDoubtUsesNearestHour() {
        let early: [SessionQuickAnswer] = SessionQuickAnswer.options(start: nov16(8, 20), end: nov16(12, 0), calendar: cal)
        XCTAssertEqual(early.first?.chosenStart, nov16(8, 0))
        let late: [SessionQuickAnswer] = SessionQuickAnswer.options(start: nov16(8, 30), end: nov16(12, 0), calendar: cal)
        XCTAssertEqual(late.first?.chosenStart, nov16(9, 0))
    }

    func testAlreadyFullHoursGiveOneAnswer() {
        let options: [SessionQuickAnswer] = SessionQuickAnswer.options(start: nov16(8, 0), end: nov16(12, 0), calendar: cal)
        XCTAssertEqual(options.map { $0.kind }, [.exact])
    }

    /// Chaque réponse, une fois enregistrée, donne bien la durée annoncée en base heures pleines.
    func testStoredAnswerGivesAnnouncedDuration() {
        let start: Date = nov16(12, 4)
        let end: Date = nov16(12, 29)
        for option in SessionQuickAnswer.options(start: start, end: end, calendar: cal) {
            let kept = SessionDurations.retained(base: .fullHours, start: start, end: end, chosenStart: option.chosenStart,
                                                 chosenEnd: option.chosenEnd, calendar: cal)
            XCTAssertFalse(kept.isProvisional)
            XCTAssertEqual(kept.seconds, option.seconds)
        }
    }

    func testFirstOfMonthIsWrittenInFrench() {
        let date: Date = cal.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date()
        XCTAssertEqual(Formatting.dayTitle(date, calendar: cal), "vendredi 1er janvier")
        XCTAssertEqual(Formatting.dayTitle(nov16(8, 0), calendar: cal), "lundi 16 novembre")
    }

    func testOtherChoiceOutsideDoubtIsStillIgnored() {
        XCTAssertEqual(SessionDurations.resolvedBound(exact: nov16(12, 4), chosen: nov16(13, 0), calendar: cal), nov16(12, 0))
    }
}

@MainActor
final class SessionResumeTests: XCTestCase {
    func testResumeReopensTheSession() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let service: SessionService = SessionService(context: context)
        let session: WorkSession = try service.start(activity: .work)
        try service.stop(session)
        XCTAssertTrue(try service.resume(session))
        XCTAssertNil(session.endDate)
    }

    func testResumeRefusesWhenAnotherSessionRuns() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let service: SessionService = SessionService(context: context)
        let first: WorkSession = try service.start(activity: .work)
        try service.stop(first)
        try service.start(activity: .education)
        XCTAssertFalse(try service.resume(first))
        XCTAssertNotNil(first.endDate)
    }
}
