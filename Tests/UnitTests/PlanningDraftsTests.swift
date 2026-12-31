import XCTest
@testable import PersonalLifeTracker

/// Mercredi 18 novembre 2026, 12:00 (UTC). Attendus calculés à la main.
final class PlanningDraftsTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private let bakery: UUID = UUID()
    private var now: Date { return at(18, 12) }

    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        return makeDate(utc, 2026, 11, day, hour, minute)
    }

    private func work(_ day: Int, _ from: Int, _ to: Int, place: UUID? = nil) -> ShiftFact {
        return ShiftFact(start: at(day, from), end: at(day, to), activity: .work, placeID: place)
    }

    /// Samedis de 14 à 18 h à l'épicerie, dimanches de 7 à 12 h à la boulangerie.
    private var past: [ShiftFact] {
        return [work(7, 14, 18, place: shop), work(14, 14, 18, place: shop), work(8, 7, 12, place: bakery), work(15, 7, 12, place: bakery)]
    }

    private func make(_ day: Int, drafts: [PlanningDraft] = [], shifts: [ShiftFact]? = nil) -> PlanningDraft {
        return PlanningDrafts.make(on: at(day), drafts: drafts, shifts: shifts ?? past, defaultPlace: shop, now: now, calendar: utc)
    }

    /// Chaque jour prend ses heures et son lieu.
    func testEachDayGetsItsOwnHoursAndPlace() {
        let saturday: PlanningDraft = make(21)
        XCTAssertEqual(saturday.interval, DateInterval(start: at(21, 14), end: at(21, 18)))
        XCTAssertEqual(saturday.placeID, shop)
        let sunday: PlanningDraft = make(22, drafts: [saturday])
        XCTAssertEqual(sunday.interval, DateInterval(start: at(22, 7), end: at(22, 12)))
        XCTAssertEqual(sunday.placeID, bakery)
    }

    /// Un mardi jamais travaillé reprend le jour d'avant. Des heures réglées à la main suivent partout.
    func testUnknownDayAndEditedHours() {
        let saturday: PlanningDraft = make(21)
        XCTAssertEqual(make(24, drafts: [saturday]).interval, DateInterval(start: at(24, 14), end: at(24, 18)))
        var edited: PlanningDraft = saturday
        edited.start = at(21, 9, 30)
        edited.end = at(21, 12)
        edited.isEdited = true
        let sunday: PlanningDraft = make(22, drafts: [edited])
        XCTAssertEqual(sunday.interval, DateInterval(start: at(22, 9, 30), end: at(22, 12)))
        XCTAssertTrue(sunday.isEdited)
    }

    /// Samedi 21 déjà pris de 14 à 18 h : l'autre horaire connu, 7 à 12 h.
    func testTakenHoursAreSkipped() {
        let draft: PlanningDraft = make(21, shifts: past + [work(21, 14, 18)])
        XCTAssertEqual(draft.interval, DateInterval(start: at(21, 7), end: at(21, 12)))
    }

    /// Rien de connu : 9 h à 13 h, au lieu par défaut.
    func testNoHistory() {
        let draft: PlanningDraft = make(21, shifts: [])
        XCTAssertEqual(draft.interval, DateInterval(start: at(21, 9), end: at(21, 13)))
        XCTAssertEqual(draft.placeID, shop)
        XCTAssertEqual(draft.minutes, 240)
    }

    func testOthersLeaveOutTheChosenHours() {
        let saturday: PlanningDraft = make(21)
        let list: [PlanningHabitHours] = PlanningDrafts.others(for: saturday, drafts: [saturday], shifts: past, now: now, calendar: utc)
        XCTAssertEqual(list.map { $0.startMinutes }, [7 * 60])
    }

    func testProblems() {
        let draft: PlanningDraft = PlanningDraft(start: at(21, 14), end: at(21, 18))
        XCTAssertNil(PlanningDrafts.problem(draft, drafts: [draft], shifts: past, calendar: utc))
        XCTAssertEqual(PlanningDrafts.problem(draft, drafts: [draft], shifts: [work(21, 17, 21)], calendar: utc), "Déjà taf de 17:00 à 21:00")
        let night: PlanningDraft = PlanningDraft(start: at(20, 22), end: at(21, 15))
        XCTAssertEqual(PlanningDrafts.problem(draft, drafts: [night, draft], shifts: [], calendar: utc), "En double avec 22:00 à 15:00")
        // Un cours n'empêche rien.
        let lesson: ShiftFact = ShiftFact(start: at(21, 15), end: at(21, 16), activity: .education)
        XCTAssertNil(PlanningDrafts.problem(draft, drafts: [draft], shifts: [lesson], calendar: utc))
    }

    func testWarnings() {
        let draft: PlanningDraft = PlanningDraft(start: at(21, 14), end: at(21, 18))
        let lesson: PlanningWeekLine = PlanningWeekLine(id: "c", activity: .education, start: at(21, 13), end: at(21, 16), state: .plain, minutes: 180)
        XCTAssertEqual(PlanningDrafts.warning(draft, lines: [lesson], leaves: [], calendar: utc), "Cours de 13:00 à 16:00")
        let leave: LeaveFact = LeaveFact(startDay: at(21), endDay: at(21), kind: "paid")
        XCTAssertEqual(PlanningDrafts.warning(draft, lines: [lesson], leaves: [leave], calendar: utc), "En congé ce jour-là")
        XCTAssertNil(PlanningDrafts.warning(draft, lines: [], leaves: [], calendar: utc))
    }
}
