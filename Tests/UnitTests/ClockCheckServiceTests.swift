import SwiftData
import XCTest
@testable import PersonalLifeTracker

/// Un iPhone éteint puis rallumé ne déclenche ni alerte ni doute sur une session. Une heure qui recule, si.
@MainActor
final class ClockCheckServiceTests: XCTestCase {

    private func observe(_ context: ModelContext, _ wall: Date, uptime: TimeInterval, _ defaults: UserDefaults) {
        ClockCheckService.observe(context: context, now: wall, uptime: uptime, timeZone: TestCalendar.utc.timeZone, defaults: defaults)
    }

    func testRestartRaisesNoAlertAndKeepsTheSessionConfirmed() throws {
        let (defaults, name) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let session: WorkSession = WorkSession(activity: .work, start: nov16(9, 0), end: nov16(13, 0))
        context.insert(session)
        try context.save()

        observe(context, nov16(12, 40), uptime: 300, defaults)
        observe(context, nov16(14, 27), uptime: 720, defaults)
        XCTAssertNil(ClockCheckStore(defaults: defaults).loadAlert())
        XCTAssertTrue(session.isConfirmed)
    }

    func testClockSetBackStillWarnsAndFlagsTheSession() throws {
        let (defaults, name) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let session: WorkSession = WorkSession(activity: .work, start: nov16(9, 0), end: nov16(13, 0))
        context.insert(session)
        try context.save()

        observe(context, nov16(12, 40), uptime: 300, defaults)
        observe(context, nov16(11, 7), uptime: 720, defaults)
        let alert: ClockAlert = try XCTUnwrap(ClockCheckStore(defaults: defaults).loadAlert())
        XCTAssertEqual(alert.jump?.direction, .backward)
        XCTAssertEqual(alert.affectedSessionCount, 1)
        XCTAssertFalse(session.isConfirmed)
    }
}
