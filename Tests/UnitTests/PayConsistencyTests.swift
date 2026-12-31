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
        let list: [PayRateEntry] = PayRateRules.smicEntries(contractStart: d(2021, 5, 1), calendar: cal)
        XCTAssertEqual(list.first, entry(d(2022, 1, 1), "10.57"))
        XCTAssertEqual(list.count, SmicReference.history.count)
    }

    func testOwnSmicValueReplacesTheAppOnes() {
        XCTAssertEqual(PayRateRules.smicEntries(contractStart: d(2026, 9, 15), override: 12.6, calendar: cal), [entry(d(2026, 9, 15), "12.6")])
        XCTAssertEqual(PayRateRules.smicEntries(contractStart: d(2026, 9, 15), override: 0, calendar: cal).count, 2)
    }

    // MARK: Taux d'un mois

    private func change(_ month: Date, _ span: PayRateRules.Span, _ rate: String?, _ existing: [PayRateEntry], start: Date? = nil,
                        override: Double = 0) -> PayRateChange {
        return PayRateRules.change(month: month, span: span, rate: rate.flatMap { Decimal(string: $0) }, existing: existing,
                                   contractStart: start ?? d(2026, 1, 5), override: override, calendar: cal)
    }

    /// Octobre à 13 € seulement : 12,31 revient le 1er novembre.
    func testOneMonthOnlyRestoresTheRateBefore() {
        let known: [PayRateEntry] = [entry(d(2026, 6, 1), "12.31")]
        XCTAssertEqual(change(d(2026, 10, 1), .month, "13", known),
                       PayRateChange(rates: [entry(d(2026, 10, 1), "13")], restored: entry(d(2026, 11, 1), "12.31"), start: d(2026, 10, 1), end: d(2026, 11, 1)))
        // Un taux est déjà daté du mois suivant : rien à remettre.
        XCTAssertNil(change(d(2026, 11, 1), .month, "13", known + [entry(d(2026, 12, 1), "12.51")]).restored)
        // Même valeur : pas de ligne en trop.
        XCTAssertNil(change(d(2026, 10, 1), .month, "12.31", known).restored)
    }

    /// À partir d'octobre : l'augmentation notée en décembre reste.
    func testOnwardStopsAtTheNextKnownRate() {
        let known: [PayRateEntry] = [entry(d(2026, 1, 5), "12.02"), entry(d(2026, 12, 15), "14")]
        let result: PayRateChange = change(d(2026, 10, 1), .onward, "13", known)
        XCTAssertEqual(result.rates, [entry(d(2026, 10, 1), "13")])
        XCTAssertEqual(result.end, d(2026, 12, 15))
        XCTAssertNil(result.restored)
        XCTAssertEqual(PayRateRules.nextChange(after: d(2026, 10, 1), in: known, calendar: cal), d(2026, 12, 15))
        XCTAssertNil(PayRateRules.nextChange(after: d(2026, 12, 1), in: known, calendar: cal))
    }

    /// Au SMIC depuis mars : 12,02 puis 12,31 en juin et 12,51 en décembre. Un seul mois : la valeur de ce mois.
    func testSmicOfTheTimeThenEachNewValue() {
        XCTAssertEqual(change(d(2026, 3, 1), .onward, nil, []).rates,
                       [entry(d(2026, 3, 1), "12.02"), entry(d(2026, 6, 1), "12.31"), entry(d(2026, 12, 1), "12.51")])
        XCTAssertEqual(change(d(2023, 6, 1), .month, nil, [], start: d(2023, 1, 1)).rates, [entry(d(2023, 6, 1), "11.52")])
        // Contrat commencé le 5 : le taux part du 5.
        XCTAssertEqual(change(d(2026, 1, 1), .month, nil, []).rates, [entry(d(2026, 1, 5), "12.02")])
        // Le SMIC saisi à la main ne vaut que depuis le dernier connu.
        XCTAssertEqual(change(d(2026, 12, 1), .month, nil, [], override: 12.6).rates, [entry(d(2026, 12, 1), "12.6")])
        XCTAssertEqual(change(d(2026, 11, 1), .month, nil, [], override: 12.6).rates, [entry(d(2026, 11, 1), "12.31")])
    }

    func testPeriodsShowTheSmicOfTheirTime() {
        let list: [PayRatePeriod] = PayRateRules.periods([entry(d(2026, 6, 1), "12.31"), entry(d(2025, 9, 1), "12"), entry(d(2026, 12, 1), "13")],
                                                         today: d(2026, 12, 23), calendar: cal)
        XCTAssertEqual(list.map { $0.end }, [nil, d(2026, 11, 30), d(2026, 5, 31)])
        XCTAssertEqual(list.map { $0.isSmic }, [false, true, false])
        // 12 € jusqu'en mai 2026 : le SMIC était passé à 12,02 en janvier.
        XCTAssertEqual(list.map { $0.higherSmic }, [nil, nil, Decimal(string: "12.02")])
    }

    /// 11,88 puis 12,02, jamais au-dessus du SMIC : au SMIC depuis le début. Après 13 €, depuis le taux suivant.
    func testSmicStartAndNewValues() {
        XCTAssertEqual(PayRateRules.smicStart([entry(d(2025, 9, 1), "11.88"), entry(d(2026, 1, 1), "12.02")], contractStart: d(2025, 9, 1), calendar: cal), d(2025, 9, 1))
        XCTAssertEqual(PayRateRules.smicStart([entry(d(2025, 9, 1), "13"), entry(d(2026, 6, 1), "12.31")], contractStart: d(2025, 9, 1), calendar: cal), d(2026, 6, 1))
        XCTAssertEqual(PayRateRules.smicStart([entry(d(2025, 9, 1), "13")], contractStart: d(2025, 9, 1), calendar: cal), d(2026, 12, 1))
        XCTAssertEqual(PayRateRules.newSmicEntries(after: entry(d(2026, 6, 1), "12.31"), calendar: cal), [entry(d(2026, 12, 1), "12.51")])
        XCTAssertTrue(PayRateRules.newSmicEntries(after: entry(d(2026, 9, 15), "12.6"), calendar: cal).isEmpty)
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

    /// 18 h 05 à 18 h 13 : zéro heure pleine dans les totaux, donc zéro dans la paie aussi.
    func testASessionRoundedToZeroIsNotPaid() {
        let start: Date = makeDate(cal, 2026, 12, 14, 18, 5)
        let tiny: PaySessionInput = PaySessionInput(id: UUID(), start: start, end: start.addingTimeInterval(480))
        XCTAssertTrue(PayRules.retainedIntervals(sessions: [tiny], base: .fullHours, now: d(2026, 12, 20), calendar: cal).isEmpty)
        XCTAssertEqual(PayRules.retainedIntervals(sessions: [tiny], base: .exact, now: d(2026, 12, 20), calendar: cal).count, 1)
        XCTAssertEqual(SessionFact(activity: .work, start: start, end: start.addingTimeInterval(480)).countedMinutes(base: .fullHours, now: d(2026, 12, 20), calendar: cal), 0)
    }

    /// 23 h 44 min 34 s à 0 h 37 min 57 s : 53 minutes de pause, coupées par minuit ou pas.
    func testABreakAcrossMidnightIsRemovedOnce() {
        let start: Date = makeDate(cal, 2026, 12, 4, 21, 0)
        let end: Date = makeDate(cal, 2026, 12, 5, 3, 0)
        let pause: BreakInterval = BreakInterval(start: makeDate(cal, 2026, 12, 4, 23, 44).addingTimeInterval(34), end: makeDate(cal, 2026, 12, 5, 0, 37).addingTimeInterval(57))
        let night: DaySessionInput = DaySessionInput(start: start, end: end, activity: .work, unpaid: [pause])
        let days: Int = [4, 5].reduce(0) { (sum: Int, day: Int) -> Int in
            sum + DaySummary.total(activity: .work, day: d(2026, 12, day), inputs: [night], base: .exact, now: d(2026, 12, 20), calendar: cal).seconds
        }
        let whole: Int = SessionDurations.worked(base: .exact, start: start, end: end, chosenStart: nil, chosenEnd: nil, unpaid: [pause], now: d(2026, 12, 20), calendar: cal).seconds
        XCTAssertEqual(whole, (6 * 60 - 53) * 60)
        XCTAssertEqual(days, whole)
    }
}
