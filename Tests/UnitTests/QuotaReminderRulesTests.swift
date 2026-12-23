import XCTest
@testable import PersonalLifeTracker

/// Scénario AN : quota de 13 h, l'alerte sonne pendant la session, une seule fois par seuil.
final class QuotaReminderRulesTests: XCTestCase {
    private let now: Date = Date(timeIntervalSince1970: 1_794_000_000)

    func testTwoHoursLeftRingsAtTheRightMinute() {
        let list: [ModuleReminder] = QuotaReminderRules.reminders(doneMinutes: 10 * 60, limitMinutes: 13 * 60, thresholds: [120], now: now)
        XCTAssertEqual(list.map { $0.date }, [now.addingTimeInterval(3600)])
        XCTAssertEqual(list.first?.title, "Plus que 2 h avant ton quota de la semaine.")
        XCTAssertEqual(list.first?.body, "11 h faites sur 13 h.")
    }

    func testAPassedThresholdNeverRingsAgain() {
        let list: [ModuleReminder] = QuotaReminderRules.reminders(doneMinutes: 11 * 60 + 30, limitMinutes: 13 * 60, thresholds: [0, 60, 120], now: now)
        XCTAssertEqual(list.map { $0.key }, ["quota60", "quota0"])
        XCTAssertEqual(list.last?.date, now.addingTimeInterval(90 * 60))
    }

    func testNothingWithoutQuotaOrWhenItIsFarAway() {
        XCTAssertTrue(QuotaReminderRules.reminders(doneMinutes: 60, limitMinutes: 0, thresholds: [120], now: now).isEmpty)
        XCTAssertTrue(QuotaReminderRules.reminders(doneMinutes: 60, limitMinutes: 35 * 60, thresholds: [120], now: now).isEmpty)
        XCTAssertTrue(QuotaReminderRules.reminders(doneMinutes: 60, limitMinutes: 13 * 60, thresholds: [], now: now).isEmpty)
    }
}
