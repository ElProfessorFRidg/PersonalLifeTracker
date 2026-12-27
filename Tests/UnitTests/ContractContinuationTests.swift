import XCTest
@testable import PersonalLifeTracker

/// CDD fini le 9 décembre 2026, on est le 23.
final class ContractContinuationTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()
    private let boss: UUID = UUID()

    private var now: Date { return makeDate(cal, 2026, 12, 23, 9, 0) }

    private func contract(_ kind: ContractKind = .cdd, end: Date?, start: Date? = nil, employer: UUID? = nil, places: [UUID]? = nil) -> ContractFact {
        return ContractFact(kind: kind, start: start ?? makeDate(cal, 2026, 9, 1, 0, 0), end: end, weeklyHours: 13,
                            employerID: employer ?? boss, placeIDs: places ?? [shop])
    }

    private func session(_ day: Int, confirmed: Bool = true, place: UUID? = nil) -> SessionFact {
        return SessionFact(start: makeDate(cal, 2026, 12, day, 18, 0), end: makeDate(cal, 2026, 12, day, 21, 0), isConfirmed: confirmed, placeID: place ?? shop)
    }

    private func find(_ contracts: [ContractFact], sessions: [SessionFact] = [], shifts: [ShiftFact] = []) -> ContractContinuation.Found? {
        var facts: AppFacts = AppFacts()
        facts.contracts = contracts
        facts.sessions = sessions
        facts.shifts = shifts
        return ContractContinuation.find(facts: facts, now: now, calendar: cal)
    }

    private var ended: ContractFact { return contract(end: makeDate(cal, 2026, 12, 9, 0, 0)) }

    func testWorkAfterTheEndAsks() {
        XCTAssertEqual(find([ended], sessions: [session(8), session(18), session(20)])?.firstWork, makeDate(cal, 2026, 12, 18, 18, 0))
        let planned: ShiftFact = ShiftFact(start: makeDate(cal, 2026, 12, 26, 10, 0), end: makeDate(cal, 2026, 12, 26, 18, 0), placeID: shop)
        XCTAssertEqual(find([ended], shifts: [planned])?.firstWork, planned.start)
    }

    func testAnsweringItsOverStopsTheQuestion() {
        var facts: AppFacts = AppFacts()
        let over: ContractFact = ended
        facts.contracts = [over]
        facts.sessions = [session(18)]
        let raw: String = ContractEndedAnswers.adding(over.id, to: "")
        XCTAssertNil(ContractContinuation.find(facts: facts, now: now, calendar: cal, finished: ContractEndedAnswers.decode(raw)))
        XCTAssertNotNil(ContractContinuation.find(facts: facts, now: now, calendar: cal, finished: [UUID()]))
    }

    func testNothingToAskWithoutProof() {
        XCTAssertNil(find([ended]))
        // Le dernier jour du contrat, un arrêt non confirmé et un autre lieu ne prouvent rien.
        XCTAssertNil(find([ended], sessions: [session(9), session(18, confirmed: false), session(19, place: UUID())]))
        XCTAssertNil(find([contract(end: makeDate(cal, 2026, 12, 23, 0, 0))], sessions: [session(18)]))
        XCTAssertNil(find([contract(.cdi, end: makeDate(cal, 2026, 12, 9, 0, 0))], sessions: [session(18)]))
    }

    func testAlreadyRenewedIsSilent() {
        let next: ContractFact = contract(.cdi, end: nil, start: makeDate(cal, 2026, 12, 10, 0, 0))
        XCTAssertNil(find([ended, next], sessions: [session(18)]))
    }

    func testAnotherJobDoesNotCount() {
        let other: ContractFact = contract(.cdi, end: nil, employer: UUID(), places: [UUID()])
        let free: ContractFact = contract(end: makeDate(cal, 2026, 12, 9, 0, 0), places: [])
        XCTAssertNil(find([free, other], sessions: [session(18)]))
        XCTAssertNotNil(find([free], sessions: [session(18)]))
    }
}
