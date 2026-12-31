import XCTest
@testable import PersonalLifeTracker

/// Un jour de congé : aucun rappel ne parle du taf qui y était prévu.
final class DayOffRemindersTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func facts(off: Bool) -> AppFacts {
        var f: AppFacts = AppFacts()
        f.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 9, 10, 0), end: makeDate(cal, 2027, 1, 9, 18, 0), activity: .work),
                    ShiftFact(start: makeDate(cal, 2027, 1, 12, 17, 0), end: makeDate(cal, 2027, 1, 12, 21, 0), activity: .work)]
        if off { f.leaves = [LeaveFact(startDay: makeDate(cal, 2027, 1, 8, 0, 0), endDay: makeDate(cal, 2027, 1, 17, 0, 0), kind: LeaveKindChoice.sick.rawValue)] }
        return f
    }

    private var now: Date { return makeDate(cal, 2027, 1, 7, 8, 0) }

    func testTheWeekendSaysLeave() {
        XCTAssertEqual(WeekAheadRules.weekend(facts: facts(off: false), selected: [6, 7], hour: 18, now: now, calendar: cal)?.body, "Samedi : taf 10:00 à 18:00. Dimanche : rien de prévu.")
        XCTAssertEqual(WeekAheadRules.weekend(facts: facts(off: true), selected: [6, 7], hour: 18, now: now, calendar: cal)?.body, "Samedi : en congé. Dimanche : en congé.")
    }

    func testNoWeekNoBriefNoChecklist() {
        XCTAssertNotNil(WeekAheadRules.week(facts: facts(off: false), hour: 18, now: now, calendar: cal))
        XCTAssertNil(WeekAheadRules.week(facts: facts(off: true), hour: 18, now: now, calendar: cal))
        XCTAssertEqual(QuoBriefRules.reminders(facts: facts(off: false), settings: QuoBriefSettings(), now: now, calendar: cal).count, 2)
        XCTAssertTrue(QuoBriefRules.reminders(facts: facts(off: true), settings: QuoBriefSettings(), now: now, calendar: cal).isEmpty)
        XCTAssertTrue(QuoChecklistRules.reminders(list: QuoChecklist(), facts: facts(off: true), now: now, calendar: cal).isEmpty)
        XCTAssertTrue(EcoleClasses.nightSlots(facts: facts(off: true), classes: [], calendar: cal).isEmpty)
    }

    func testTheAssistantSaysLeave() {
        func said(_ f: AppFacts) -> String { return AskRules.answer("Je bosse samedi ?", facts: f, now: now, calendar: cal, money: { "\($0) €" }).text }
        XCTAssertEqual(said(facts(off: false)), "Samedi 9 janvier : de 10:00 à 18:00.")
        XCTAssertEqual(said(facts(off: true)), "T'es en congé samedi 9 janvier.")
    }

    /// Un long trajet avance le résumé du matin : une demi-heure avant de partir.
    func testTheBriefComesBeforeLeaving() {
        let list: [ModuleReminder] = QuoBriefRules.reminders(facts: facts(off: false), settings: QuoBriefSettings(), now: now, calendar: cal, departure: { $0.start.addingTimeInterval(-3000) })
        XCTAssertEqual(list.first?.date, makeDate(cal, 2027, 1, 9, 8, 40))
    }
}
