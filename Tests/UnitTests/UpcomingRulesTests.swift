import XCTest
@testable import PersonalLifeTracker

/// « Les 7 prochains jours ». Jeudi 24 décembre 2026, valeurs attendues lues sur un calendrier.
final class UpcomingRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private let noelBreak: SchoolBreak = SchoolBreak(id: "n", name: "Vacances de Noël", zone: "all", startDay: "2026-12-19", endDay: "2027-01-03")

    private func input(_ now: Date? = nil) -> UpcomingInput {
        return UpcomingInput(now: now ?? makeDate(cal, 2026, 12, 24, 17, 44), calendar: cal)
    }

    private func taf(_ month: Int, _ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: makeDate(cal, 2026, month, day, from, 0), end: makeDate(cal, 2026, month, day, to, 0))
    }

    // MARK: Bande

    func testStripShowsSevenDaysWithHoursAndTheHoliday() {
        var i: UpcomingInput = input()
        i.planned = [taf(12, 27, 8, 13), taf(12, 28, 8, 12), taf(12, 28, 14, 18), taf(12, 31, 9, 12)]
        let days: [UpcomingDay] = UpcomingRules.days(i)
        XCTAssertEqual(days.map { cal.component(.day, from: $0.day) }, [24, 25, 26, 27, 28, 29, 30])
        XCTAssertEqual(days.map { $0.workMinutes }, [0, 0, 0, 300, 480, 0, 0])
        XCTAssertEqual(days.map { $0.holiday }, [nil, "Noël", nil, nil, nil, nil, nil])
        XCTAssertEqual(UpcomingRules.spoken(days[1], calendar: cal), "Vendredi 25 décembre, Noël, férié, rien de prévu")
        XCTAssertEqual(UpcomingRules.spoken(days[3], calendar: cal), "Dimanche 27 décembre, 5 h de taf")
    }

    /// Un créneau posé sur un congé ne compte pas, comme dans Planning.
    func testLeaveHidesTheShiftOfThatDay() {
        var i: UpcomingInput = input()
        i.planned = [taf(12, 27, 8, 13)]
        i.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 12, 26, 0, 0), endDay: makeDate(cal, 2026, 12, 27, 0, 0))]
        let days: [UpcomingDay] = UpcomingRules.days(i)
        XCTAssertEqual(days[3].workMinutes, 0)
        XCTAssertEqual(days.map { $0.isLeave }, [false, false, true, true, false, false, false])
    }

    func testTodayCountsHoursDoneWithoutPlanning() {
        var i: UpcomingInput = input()
        i.doneWork = 200
        XCTAssertEqual(UpcomingRules.days(i)[0].workMinutes, 200)
        i.planned = [taf(12, 24, 8, 13)]
        XCTAssertEqual(UpcomingRules.days(i)[0].workMinutes, 300)
    }

    // MARK: Dates

    func testChristmasEveListsBothHolidaysAndTheEndOfTheBreak() {
        var i: UpcomingInput = input()
        i.breaks = [noelBreak]
        let events: [UpcomingEvent] = UpcomingRules.events(i)
        XCTAssertEqual(events.map { $0.title }, ["Noël, férié", "Jour de l'an, férié", "Vacances de Noël"])
        XCTAssertEqual(events.map { $0.when }, ["Demain", "Ven. 1er janv.", "Jusqu'au 3 janv."])
        XCTAssertEqual(events.map { $0.detail }, [nil, nil, nil])
    }

    func testHolidaySaysWhenYouWork() {
        var i: UpcomingInput = input()
        i.planned = [taf(12, 25, 8, 13)]
        XCTAssertEqual(UpcomingRules.events(i).first?.detail, "Taf 08:00 à 13:00")
        i.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 12, 25, 0, 0), endDay: makeDate(cal, 2026, 12, 25, 0, 0))]
        XCTAssertNil(UpcomingRules.events(i).first(where: { $0.kind == .holiday })?.detail)
    }

    /// Deux mois de vacances : la ligne n'apparaît qu'à l'approche du début, puis de la reprise.
    func testLongBreakIsOnlyListedNearItsStartAndItsEnd() {
        let summer: SchoolBreak = SchoolBreak(id: "e", name: "Vacances d'été", zone: "all", startDay: "2027-07-03", endDay: "2027-09-01")
        func listed(_ month: Int, _ day: Int) -> [String] {
            var i: UpcomingInput = input(makeDate(cal, 2027, month, day, 12, 0))
            i.breaks = [summer]
            return UpcomingRules.events(i).filter { $0.kind == .schoolBreak }.map { $0.when }
        }
        XCTAssertEqual(listed(6, 20), [])
        XCTAssertEqual(listed(7, 1), ["Samedi"])
        XCTAssertEqual(listed(7, 25), [])
        XCTAssertEqual(listed(8, 25), ["Jusqu'au 1er sept."])
        XCTAssertEqual(listed(9, 1), ["Dernier jour"])
        XCTAssertEqual(listed(9, 2), [])
    }

    func testPaydayContractEndAndExamsWaitForTheirTime() {
        var i: UpcomingInput = input(nov16(10, 0))
        i.payday = makeDate(cal, 2026, 11, 20, 0, 0)
        i.contractEnd = makeDate(cal, 2026, 12, 10, 0, 0)
        i.exams = ExamPeriod(title: " ", startDay: makeDate(cal, 2026, 11, 23, 0, 0), endDay: makeDate(cal, 2026, 11, 27, 0, 0))
        let events: [UpcomingEvent] = UpcomingRules.events(i)
        XCTAssertEqual(events.map { $0.title }, ["Jour de paie", "Examens", "Fin de contrat"])
        XCTAssertEqual(events.map { $0.when }, ["Vendredi", "Lun. 23 nov.", "Jeu. 10 déc."])
        XCTAssertEqual(events[1].detail, "Jusqu'au 27 nov.")
        i.payday = makeDate(cal, 2026, 11, 24, 0, 0)
        i.contractEnd = makeDate(cal, 2026, 12, 17, 0, 0)
        i.exams = nil
        XCTAssertEqual(UpcomingRules.events(i), [])
    }

    func testClockChangeSaysWhichWayItGoes() {
        let paris: Calendar = TestCalendar.paris
        func change(_ year: Int, _ month: Int, _ day: Int) -> UpcomingEvent? {
            return UpcomingRules.events(UpcomingInput(now: makeDate(paris, year, month, day, 12, 0), calendar: paris)).first(where: { $0.kind == .clock })
        }
        XCTAssertEqual(change(2027, 3, 25)?.detail, "Une heure de sommeil en moins")
        XCTAssertEqual(change(2027, 3, 25)?.when, "Dimanche")
        XCTAssertEqual(change(2026, 10, 24)?.detail, "Une heure de sommeil en plus")
        XCTAssertEqual(change(2026, 10, 24)?.when, "Demain")
        XCTAssertNil(change(2026, 10, 17))
        XCTAssertNil(change(2026, 12, 24))
    }

    func testNothingKnownGivesNoEvent() {
        XCTAssertEqual(UpcomingRules.events(input(nov16(10, 0))), [])
        XCTAssertTrue(UpcomingRules.days(input(nov16(10, 0))).allSatisfy { $0.isEmpty })
    }

    // MARK: Fête

    func testSnowAtChristmasConfettiOnNewYear() {
        XCTAssertEqual(Fete.of(makeDate(cal, 2026, 12, 24, 9, 0), calendar: cal), .snow)
        XCTAssertEqual(Fete.of(makeDate(cal, 2026, 12, 25, 23, 59), calendar: cal), .snow)
        XCTAssertEqual(Fete.of(makeDate(cal, 2027, 1, 1, 0, 0), calendar: cal), .confetti)
        XCTAssertNil(Fete.of(makeDate(cal, 2026, 12, 26, 0, 0), calendar: cal))
        XCTAssertEqual(Fete.of(makeDate(cal, 2027, 2, 14, 12, 0), calendar: cal), .hearts)
        XCTAssertEqual(Fete.of(makeDate(cal, 2027, 3, 28, 12, 0), calendar: cal), .eggs)
        XCTAssertEqual(Fete.of(makeDate(cal, 2027, 5, 1, 12, 0), calendar: cal), .petals)
        XCTAssertEqual(Fete.of(makeDate(cal, 2027, 7, 14, 12, 0), calendar: cal), .fireworks)
        XCTAssertEqual(Fete.of(makeDate(cal, 2027, 10, 31, 12, 0), calendar: cal), .bats)
        // Un 11 novembre se respecte, sans rien qui tombe.
        XCTAssertNil(Fete.of(makeDate(cal, 2027, 11, 11, 12, 0), calendar: cal))
    }

    func testMidnightOfNewYearsEve() {
        let paris: Calendar = TestCalendar.paris
        XCTAssertEqual(Fete.midnight(after: makeDate(paris, 2026, 12, 31, 23, 40), calendar: paris), makeDate(paris, 2027, 1, 1, 0, 0))
        XCTAssertNil(Fete.midnight(after: makeDate(paris, 2027, 1, 1, 0, 1), calendar: paris))
        XCTAssertNil(Fete.midnight(after: makeDate(paris, 2026, 12, 30, 23, 40), calendar: paris))
    }
}
