import XCTest
@testable import PersonalLifeTracker

final class MissedShiftReminderTests: XCTestCase {
    /// Au taf il y a quelqu'un à prévenir, en cours non.
    func testOnlyWorkOffersToWarn() {
        let actions: [String: [String]] = Dictionary(uniqueKeysWithValues: MissedShiftReminder.notificationCategories.map { ($0.identifier, $0.actions.map { $0.identifier }) })
        XCTAssertEqual(actions[MissedShiftReminder.workCategory], [MissedShiftReminder.yesActionID, MissedShiftReminder.lateActionID, MissedShiftReminder.noActionID])
        XCTAssertEqual(actions[MissedShiftReminder.category], [MissedShiftReminder.yesActionID, MissedShiftReminder.noActionID])
    }
}
