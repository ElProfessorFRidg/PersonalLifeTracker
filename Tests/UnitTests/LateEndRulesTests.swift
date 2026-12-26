import XCTest
@testable import PersonalLifeTracker

/// « T'as fini ton taf ? Fin prévue à 21:00, ça tourne encore. »
final class LateEndRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func ask(_ start: Date, _ shifts: [ShiftFact], activity: ActivityType = .work, stillThere: Date? = nil, now: Date) -> LateEnd? {
        return LateEndRules.question(start: start, activity: activity, shifts: shifts, stillThere: stillThere, now: now, calendar: calendar)
    }

    func testAsksAfterThePlannedEnd() {
        let shift: ShiftFact = ShiftFact(start: nov16(14, 0), end: nov16(18, 0))
        let question: LateEnd? = ask(nov16(13, 56), [shift], now: nov16(14, 0))
        XCTAssertEqual(question, LateEnd(date: nov16(18, 45), end: nov16(18, 0)))
        XCTAssertEqual(LateEndRules.body(start: nov16(13, 56), end: question?.end, calendar: calendar), "Fin prévue à 18:00, ça tourne encore.")
        // Heure passée : l'Accueil pose déjà la question.
        XCTAssertNil(ask(nov16(13, 56), [shift], now: nov16(19, 0)))
    }

    func testTwoShiftsInARowAskOnceAtTheRealEnd() {
        let day: [ShiftFact] = [ShiftFact(start: nov16(8, 0), end: nov16(12, 0)), ShiftFact(start: nov16(12, 0), end: nov16(16, 0))]
        XCTAssertEqual(ask(nov16(7, 58), day, now: nov16(8, 0))?.date, nov16(16, 45))
    }

    func testWithoutAPlanItWaitsTenHours() {
        let question: LateEnd? = ask(nov16(8, 0), [], activity: .education, now: nov16(8, 1))
        XCTAssertEqual(question, LateEnd(date: nov16(18, 0), end: nil))
        XCTAssertEqual(LateEndRules.body(start: nov16(8, 0), end: nil, calendar: calendar), "Ça tourne depuis 08:00.")
        XCTAssertEqual(LateEndRules.title(.education), "T'as fini tes cours ?")
    }

    func testTheUsualEndHelpsWithoutAPlan() {
        func date(_ usual: Date) -> Date? {
            return LateEndRules.question(start: nov16(8, 0), activity: .work, shifts: [], usual: usual, stillThere: nil, now: nov16(8, 1), calendar: calendar)?.date
        }
        XCTAssertEqual(date(nov16(12, 0)), nov16(13, 30))
        // Jamais plus tard que la limite de dix heures.
        XCTAssertEqual(date(nov16(17, 30)), nov16(18, 0))
        // Le planning passe devant l'habitude.
        let shift: ShiftFact = ShiftFact(start: nov16(8, 0), end: nov16(14, 0))
        XCTAssertEqual(LateEndRules.question(start: nov16(8, 0), activity: .work, shifts: [shift], usual: nov16(12, 0), stillThere: nil, now: nov16(8, 1),
                                             calendar: calendar), LateEnd(date: nov16(14, 45), end: nov16(14, 0)))
    }

    func testStillThereAsksAgainLater() {
        let shift: ShiftFact = ShiftFact(start: nov16(10, 0), end: nov16(14, 0))
        XCTAssertEqual(ask(nov16(10, 0), [shift], stillThere: nov16(14, 50), now: nov16(14, 50))?.date, nov16(16, 50))
    }

    func testAQuietHourWaitsForTheMorning() throws {
        let shift: ShiftFact = ShiftFact(start: nov16(18, 0), end: nov16(23, 0))
        let date: Date = try XCTUnwrap(ask(nov16(17, 58), [shift], now: nov16(18, 0))?.date)
        XCTAssertFalse(DetectionNotificationRules.isQuietHour(date, calendar: calendar))
        XCTAssertFalse(calendar.isDate(date, inSameDayAs: nov16(18, 0)))
        XCTAssertLessThan(date.timeIntervalSince(nov16(23, 45)), 12 * 3600)
    }
}
