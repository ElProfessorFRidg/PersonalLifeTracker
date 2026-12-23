import XCTest
@testable import PersonalLifeTracker

/// Le réveil suit la première chose de la journée, le trajet et le temps de préparation.
final class WakeAlarmRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return nov16(hour, minute).addingTimeInterval(TimeInterval((day - 16) * 86_400))
    }

    private func alarms(_ shifts: [ShiftFact], leaves: [LeaveFact] = [], settings: WakeAlarmSettings = WakeAlarmSettings(),
                        now: Date? = nil) -> [WakeAlarm] {
        return WakeAlarmRules.alarms(shifts: shifts, leaves: leaves, settings: settings, now: now ?? at(16, 20), calendar: calendar,
                                     travel: { $0.activity == .work ? 22 : 0 })
    }

    func testAlarmIsPreparationAndTravelBeforeTheFirstSlot() {
        let list: [WakeAlarm] = alarms([ShiftFact(start: at(17, 14), end: at(17, 18)), ShiftFact(start: at(17, 8), end: at(17, 12)),
                                        ShiftFact(start: at(18, 8), end: at(18, 17), activity: .education)])
        XCTAssertEqual(list.map { $0.date }, [at(17, 6, 38), at(18, 7)])
        XCTAssertEqual(list.map { WakeAlarmRules.reason($0, calendar: calendar) }, ["Taf à 08:00", "Cours à 08:00"])
    }

    func testAfternoonShiftsLeaveAndPassedMorningsDoNotRing() {
        XCTAssertTrue(alarms([ShiftFact(start: at(17, 14), end: at(17, 18))]).isEmpty)
        XCTAssertTrue(alarms([ShiftFact(start: at(16, 8), end: at(16, 12))]).isEmpty)
        let leave: LeaveFact = LeaveFact(startDay: at(17, 0), endDay: at(17, 0))
        XCTAssertTrue(alarms([ShiftFact(start: at(17, 8), end: at(17, 12))], leaves: [leave]).isEmpty)
    }

    func testANightShiftEndingInTheMorningIsNotFollowedByAnAlarm() {
        let night: ShiftFact = ShiftFact(start: at(16, 22), end: at(17, 6))
        XCTAssertTrue(alarms([night, ShiftFact(start: at(17, 11), end: at(17, 12))]).isEmpty)
    }

    func testSkippedDayStaysListedButDoesNotRing() {
        let settings: WakeAlarmSettings = WakeAlarmRules.toggled("2026-11-17", on: false, settings: WakeAlarmSettings(skippedDays: ["2026-11-02"]),
                                                                 now: at(16, 20), calendar: calendar)
        XCTAssertEqual(settings.skippedDays, ["2026-11-17"])
        let list: [WakeAlarm] = alarms([ShiftFact(start: at(17, 8), end: at(17, 12)), ShiftFact(start: at(18, 8), end: at(18, 12))], settings: settings)
        XCTAssertEqual(list.map { $0.isOn }, [false, true])
        let rings: [WakeRing] = WakeAlarmRules.rings(list, ringsTwice: true, calendar: calendar)
        XCTAssertEqual(rings.map { $0.date }, [at(18, 6, 38), at(18, 6, 48)])
        XCTAssertEqual(Set(rings.map { $0.id }).count, 2)
        XCTAssertEqual(rings, WakeAlarmRules.rings(list, ringsTwice: true, calendar: calendar))
    }
}
