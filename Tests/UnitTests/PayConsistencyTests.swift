import XCTest
@testable import PersonalLifeTracker

/// Le même contrat, les mêmes taux et le même planning pour tous les écrans de paie. Dates en UTC, employeurs inventés.
final class PayConsistencyTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func d(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        return makeDate(cal, year, month, day, hour, 0)
    }

    private func entry(_ date: Date, _ rate: String) -> PayRateEntry {
        return PayRateEntry(effectiveDate: date, hourlyGross: Decimal(string: rate)!)
    }

    // MARK: Taux

    func testContractRateCoversTheDaysBeforeTheFirstDatedRate() {
        let list: [PayRateEntry] = PayRateRules.entries(dated: [entry(d(2026, 11, 1), "13")], contractRate: 12.5,
                                                        contractStart: d(2026, 9, 1), calendar: cal)
        XCTAssertEqual(list, [entry(d(2026, 9, 1), "12.5"), entry(d(2026, 11, 1), "13")])
        XCTAssertEqual(PayCalculator.rate(on: d(2026, 10, 15), rates: list, calendar: cal), Decimal(string: "12.5"))
        XCTAssertEqual(PayCalculator.rate(on: d(2026, 11, 1), rates: list, calendar: cal), Decimal(13))
    }

    func testDatedRateFromTheStartReplacesTheContractRate() {
        let dated: [PayRateEntry] = [entry(d(2026, 9, 1), "13")]
        XCTAssertEqual(PayRateRules.entries(dated: dated, contractRate: 12.5, contractStart: d(2026, 9, 1, 8), calendar: cal), dated)
        XCTAssertEqual(PayRateRules.entries(dated: dated, contractRate: nil, contractStart: d(2026, 1, 1), calendar: cal), dated)
        XCTAssertTrue(PayRateRules.entries(dated: [], contractRate: 0, contractStart: d(2026, 1, 1), calendar: cal).isEmpty)
    }

    func testCurrentRateIsTheOneInForceThenTheNextOne() {
        let list: [PayRateEntry] = [entry(d(2027, 1, 1), "14"), entry(d(2026, 9, 1), "12.5")]
        XCTAssertEqual(PayRateRules.current(list, on: d(2026, 12, 22), calendar: cal), entry(d(2026, 9, 1), "12.5"))
        XCTAssertEqual(PayRateRules.current(list, on: d(2027, 1, 1), calendar: cal), entry(d(2027, 1, 1), "14"))
        XCTAssertEqual(PayRateRules.current(list, on: d(2026, 8, 1), calendar: cal), entry(d(2026, 9, 1), "12.5"))
        XCTAssertNil(PayRateRules.current([], on: d(2026, 8, 1), calendar: cal))
    }

    func testFirstRateStartsWithTheContractAndTheNextOneToday() {
        XCTAssertEqual(PayRateRules.proposedDate(hasRate: false, contractStart: d(2026, 9, 1), today: d(2026, 12, 22, 15), calendar: cal), d(2026, 9, 1))
        XCTAssertEqual(PayRateRules.proposedDate(hasRate: true, contractStart: d(2026, 9, 1), today: d(2026, 12, 22, 15), calendar: cal), d(2026, 12, 22))
        XCTAssertEqual(PayRateRules.proposedDate(hasRate: true, contractStart: d(2027, 2, 1), today: d(2026, 12, 22), calendar: cal), d(2027, 2, 1))
    }

    /// Valeurs déjà dans `SmicReference.history`, chacune à sa date.
    func testSmicEntriesFollowEachOfficialValueSinceTheContractStart() {
        XCTAssertEqual(PayRateRules.smicEntries(contractStart: d(2026, 9, 15), calendar: cal),
                       [entry(d(2026, 9, 15), "12.31"), entry(d(2026, 12, 1), "12.51")])
        XCTAssertEqual(PayRateRules.smicEntries(contractStart: d(2026, 12, 1), calendar: cal), [entry(d(2026, 12, 1), "12.51")])
        XCTAssertEqual(PayRateRules.smicEntries(contractStart: d(2027, 3, 8), calendar: cal), [entry(d(2027, 3, 8), "12.51")])
    }

    func testSmicEntriesNeverInventAValueBeforeTheFirstKnownOne() {
        let list: [PayRateEntry] = PayRateRules.smicEntries(contractStart: d(2023, 5, 1), calendar: cal)
        XCTAssertEqual(list.first, entry(d(2024, 11, 1), "11.88"))
        XCTAssertEqual(list.count, SmicReference.history.count)
    }

    func testOwnSmicValueReplacesTheAppOnes() {
        XCTAssertEqual(PayRateRules.smicEntries(contractStart: d(2026, 9, 15), override: 12.6, calendar: cal), [entry(d(2026, 9, 15), "12.6")])
        XCTAssertEqual(PayRateRules.smicEntries(contractStart: d(2026, 9, 15), override: 0, calendar: cal).count, 2)
    }

    // MARK: Contrat suivi

    func testFollowedContractIsTheActiveOneEvenWithAFutureOne() {
        let spans: [ContractSpan] = [ContractSpan(id: UUID(), start: d(2027, 1, 4), end: nil),
                                     ContractSpan(id: UUID(), start: d(2026, 9, 1), end: d(2026, 12, 22)),
                                     ContractSpan(id: UUID(), start: d(2025, 9, 1), end: d(2026, 6, 30))]
        // Dernier jour du contrat : toujours celui-là.
        XCTAssertEqual(ContractRules.followedIndex(in: spans, at: d(2026, 12, 22, 18), calendar: cal), 1)
        // Entre deux contrats : le dernier commencé, pas celui qui n'a pas commencé.
        XCTAssertEqual(ContractRules.followedIndex(in: spans, at: d(2026, 12, 28), calendar: cal), 1)
        XCTAssertEqual(ContractRules.followedIndex(in: spans, at: d(2027, 1, 4), calendar: cal), 0)
        XCTAssertEqual(ContractRules.followedIndex(in: [spans[0]], at: d(2026, 12, 28), calendar: cal), 0)
        XCTAssertNil(ContractRules.followedIndex(in: [], at: d(2026, 12, 28), calendar: cal))
    }

    func testArgentJobUsesTheContractRateBeforeTheFirstRaise() {
        let contract: ContractFact = ContractFact(start: d(2026, 9, 1), weeklyHours: 13, hourlyGross: 12.5)
        var facts: AppFacts = AppFacts()
        facts.contracts = [contract]
        facts.rates = [RateFact(contractID: contract.id, effective: d(2026, 12, 1), hourlyGross: 13)]
        let job: ArgentJob = ArgentJob.from(facts: facts, now: d(2026, 12, 22), calendar: cal)
        XCTAssertEqual(job.rates, [entry(d(2026, 9, 1), "12.5"), entry(d(2026, 12, 1), "13")])
        XCTAssertEqual(facts.hourlyGross(on: d(2026, 10, 5), contract: contract), 12.5)
    }

    // MARK: Planning et congés

    func testPlannedPaySkipsUnpaidDaysButKeepsPaidLeave() {
        let employer: UUID = UUID()
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: d(2026, 9, 1), weeklyHours: 13, hourlyGross: 12.5, employerID: employer)]
        facts.shifts = [ShiftFact(start: d(2026, 12, 23, 9), end: d(2026, 12, 23, 12)),
                        ShiftFact(start: d(2026, 12, 24, 9), end: d(2026, 12, 24, 12)),
                        ShiftFact(start: d(2026, 12, 26, 9), end: d(2026, 12, 26, 12))]
        facts.leaves = [LeaveFact(startDay: d(2026, 12, 23), endDay: d(2026, 12, 23), kind: "sick"),
                        LeaveFact(startDay: d(2026, 12, 24), endDay: d(2026, 12, 24), kind: "paid")]
        let job: ArgentJob = ArgentJob.from(facts: facts, now: d(2026, 12, 22), calendar: cal)
        XCTAssertEqual(job.plannedSessions(after: d(2026, 12, 22)).map { $0.start }, [d(2026, 12, 24, 9), d(2026, 12, 26, 9)])
    }

    func testLeaveOfAnotherEmployerKeepsTheShift() {
        let first: UUID = UUID()
        let second: UUID = UUID()
        let shift: ShiftFact = ShiftFact(start: d(2026, 12, 23, 9), end: d(2026, 12, 23, 12), employerID: first)
        let other: LeaveFact = LeaveFact(startDay: d(2026, 12, 23), endDay: d(2026, 12, 23), employerID: second)
        XCTAssertFalse(PlanningWeekRules.isOnLeave(shift, leaves: [other], calendar: cal))
        XCTAssertTrue(PlanningWeekRules.isOnLeave(shift, leaves: [LeaveFact(startDay: d(2026, 12, 23), endDay: d(2026, 12, 23))], calendar: cal))
        XCTAssertTrue(PlanningWeekRules.isOnLeave(shift, leaves: [LeaveFact(startDay: d(2026, 12, 23), endDay: d(2026, 12, 23), employerID: first)], calendar: cal))
    }

    func testOnlyPaidLeaveIsBlockedOutsideTheContract() {
        XCTAssertTrue(LeaveRules.blocks(.outsideContract, kind: .paid))
        XCTAssertFalse(LeaveRules.blocks(.outsideContract, kind: .sick))
        XCTAssertFalse(LeaveRules.blocks(.noContract, kind: .paid))
        XCTAssertTrue(LeaveRules.blocks(.overlapsOther, kind: .sick))
        XCTAssertTrue(LeaveRules.blocks(.endBeforeStart, kind: .other))
    }
}
