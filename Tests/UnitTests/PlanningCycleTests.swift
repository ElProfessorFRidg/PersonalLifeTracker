import XCTest
@testable import PersonalLifeTracker

/// Une semaine vide se remplit d'après le rythme des semaines passées, sans passer par Outils.
/// Lundi 16 novembre 2026 : semaine en cours. Semaines A (lundi 9 h à 13 h) et B (mardi 14 h à 18 h) en alternance.
final class PlanningCycleTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private let boss: UUID = UUID()

    private func shift(_ month: Int, _ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: makeDate(utc, 2026, month, day, from, 0), end: makeDate(utc, 2026, month, day, to, 0), placeID: shop, employerID: boss)
    }

    private var now: Date { return makeDate(utc, 2026, 11, 18, 12, 0) }
    private func monday(_ month: Int, _ day: Int) -> Date { return makeDate(utc, 2026, month, day, 0, 0) }
    private var none: HorRotation { return HorRotation(anchor: monday(11, 16), weeks: []) }

    /// A le 26 oct., B le 3 nov., A le 9, B le 17.
    private var alternating: [ShiftFact] {
        return [shift(10, 26, 9, 13), shift(11, 3, 14, 18), shift(11, 9, 9, 13), shift(11, 17, 14, 18)]
    }

    func testEmptyWeekTakesTheRightLetterWithPlaceAndEmployer() throws {
        let cycle: PlanningCycle = try XCTUnwrap(PlanningCycle.of(shifts: alternating, leaves: [], saved: none, now: now, calendar: utc))
        XCTAssertEqual(cycle.letter(monday(11, 16), calendar: utc), "B")
        XCTAssertEqual(cycle.letter(monday(11, 23), calendar: utc), "A")
        let items: [PlanningCycleItem] = cycle.items(weeks: [monday(11, 23)], shifts: alternating, leaves: [], blocks: [], now: now, calendar: utc)
        XCTAssertEqual(items, [PlanningCycleItem(start: makeDate(utc, 2026, 11, 23, 9, 0), end: makeDate(utc, 2026, 11, 23, 13, 0), activity: .work,
                                                 placeID: shop, employerID: boss)])
    }

    func testFourWeeksSkipTheOnesAlreadyPlanned() throws {
        let known: [ShiftFact] = alternating + [shift(12, 2, 10, 15)]
        let weeks: [Date] = PlanningCycle.emptyWeeks(from: monday(11, 23), shifts: known, now: now, calendar: utc)
        XCTAssertEqual(weeks, [monday(11, 23), monday(12, 7), monday(12, 14)])
        let cycle: PlanningCycle = try XCTUnwrap(PlanningCycle.of(shifts: known, leaves: [], saved: none, now: now, calendar: utc))
        let starts: [Date] = cycle.items(weeks: weeks, shifts: known, leaves: [], blocks: [], now: now, calendar: utc).map { $0.start }
        XCTAssertEqual(starts, [makeDate(utc, 2026, 11, 23, 9, 0), makeDate(utc, 2026, 12, 7, 9, 0), makeDate(utc, 2026, 12, 15, 14, 0)])
    }

    func testSameWeekEveryTimeHasNoLetter() throws {
        let same: [ShiftFact] = [shift(11, 2, 9, 13), shift(11, 9, 9, 13), shift(11, 16, 9, 13)]
        let cycle: PlanningCycle = try XCTUnwrap(PlanningCycle.of(shifts: same, leaves: [], saved: none, now: now, calendar: utc))
        XCTAssertNil(cycle.letter(monday(11, 23), calendar: utc))
        XCTAssertEqual(cycle.items(weeks: [monday(11, 23)], shifts: same, leaves: [], blocks: [], now: now, calendar: utc).count, 1)
    }

    func testIrregularWeeksProposeNothing() {
        let mixed: [ShiftFact] = [shift(10, 26, 9, 13), shift(11, 3, 14, 18), shift(11, 12, 7, 15), shift(11, 17, 11, 16)]
        XCTAssertNil(PlanningCycle.of(shifts: mixed, leaves: [], saved: none, now: now, calendar: utc))
    }

    func testChosenRotationWinsOverTheDetectedOne() throws {
        let slot: HorSlot = HorSlot(day: 4, startMinutes: 600, endMinutes: 900)
        let saved: HorRotation = HorRotation(anchor: monday(11, 16), weeks: [[slot]])
        let cycle: PlanningCycle = try XCTUnwrap(PlanningCycle.of(shifts: alternating, leaves: [], saved: saved, now: now, calendar: utc))
        let items: [PlanningCycleItem] = cycle.items(weeks: [monday(11, 23)], shifts: alternating, leaves: [], blocks: [], now: now, calendar: utc)
        XCTAssertEqual(items.map { $0.start }, [makeDate(utc, 2026, 11, 27, 10, 0)])
        XCTAssertNil(items.first?.placeID)
    }

    func testLeaveDaysStayFree() throws {
        let off: LeaveFact = LeaveFact(startDay: monday(11, 23), endDay: monday(11, 23), kind: "paid")
        let cycle: PlanningCycle = try XCTUnwrap(PlanningCycle.of(shifts: alternating, leaves: [], saved: none, now: now, calendar: utc))
        XCTAssertTrue(cycle.items(weeks: [monday(11, 23)], shifts: alternating, leaves: [off], blocks: [], now: now, calendar: utc).isEmpty)
    }
}
