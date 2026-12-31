import XCTest
@testable import PersonalLifeTracker

/// Un planning passé que tu ajoutes compte comme fait, et ses heures le suivent.
final class PastPlanningRulesTests: XCTestCase {
    private typealias Rules = PastPlanningRules
    private let now: Date = nov17(12, 0)

    private func shift(_ start: Date, _ end: Date, created: Date? = nil, activity: ActivityType = .work, source: String = "manual", id: UUID = UUID()) -> ShiftFact {
        return ShiftFact(id: id, start: start, end: end, activity: activity, source: source, createdAt: created ?? now)
    }

    private func run(_ shifts: [ShiftFact], sessions: [Rules.Known] = [], records: [UUID: Rules.Record] = [:], leaves: [LeaveFact] = [],
                     refused: Set<String> = [], drops: Bool = false) -> Rules.Change {
        return Rules.change(shifts: shifts, sessions: sessions, records: records, leaves: leaves, refused: refused, dropsOrphans: drops,
                            now: now, calendar: TestCalendar.utc)
    }

    /// La session telle qu'elle est en base après `change`.
    private func stored(_ change: Rules.Change, untouched: Bool = true) -> [Rules.Known] {
        return change.added.map { Rules.Known(id: $0.session, start: $0.start, end: $0.end, isUntouched: untouched) }
    }

    func testPastShiftAddedAfterwardsCountsOnce() throws {
        let past: ShiftFact = shift(nov16(7, 0), nov16(11, 0))
        let first: Rules.Change = run([past])
        let added: Rules.Update = try XCTUnwrap(first.added.first)
        XCTAssertEqual(first.added.count, 1)
        XCTAssertEqual(added.shift, past.id)
        XCTAssertEqual(DateInterval(start: added.start, end: added.end), DateInterval(start: nov16(7, 0), end: nov16(11, 0)))
        XCTAssertEqual(run([past], sessions: stored(first), records: first.records), Rules.Change(records: first.records))
    }

    func testPlannedInAdvanceOrStillToComeIsNeverCountedAlone() {
        let before: Date = nov16(6, 0)
        let known: ShiftFact = shift(nov16(7, 0), nov16(11, 0), created: before)
        let running: ShiftFact = shift(nov17(9, 0), nov17(13, 0))
        let coming: ShiftFact = shift(nov17(14, 0), nov17(18, 0))
        XCTAssertEqual(run([known, running, coming]), Rules.Change())
    }

    func testLeaveRefusalAndImportedTimetableAreNotPresence() {
        let past: ShiftFact = shift(nov16(7, 0), nov16(11, 0))
        XCTAssertTrue(run([past], leaves: [LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0))]).added.isEmpty)
        let no: String = PlannedWorkDismissals.id(shift: past.id, start: past.start, end: past.end)
        XCTAssertTrue(run([past], refused: [no]).added.isEmpty)
        XCTAssertTrue(run([shift(nov16(8, 0), nov16(12, 0), activity: .education, source: "timetable")]).added.isEmpty)
        XCTAssertEqual(run([shift(nov16(8, 0), nov16(12, 0), activity: .education)]).added.first?.activity, .education)
    }

    func testAnExistingSessionIsNeverDoubled() {
        let past: ShiftFact = shift(nov16(7, 0), nov16(11, 0))
        let seen: Rules.Known = Rules.Known(id: UUID(), start: nov16(7, 4), end: nov16(11, 2), isUntouched: false)
        let change: Rules.Change = run([past], sessions: [seen])
        XCTAssertTrue(change.added.isEmpty)
        XCTAssertNil(change.records[past.id]?.session)
        // Deux créneaux qui se recouvrent : un seul compte.
        XCTAssertEqual(run([past, shift(nov16(9, 0), nov16(12, 0))]).added.count, 1)
    }

    func testEditedShiftMovesItsHours() throws {
        let id: UUID = UUID()
        let first: Rules.Change = run([shift(nov16(7, 0), nov16(11, 0), id: id)])
        let moved: Rules.Change = run([shift(nov16(8, 0), nov16(12, 0), id: id)], sessions: stored(first), records: first.records)
        XCTAssertTrue(moved.added.isEmpty)
        XCTAssertEqual(moved.moved.first?.session, first.added.first?.session)
        XCTAssertEqual(moved.moved.first?.start, nov16(8, 0))
        // Repoussé à plus tard : ce n'est plus fait.
        let later: Rules.Change = run([shift(nov17(14, 0), nov17(18, 0), id: id)], sessions: stored(first), records: first.records)
        XCTAssertEqual(later.removed, first.added.map { $0.session })
        XCTAssertNil(later.records[id])
    }

    func testSessionYouTouchedIsLeftAlone() {
        let id: UUID = UUID()
        let first: Rules.Change = run([shift(nov16(7, 0), nov16(11, 0), id: id)])
        let edited: Rules.Change = run([shift(nov16(8, 0), nov16(12, 0), id: id)], sessions: stored(first, untouched: false), records: first.records)
        XCTAssertTrue(edited.moved.isEmpty && edited.removed.isEmpty && edited.added.isEmpty)
        let gone: Rules.Change = run([], sessions: stored(first, untouched: false), records: first.records, drops: true)
        XCTAssertTrue(gone.removed.isEmpty)
    }

    func testDeletedSessionDoesNotComeBack() {
        let past: ShiftFact = shift(nov16(7, 0), nov16(11, 0))
        let first: Rules.Change = run([past])
        XCTAssertEqual(run([past], sessions: [], records: first.records), Rules.Change(records: first.records))
    }

    func testDeletingTheShiftTakesItsHoursOnlyWhenAsked() {
        let past: ShiftFact = shift(nov16(7, 0), nov16(11, 0))
        let first: Rules.Change = run([past])
        XCTAssertEqual(run([], sessions: stored(first), records: first.records, drops: true).removed, first.added.map { $0.session })
        // Balayage ordinaire (restauration, base vidée) : aucune session n'est supprimée.
        let swept: Rules.Change = run([], sessions: stored(first), records: first.records)
        XCTAssertTrue(swept.removed.isEmpty)
        XCTAssertTrue(swept.records.isEmpty)
    }

    func testReplacedShiftGivesItsPlaceToTheNewOne() {
        let old: ShiftFact = shift(nov16(7, 0), nov16(11, 0))
        let first: Rules.Change = run([old])
        let new: ShiftFact = shift(nov16(7, 0), nov16(12, 0))
        let change: Rules.Change = run([new], sessions: stored(first), records: first.records, drops: true)
        XCTAssertEqual(change.removed, first.added.map { $0.session })
        XCTAssertEqual(change.added.map { $0.end }, [nov16(12, 0)])
    }

    func testLeaveAddedLaterRemovesThenRestores() {
        let past: ShiftFact = shift(nov16(7, 0), nov16(11, 0))
        let first: Rules.Change = run([past])
        let away: [LeaveFact] = [LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0))]
        let off: Rules.Change = run([past], sessions: stored(first), records: first.records, leaves: away)
        XCTAssertEqual(off.removed.count, 1)
        XCTAssertEqual(run([past], records: off.records).added.count, 1)
    }
}
