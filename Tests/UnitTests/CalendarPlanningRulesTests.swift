import XCTest
@testable import PersonalLifeTracker

/// Planning qui suit un calendrier de l'iPhone.
final class CalendarPlanningRulesTests: XCTestCase {
    private let now: Date = nov16(7, 0)
    private let work: CalendarPlanningSource = CalendarPlanningSource(activityRaw: ActivityType.work.rawValue)
    private let school: CalendarPlanningSource = CalendarPlanningSource(activityRaw: ActivityType.education.rawValue)

    private func event(_ from: Date, _ to: Date, _ title: String = "Shift", calendar: String = "a") -> CalendarPlanningEvent {
        return CalendarPlanningEvent(calendarID: calendar, title: title, start: from, end: to)
    }

    private func change(_ events: [CalendarPlanningEvent], shifts: [ShiftFact] = [], state: CalendarPlanningState,
                        available: Set<String> = ["a"]) -> CalendarPlanningChange {
        return CalendarPlanningRules.change(events: events, available: available, shifts: shifts, state: state, now: now)
    }

    /// Les créneaux en base après un premier passage.
    private func saved(_ change: CalendarPlanningChange) -> [ShiftFact] {
        return change.added.map { ShiftFact(start: $0.start, end: $0.end, activity: $0.activity, source: "calendar", note: $0.note) }
    }

    func testChosenCalendarFillsThePlanningOnce() {
        let state: CalendarPlanningState = CalendarPlanningState(sources: ["a": work])
        let events: [CalendarPlanningEvent] = [event(nov16(10, 0), nov16(18, 0)), event(nov16(9, 0), nov16(12, 0), calendar: "b")]
        let first: CalendarPlanningChange = change(events, state: state, available: ["a", "b"])
        XCTAssertEqual(first.added.map { $0.start }, [nov16(10, 0)])
        XCTAssertEqual(first.added.first?.note, "")
        let second: CalendarPlanningChange = change(events, shifts: saved(first), state: first.state, available: ["a", "b"])
        XCTAssertEqual(second.added, [])
        XCTAssertEqual(second.removed, [])
    }

    func testMovedEventReplacesItsShift() {
        let first: CalendarPlanningChange = change([event(nov16(10, 0), nov16(18, 0))], state: CalendarPlanningState(sources: ["a": work]))
        let shifts: [ShiftFact] = saved(first)
        let next: CalendarPlanningChange = change([event(nov16(12, 0), nov16(20, 0))], shifts: shifts, state: first.state)
        XCTAssertEqual(next.added.map { $0.start }, [nov16(12, 0)])
        XCTAssertEqual(next.removed, shifts.map { $0.id })
    }

    func testDeletedOrEditedShiftIsLeftAlone() {
        let events: [CalendarPlanningEvent] = [event(nov16(10, 0), nov16(18, 0))]
        let first: CalendarPlanningChange = change(events, state: CalendarPlanningState(sources: ["a": work]))
        // Supprimé dans l'app : il ne revient pas.
        XCTAssertEqual(change(events, shifts: [], state: first.state).added, [])
        // Heure corrigée dans l'app : gardée telle quelle.
        let edited: ShiftFact = ShiftFact(start: nov16(10, 30), end: nov16(18, 0), activity: .work, source: "calendar")
        let after: CalendarPlanningChange = change(events, shifts: [edited], state: first.state)
        XCTAssertEqual(after.added, [])
        XCTAssertEqual(after.removed, [])
    }

    func testShiftAlreadyThereIsNotDoubled() {
        let photo: ShiftFact = ShiftFact(start: nov16(10, 0), end: nov16(18, 0), activity: .work, source: "photo")
        let result: CalendarPlanningChange = change([event(nov16(10, 0), nov16(18, 0))], shifts: [photo],
                                                    state: CalendarPlanningState(sources: ["a": work]))
        XCTAssertEqual(result.added, [])
        XCTAssertEqual(result.removed, [])
    }

    func testIgnoredCalendarGivesItsShiftsBackButAMissingOneKeepsThem() {
        let first: CalendarPlanningChange = change([event(nov16(10, 0), nov16(18, 0))], state: CalendarPlanningState(sources: ["a": work]))
        let shifts: [ShiftFact] = saved(first)
        XCTAssertEqual(change([], shifts: shifts, state: first.state, available: []).removed, [])
        var ignored: CalendarPlanningState = first.state
        ignored.sources = [:]
        let result: CalendarPlanningChange = change([], shifts: shifts, state: ignored)
        XCTAssertEqual(result.removed, shifts.map { $0.id })
        XCTAssertNil(result.state.known["a"])
    }

    func testCancelledClassesAllDayEventsAndOtherTitlesAreSkipped() {
        var holiday: CalendarPlanningEvent = event(nov16(0, 0), nov16(12, 0), "Pont")
        holiday.isAllDay = true
        let events: [CalendarPlanningEvent] = [holiday, event(nov16(8, 0), nov16(9, 0), "COURS ANNULÉ - Maths"),
                                               event(nov16(9, 0), nov16(10, 0), "Prof. absent - SVT"), event(nov16(10, 0), nov16(12, 0), "Physique")]
        XCTAssertEqual(CalendarPlanningRules.planned(events, source: school).map { $0.note }, ["Physique"])
        var filtered: CalendarPlanningSource = work
        filtered.keyword = "Équipe "
        let mixed: [CalendarPlanningEvent] = [event(nov16(8, 0), nov16(12, 0), "Dentiste"), event(nov16(14, 0), nov16(18, 0), "Caisse equipe B")]
        XCTAssertEqual(CalendarPlanningRules.planned(mixed, source: filtered).map { $0.start }, [nov16(14, 0)])
    }

    func testRunningShiftIsNeverRemoved() {
        let started: ShiftFact = ShiftFact(start: nov16(6, 0), end: nov16(9, 0), activity: .work, source: "calendar")
        let known: String = CalendarPlanningRules.key(activity: .work, start: nov16(6, 0), end: nov16(9, 0), note: "")
        let state: CalendarPlanningState = CalendarPlanningState(sources: ["a": work], known: ["a": [known]])
        XCTAssertEqual(change([], shifts: [started], state: state).removed, [])
    }

    func testPlanningCalendarsComeFirst() {
        XCTAssertTrue(CalendarPlanningRules.looksUseful("Pronote 2nde"))
        XCTAssertTrue(CalendarPlanningRules.looksUseful("École Directe"))
        XCTAssertFalse(CalendarPlanningRules.looksUseful("Famille"))
    }
}
