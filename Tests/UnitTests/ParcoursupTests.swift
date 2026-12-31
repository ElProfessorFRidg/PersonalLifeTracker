import XCTest
@testable import PersonalLifeTracker

final class ParcoursupTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 10) -> Date { return makeDate(TestCalendar.utc, y, m, d, h, 0) }

    private func data(_ states: ParcoursupData.State...) -> ParcoursupData {
        return ParcoursupData(wishes: states.enumerated().map { ParcoursupData.Wish(name: "BUT \($0.offset + 1)", state: $0.element) })
    }

    func testNextStepCountsDays() throws {
        let step: ParcoursupStep = try XCTUnwrap(Parcoursup.next(now: at(2026, 12, 25), calendar: cal))
        XCTAssertEqual(step.id, "open")
        XCTAssertEqual(Parcoursup.days(to: step, now: at(2026, 12, 25), calendar: cal), 24)
        // Le dernier jour compte jusqu'à 23 h 59.
        XCTAssertEqual(Parcoursup.next(now: at(2027, 3, 11, 22), calendar: cal)?.id, "wishes")
        XCTAssertEqual(Parcoursup.next(now: at(2027, 3, 12, 1), calendar: cal)?.id, "confirm")
        XCTAssertNil(Parcoursup.next(now: at(2027, 7, 11), calendar: cal))
    }

    func testStepsAreInOrderAndProgressFollowsTime() {
        let steps: [ParcoursupStep] = Parcoursup.steps(calendar: cal)
        XCTAssertEqual(steps.count, 9)
        XCTAssertEqual(steps.map { $0.date }, steps.map { $0.date }.sorted())
        // Du 17 décembre au 18 janvier : 32 jours. Le 2 janvier, la moitié.
        let progress: [Double] = Parcoursup.progress(steps, now: at(2027, 1, 2, 0))
        XCTAssertEqual(progress[0], 0.5, accuracy: 0.001)
        XCTAssertEqual(progress[1], 0)
        XCTAssertEqual(Parcoursup.progress(steps, now: at(2027, 2, 1))[0], 1)
    }

    func testRemindersStopOnceConfirmed() {
        let now: Date = at(2027, 3, 20)
        let open: [ModuleReminder] = Parcoursup.reminders(data: data(.draft, .confirmed), now: now, calendar: cal)
        XCTAssertEqual(open.prefix(3).map { $0.date }, [at(2027, 3, 25, 18), at(2027, 3, 31, 18), at(2027, 4, 1, 12)])
        XCTAssertEqual(open.first?.title, "Parcoursup : dans 7 jours")
        XCTAssertEqual(open.first?.body, "Dernier jour pour confirmer. À confirmer : BUT 1.")
        let done: [ModuleReminder] = Parcoursup.reminders(data: data(.confirmed, .confirmed), now: now, calendar: cal)
        XCTAssertEqual(done.map { $0.key }, ["answers-0", "rank-3", "rank-1", "rank-0", "results-0"])
    }

    func testNudgeOnlyWhenItMatters() {
        XCTAssertNil(Parcoursup.nudge(data: data(), now: at(2026, 12, 25), calendar: cal))
        XCTAssertEqual(Parcoursup.nudge(data: data(), now: at(2027, 1, 17), calendar: cal)?.message, "Demain. Tu peux créer ton dossier et faire tes vœux.")
        XCTAssertEqual(Parcoursup.nudge(data: data(.draft), now: at(2027, 3, 10), calendar: cal)?.priority, 90)
        XCTAssertNil(Parcoursup.nudge(data: data(.confirmed), now: at(2027, 3, 30), calendar: cal))
    }

    func testStatesFollowTheSeason() {
        XCTAssertEqual(Parcoursup.states(now: at(2027, 2, 1), calendar: cal), [.draft, .confirmed])
        XCTAssertEqual(Parcoursup.states(now: at(2027, 6, 1), calendar: cal), [.waiting, .yes, .no])
    }
}
