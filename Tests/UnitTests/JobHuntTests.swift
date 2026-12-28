import XCTest
@testable import PersonalLifeTracker

final class JobHuntTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ m: Int, _ d: Int, _ h: Int = 10) -> Date { return makeDate(TestCalendar.utc, 2027, m, d, h, 0) }

    private func sent(_ name: String, _ date: Date, again: Date? = nil, interview: Date? = nil, state: JobHuntData.State = .sent) -> JobHuntData.Application {
        return JobHuntData.Application(id: name, name: name, sent: date, followedUp: again, interview: interview, state: state)
    }

    func testAFollowUpIsDueAfterAWeekAndOnlyOnce() {
        let one: JobHuntData.Application = sent("A", at(1, 4, 22))
        XCTAssertFalse(JobHunt.isDue(one, now: at(1, 10), calendar: cal))
        XCTAssertTrue(JobHunt.isDue(one, now: at(1, 11, 1), calendar: cal))
        XCTAssertFalse(JobHunt.isDue(sent("A", at(1, 4), again: at(1, 11)), now: at(1, 30), calendar: cal))
        XCTAssertFalse(JobHunt.isDue(sent("A", at(1, 4), state: .no), now: at(1, 30), calendar: cal))
    }

    func testWhatMattersComesFirst() {
        let data: JobHuntData = JobHuntData(applications: [
            sent("refus", at(1, 1), state: .no), sent("récente", at(1, 9)), sent("vieille", at(1, 2)), sent("très vieille", at(1, 1)),
            sent("tard", at(1, 5), interview: at(1, 20), state: .interview), sent("tôt", at(1, 5), interview: at(1, 12), state: .interview),
            sent("oui", at(1, 3), state: .yes)
        ])
        XCTAssertEqual(JobHunt.ordered(data, now: at(1, 10), calendar: cal).map { $0.name }, ["oui", "tôt", "tard", "très vieille", "vieille", "récente", "refus"])
    }

    func testStatusSaysWhen() {
        XCTAssertEqual(JobHunt.status(sent("A", at(1, 10)), now: at(1, 10, 18), calendar: cal), "Envoyée aujourd'hui")
        XCTAssertEqual(JobHunt.status(sent("A", at(1, 1), again: at(1, 9)), now: at(1, 10), calendar: cal), "Relancée hier")
        XCTAssertEqual(JobHunt.status(sent("A", at(1, 1), interview: at(1, 11, 14), state: .interview), now: at(1, 10), calendar: cal), "Demain à 14:00")
        XCTAssertEqual(JobHunt.status(sent("A", at(1, 1), interview: at(1, 8, 14), state: .interview), now: at(1, 10), calendar: cal), "Passé il y a 2 jours")
    }

    func testThePlaneOnlyMovesForward() {
        let now: Date = at(1, 10)
        let steps: [Double] = [sent("a", now), sent("b", at(1, 6)), sent("c", at(1, 1)), sent("d", at(1, 1), again: now), sent("e", now, state: .interview), sent("f", now, state: .yes)]
            .map { JobHunt.progress($0, now: now, calendar: cal) }
        XCTAssertEqual(steps, steps.sorted())
        XCTAssertEqual(Set(steps).count, steps.count)
        XCTAssertEqual(steps.last, 1)
    }

    /// Personne ne relance un magasin un dimanche.
    func testAFollowUpSkipsSunday() {
        let data: JobHuntData = JobHuntData(applications: [sent("Cinéma", at(1, 10))])
        XCTAssertEqual(JobHunt.reminders(data, now: at(1, 11), calendar: cal).map { $0.date }, [at(1, 18, 11)])
    }

    func testRemindersFollowTheState() {
        let data: JobHuntData = JobHuntData(applications: [sent("Cinéma", at(1, 9)), sent("Quai", at(1, 5), interview: at(1, 12, 14), state: .interview),
                                                          sent("Refus", at(1, 9), state: .no), sent("Relancée", at(1, 9), again: at(1, 10))])
        let list: [ModuleReminder] = JobHunt.reminders(data, now: at(1, 10), calendar: cal)
        XCTAssertEqual(list.map { $0.date }, [at(1, 11, 18), at(1, 12, 12), at(1, 16, 11)])
        XCTAssertEqual(list.map { $0.title }, ["Entretien demain à 14:00", "Entretien à 14:00", "Relance Cinéma"])
    }

    func testTheInterviewComesBeforeTheFollowUp() {
        let late: JobHuntData.Application = sent("Cinéma", at(1, 1))
        let soon: JobHuntData.Application = sent("Quai", at(1, 5), interview: at(1, 11, 14), state: .interview)
        XCTAssertEqual(JobHunt.nudge(JobHuntData(applications: [late, soon]), now: at(1, 10), calendar: cal)?.title, "Entretien, Quai")
        XCTAssertEqual(JobHunt.nudge(JobHuntData(applications: [late]), now: at(1, 10), calendar: cal)?.message, "Sans réponse depuis 9 jours")
        XCTAssertEqual(JobHunt.nudge(JobHuntData(applications: [late, sent("B", at(1, 2))]), now: at(1, 10), calendar: cal)?.title, "2 candidatures à relancer")
        XCTAssertNil(JobHunt.nudge(JobHuntData(applications: [sent("B", at(1, 9))]), now: at(1, 10), calendar: cal))
    }

    func testOnlyComingInterviewsGoToThePlanning() {
        let data: JobHuntData = JobHuntData(applications: [
            sent("Quai", at(1, 5), interview: at(1, 12, 14), state: .interview), sent("Passé", at(1, 5), interview: at(1, 8), state: .interview),
            sent("Refus", at(1, 5), interview: at(1, 13), state: .no), sent("Sans date", at(1, 5), state: .interview)
        ])
        XCTAssertEqual(JobHunt.slots(data, now: at(1, 10)), [JobHunt.Slot(start: at(1, 12, 14), note: "Entretien, Quai")])
    }

    func testAShiftDuringTheInterviewIsSaid() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(1, 12, 15), end: at(1, 12, 18), activity: .work)]
        XCTAssertNil(JobHunt.conflict(at(1, 12, 14), facts: facts))
        XCTAssertNotNil(JobHunt.conflict(at(1, 12, 17), facts: facts))
        XCTAssertNil(JobHunt.conflict(at(1, 12, 18), facts: facts))
    }
}
