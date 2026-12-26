import XCTest
@testable import PersonalLifeTracker

/// Deux jobs : un planning lu va au bon, et ne touche pas à l'autre.
final class PlanningJobsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()
    private let bakery: UUID = UUID()
    private let shopPlace: UUID = UUID()
    private let bakeryPlace: UUID = UUID()
    private var now: Date { return makeDate(cal, 2027, 1, 13, 12, 0) }

    private func slot(_ day: Int, _ from: Int, _ to: Int) -> DateInterval {
        return DateInterval(start: makeDate(cal, 2027, 1, day, from, 0), end: makeDate(cal, 2027, 1, day, to, 0))
    }

    private func jobs() -> [PlanningJob] {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 11, 1, 0, 0), weeklyHours: 14, employerID: shop, employerName: "Monop", placeIDs: [shopPlace]),
                           ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 8, employerID: bakery, employerName: "Boulangerie du Lac", placeIDs: [bakeryPlace])]
        for week in [0, 7] {
            facts.shifts.append(ShiftFact(start: slot(5 + week, 17, 21).start, end: slot(5 + week, 17, 21).end, placeID: shopPlace, employerID: shop))
            facts.shifts.append(ShiftFact(start: slot(9 + week, 7, 12).start, end: slot(9 + week, 7, 12).end, placeID: bakeryPlace, employerID: bakery))
        }
        facts.shifts.sort { $0.start < $1.start }
        return PlanningJobs.of(facts, now: now, calendar: cal)
    }

    private func guess(_ text: String, _ slots: [DateInterval]) -> String? {
        return PlanningJobs.guess(text, slots: slots, jobs: jobs(), calendar: cal)?.name
    }

    func testTheWrittenNameWins() {
        XCTAssertEqual(jobs().map { $0.name }, ["Monop", "Boulangerie du Lac"])
        XCTAssertEqual(guess("Planning boulangerie semaine 3", [slot(19, 17, 21)]), "Boulangerie du Lac")
        XCTAssertEqual(guess("MONOP semaine 3", []), "Monop")
    }

    func testUsualHoursTellTheJob() {
        XCTAssertEqual(guess("samedi 7h 12h", [slot(23, 7, 12)]), "Boulangerie du Lac")
        XCTAssertEqual(guess("", [slot(19, 17, 21), slot(20, 10, 14)]), nil, "Une heure sur deux ne suffit pas")
    }

    /// Un doute se demande, il ne se devine pas.
    func testAnUnknownPlanningIsAsked() {
        XCTAssertNil(guess("mercredi 10h 14h", [slot(20, 10, 14)]))
        XCTAssertNil(guess("Monop ou boulangerie", [slot(20, 10, 14)]))
    }

    func testAJobOnlyOwnsItsShifts() throws {
        let own: PlanningJob = try XCTUnwrap(jobs().first)
        XCTAssertTrue(own.owns(employerID: shop, placeID: nil))
        XCTAssertFalse(own.owns(employerID: bakery, placeID: nil))
        XCTAssertFalse(own.owns(employerID: nil, placeID: bakeryPlace))
        XCTAssertTrue(own.owns(employerID: nil, placeID: nil))
    }
}
