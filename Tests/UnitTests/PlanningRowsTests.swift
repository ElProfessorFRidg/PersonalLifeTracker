import XCTest
@testable import PersonalLifeTracker

/// Mercredi 23 décembre 2026, 14:20 (UTC). Attendus calculés à la main.
final class PlanningRowsTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private var now: Date { return at(23, 14, 20) }

    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        return makeDate(utc, 2026, 12, day, hour, minute)
    }

    private func work(_ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: at(day, from), end: at(day, to), activity: .work)
    }

    private func lesson(_ day: Int, _ from: Int, _ to: Int) -> ClassSlot {
        return ClassSlot(subject: "Maths", start: at(day, from), end: at(day, to), placeUID: nil)
    }

    private func week(_ monday: Int, shifts: [ShiftFact], classes: [ClassSlot] = [], leaves: [LeaveFact] = [], sessions: [SessionFact] = [],
                      skipped: Set<String> = []) -> PlanningWeekSummary {
        var facts: AppFacts = AppFacts()
        facts.shifts = shifts
        facts.leaves = leaves
        facts.sessions = sessions
        return PlanningHorizon.weeks(from: at(monday), count: 1, facts: facts, classes: classes, visits: { _ in [] }, skipped: skipped,
                                     ignoredConflicts: [], now: now, calendar: utc)[0]
    }

    private func noel(_ day: Date) -> String? {
        return utc.isDate(day, inSameDayAs: at(25)) ? "Noël" : nil
    }

    /// Lundi de taf, Noël vide, dimanche de taf : trois lignes, et les deux jours de cours résumés à part.
    func testRowsOfAWorkWeek() {
        let summary: PlanningWeekSummary = week(21, shifts: [work(21, 17, 21), work(27, 8, 13)], classes: [lesson(22, 8, 12), lesson(24, 8, 10)])
        let rows: [PlanningRow] = PlanningRows.rows(summary, leaves: [], holiday: noel, calendar: utc)
        XCTAssertEqual(rows.map { $0.day }, [at(21, 17), at(25), at(27, 8)])
        XCTAssertEqual(rows[1], .holiday(at(25), "Noël"))
        let classes: (days: Int, minutes: Int) = PlanningRows.classDays(summary, shown: rows)
        XCTAssertEqual(classes.days, 2)
        XCTAssertEqual(classes.minutes, 360)
    }

    /// Deux créneaux le même jour : le jour s'écrit une fois.
    func testTheDayIsWrittenOnce() {
        let summary: PlanningWeekSummary = week(21, shifts: [work(21, 9, 12), work(21, 17, 21), work(22, 8, 13)])
        let rows: [PlanningRow] = PlanningRows.rows(summary, leaves: [], holiday: { _ in nil }, calendar: utc)
        XCTAssertEqual(PlanningRows.following(rows, calendar: utc), [rows[1].id])
    }

    /// Une leçon de conduite et un concert ont leur ligne, à leur jour, sans empêcher de remplir la semaine.
    func testPersonalLines() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [work(22, 9, 12)]
        let lessons: [DrivingLesson] = [DrivingLesson(start: at(22, 11)), DrivingLesson(start: at(23, 14)), DrivingLesson(start: at(30, 14))]
        let mine: [PlanningPersonal] = PlanningPersonal.list(driving: lessons, bigDays: [BigDay(name: "Concert", date: at(24, 20))], facts: facts, calendar: utc)
        XCTAssertEqual(mine.map { $0.isBlocked }, [true, false, false, false])
        let rows: [PlanningRow] = PlanningRows.rows(week(21, shifts: [work(22, 9, 12)]), leaves: [], personal: mine, holiday: noel, calendar: utc)
        XCTAssertEqual(rows.map { $0.day }, [at(22, 9), at(22, 11), at(23, 14), at(24), at(25)])
        XCTAssertTrue(PlanningRows.isWorkless(PlanningRows.rows(week(28, shifts: []), leaves: [], personal: mine, holiday: noel, calendar: utc)))
    }

    /// Sans taf, les cours sont la semaine : une ligne par jour, rien de résumé.
    func testRowsOfAClassOnlyWeek() {
        let summary: PlanningWeekSummary = week(28, shifts: [], classes: [lesson(28, 8, 12), lesson(29, 8, 10)])
        let rows: [PlanningRow] = PlanningRows.rows(summary, leaves: [], holiday: noel, calendar: utc)
        XCTAssertEqual(rows.map { $0.day }, [at(28, 8), at(29, 8)])
        XCTAssertEqual(PlanningRows.classDays(summary, shown: rows).days, 0)
    }

    /// Un férié, des cours ou un congé laissent la semaine à remplir. Un créneau de taf, même un jour d'absence, non.
    func testWeekWithoutWorkCanBeFilled() {
        func rows(_ monday: Int, shifts: [ShiftFact] = [], classes: [ClassSlot] = [], leaves: [LeaveFact] = []) -> [PlanningRow] {
            return PlanningRows.rows(week(monday, shifts: shifts, classes: classes, leaves: leaves), leaves: leaves, holiday: noel, calendar: utc)
        }
        let paid: LeaveFact = LeaveFact(startDay: at(29), endDay: at(29), kind: "paid")
        XCTAssertEqual(rows(21), [.holiday(at(25), "Noël")])
        XCTAssertTrue(PlanningRows.isWorkless(rows(21)))
        XCTAssertTrue(PlanningRows.isWorkless(rows(28, classes: [lesson(28, 8, 12)])))
        XCTAssertTrue(PlanningRows.isWorkless(rows(28, leaves: [paid])))
        XCTAssertTrue(PlanningRows.hasLeave(rows(28, leaves: [paid])))
        XCTAssertFalse(PlanningRows.isWorkless(rows(21, shifts: [work(26, 8, 13)])))
        XCTAssertFalse(PlanningRows.isWorkless(rows(28, shifts: [work(29, 8, 13)], leaves: [paid])))
    }

    /// Malade le 13 avec un créneau : la ligne du créneau le dit. Un congé sans créneau a sa propre ligne, bornée à la semaine.
    func testLeavesWithAndWithoutShift() {
        let sick: LeaveFact = LeaveFact(startDay: at(13), endDay: at(13), kind: "sick")
        let paid: LeaveFact = LeaveFact(startDay: at(4), endDay: at(9), kind: "paid")
        let shift: ShiftFact = work(13, 8, 13)
        let summary: PlanningWeekSummary = week(7, shifts: [shift], leaves: [sick, paid])
        let rows: [PlanningRow] = PlanningRows.rows(summary, leaves: [sick, paid], holiday: noel, calendar: utc)
        XCTAssertEqual(rows, [.leave(paid, first: at(7), last: at(9)), .away(PlanningAwayShift(shift: shift, leave: sick))])
        XCTAssertEqual(summary.workMinutes, 0)
    }

    /// Décembre 2026 commence un mardi et finit un jeudi : cinq semaines, du 30 novembre au 3 janvier.
    func testMonthWeeks() {
        let list: [Date] = PlanningRows.monthWeeks(of: now, calendar: utc)
        XCTAssertEqual(list, [makeDate(utc, 2026, 11, 30, 0, 0), at(7), at(14), at(21), at(28)])
        // Août 2026 commence un samedi : six semaines.
        XCTAssertEqual(PlanningRows.monthWeeks(of: makeDate(utc, 2026, 8, 15, 0, 0), calendar: utc).count, 6)
    }

    func testCellStates() {
        let done: SessionFact = SessionFact(start: at(21, 16, 52), end: at(21, 21, 8))
        let sick: LeaveFact = LeaveFact(startDay: at(26), endDay: at(26), kind: "sick")
        let summary: PlanningWeekSummary = week(21, shifts: [work(21, 17, 21), work(22, 8, 12), work(26, 14, 18), work(27, 8, 13)],
                                                classes: [lesson(24, 8, 10)], leaves: [sick], sessions: [done])
        let cells: [PlanningDayCell] = PlanningRows.cells(summary, month: now, isBreak: { [utc] in utc.component(.day, from: $0) >= 24 },
                                                          isHoliday: { self.noel($0) != nil }, now: now, calendar: utc)
        XCTAssertEqual(cells.map { $0.state }, [.done, .waiting, .empty, .empty, .empty, .away, .planned])
        // La case garde les heures du planning, pas 16:52.
        XCTAssertEqual(cells[0].hours, [DateInterval(start: at(21, 17), end: at(21, 21))])
        XCTAssertEqual(cells.map { $0.isToday }, [false, false, true, false, false, false, false])
        XCTAssertEqual(cells.map { $0.hasClass }, [false, false, false, true, false, false, false])
        XCTAssertEqual(cells.filter { $0.isBreak }.count, 4)
        XCTAssertTrue(cells[4].isHoliday)
    }

    /// Répondu « Autre raison » : le jour est barré, il n'attend plus rien.
    func testSkippedDayIsAway() {
        let shift: ShiftFact = work(22, 8, 12)
        let key: String = PlannedWorkDismissals.id(shift: shift.id, start: shift.start, end: shift.end)
        let summary: PlanningWeekSummary = week(21, shifts: [shift], skipped: [key])
        let cells: [PlanningDayCell] = PlanningRows.cells(summary, month: nil, isBreak: { _ in false }, isHoliday: { _ in false }, now: now, calendar: utc)
        XCTAssertEqual(cells[1].state, .away)
        XCTAssertFalse(cells[1].isOutside)
    }

    func testCellTexts() {
        let one: DateInterval = DateInterval(start: at(19, 14), end: at(19, 18))
        let two: DateInterval = DateInterval(start: at(19, 19, 30), end: at(19, 22, 5))
        XCTAssertEqual(PlanningRows.cellLines([], calendar: utc), [])
        XCTAssertEqual(PlanningRows.cellLines([one], calendar: utc), ["14:00", "18:00"])
        // Deux heures avec minutes ne tiennent pas dans une case : le premier créneau, puis le nombre d'autres.
        XCTAssertEqual(PlanningRows.cellLines([one, two], calendar: utc), ["14-18", "+1"])
        XCTAssertEqual(PlanningRows.cellLines([two, one], calendar: utc), ["19:30", "+1"])
        XCTAssertEqual(PlanningRows.cellLines([one, one], calendar: utc), ["14-18", "14-18"])
        XCTAssertEqual(PlanningRows.cellLines([one, two, two], calendar: utc), ["14-18", "+2"])
        var cell: PlanningDayCell = PlanningDayCell(day: at(19))
        cell.state = .waiting
        cell.hours = [one]
        cell.isBreak = true
        XCTAssertEqual(PlanningRows.spoken(cell, calendar: utc), "Samedi 19 décembre, taf 14:00 à 18:00, à confirmer, vacances")
    }

    func testCountdown() {
        XCTAssertEqual(PlanningRows.countdown(to: at(27, 8), now: now, calendar: utc), "dans 4 jours")
        XCTAssertEqual(PlanningRows.countdown(to: at(24, 6), now: now, calendar: utc), "demain")
        XCTAssertEqual(PlanningRows.countdown(to: at(23, 15), now: now, calendar: utc), "dans 40 min")
        XCTAssertEqual(PlanningRows.countdown(to: at(23, 17), now: now, calendar: utc), "dans 2 h 40")
    }
}
