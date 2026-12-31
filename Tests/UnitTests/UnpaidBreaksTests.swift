import XCTest
@testable import PersonalLifeTracker

/// Une pause non payée sort des mêmes totaux partout : session, jour, stats, paie, relevé.
final class UnpaidBreaksTests: XCTestCase {

    private var calendar: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? TimeZone.current
        return c
    }

    private func at(_ hour: Int, _ minute: Int, _ second: Int = 0, day: Int = 16) -> Date {
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute, second: second))
            ?? Date(timeIntervalSince1970: 0)
    }

    private var lunch: [BreakInterval] { return [BreakInterval(start: at(12, 0), end: at(12, 30, 40))] }

    func testWorkedIntervalsSkipTheBreakAndRoundItToTheMinute() {
        let parts: [DateInterval] = BreaksRules.workedIntervals(lunch, from: at(9, 0), to: at(17, 0), now: at(20, 0))
        XCTAssertEqual(parts, [DateInterval(start: at(9, 0), end: at(12, 0)), DateInterval(start: at(12, 30), end: at(17, 0))])
        XCTAssertEqual(BreaksRules.unpaidSeconds(lunch, from: at(9, 0), to: at(17, 0), now: at(20, 0)), 1800)
    }

    func testBreakOutsideOrCoveringTheWindow() {
        XCTAssertEqual(BreaksRules.unpaidSeconds(lunch, from: at(13, 0), to: at(17, 0), now: at(20, 0)), 0)
        XCTAssertTrue(BreaksRules.workedIntervals(lunch, from: at(12, 5), to: at(12, 20), now: at(20, 0)).isEmpty)
        XCTAssertTrue(BreaksRules.workedIntervals(lunch, from: at(12, 0), to: at(9, 0), now: at(20, 0)).isEmpty)
    }

    func testEveryTotalAgrees() {
        // 8:58 à 17:04, heures pleines : 9 h à 17 h, moins 30 min = 7 h 30.
        let now: Date = at(20, 0)
        let expected: Int = 7 * 3600 + 1800
        let session = SessionDurations.worked(base: .fullHours, start: at(8, 58), end: at(17, 4), chosenStart: nil, chosenEnd: nil,
                                              unpaid: lunch, now: now, calendar: calendar)
        XCTAssertEqual(session.seconds, expected)

        let fact: SessionFact = SessionFact(start: at(8, 58), end: at(17, 4), unpaid: lunch)
        XCTAssertEqual(fact.countedMinutes(base: .fullHours, now: now, calendar: calendar), expected / 60)

        let day: ActivityDayTotal = DaySummary.total(
            activity: .work, day: at(0, 0),
            inputs: [DaySessionInput(start: at(8, 58), end: at(17, 4), activity: .work, unpaid: lunch)],
            base: .fullHours, now: now, calendar: calendar)
        XCTAssertEqual(day.seconds, expected)
        XCTAssertEqual(day.exactSeconds, 8 * 3600 + 360 - 1800)

        let pay: [PayInterval] = PayRules.retainedIntervals(
            sessions: [PaySessionInput(start: at(8, 58), end: at(17, 4), unpaid: lunch)],
            base: .fullHours, now: now, calendar: calendar)
        XCTAssertEqual(pay.count, 2)
        XCTAssertEqual(pay.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start)) }, expected)
    }

    func testRunningBreakGrowsWithTheClock() {
        let running: [BreakInterval] = [BreakInterval(start: at(12, 0), end: nil)]
        func worked(_ now: Date) -> Int {
            return SessionDurations.worked(base: .fullHours, start: at(9, 0), end: nil, chosenStart: nil, chosenEnd: nil,
                                           unpaid: running, now: now, calendar: calendar).seconds
        }
        XCTAssertEqual(worked(at(12, 10)), 3 * 3600)
        XCTAssertEqual(worked(at(12, 40)), 3 * 3600)
    }

    func testNightSessionTakesTheBreakOnItsOwnDay() {
        let pause: [BreakInterval] = [BreakInterval(start: at(1, 0, day: 17), end: at(1, 20, day: 17))]
        let input: DaySessionInput = DaySessionInput(start: at(22, 0), end: at(2, 0, day: 17), activity: .work, unpaid: pause)
        func seconds(_ day: Int) -> Int {
            return DaySummary.total(activity: .work, day: at(0, 0, day: day), inputs: [input], base: .exact,
                                    now: at(20, 0, day: 17), calendar: calendar).seconds
        }
        XCTAssertEqual(seconds(16), 2 * 3600)
        XCTAssertEqual(seconds(17), 2 * 3600 - 1200)
    }
}
