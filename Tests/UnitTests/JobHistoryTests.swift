import XCTest
@testable import PersonalLifeTracker

/// Renouvelé, passé en CDI, ou avec un avenant : le job continue, la paie d'avant reste.
final class JobHistoryTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { return makeDate(cal, y, m, d, h, 0) }
    private func work(_ y: Int, _ m: Int, _ d: Int) -> SessionFact { return SessionFact(activity: .work, start: day(y, m, d, 14), end: day(y, m, d, 18)) }

    /// CDD de septembre à décembre à 12 €, renouvelé jusqu'en mars à 13 €.
    private var renewed: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.contracts = [
            ContractFact(kind: .cdd, start: day(2026, 9, 1), end: day(2026, 12, 31), weeklyHours: 10, hourlyGross: 12, employerID: shop),
            ContractFact(kind: .cdd, start: day(2027, 1, 1), end: day(2027, 3, 31), weeklyHours: 10, hourlyGross: 13, employerID: shop)
        ]
        facts.sessions = [work(2026, 11, 7), work(2026, 12, 5), work(2027, 1, 9)]
        return facts
    }

    func testARenewalKeepsTheEarlierPay() {
        let now: Date = day(2027, 1, 13, 11)
        let job: ArgentJob = ArgentJob.from(facts: renewed, now: now, calendar: cal)
        XCTAssertEqual(job.rate(on: day(2026, 11, 7), calendar: cal), 12)
        XCTAssertEqual(job.rate(on: day(2027, 1, 9), calendar: cal), 13)
        func gross(_ month: Date) -> Int {
            return ArgentMonthlyPay.estimate(job: job, config: ArgentConfig(), base: .exact, interval: FactPeriods.month(month, calendar: cal), now: now, calendar: cal).grossCents
        }
        XCTAssertEqual(gross(day(2026, 11, 1)), 4_800)
        XCTAssertEqual(gross(day(2027, 1, 1)), 5_200)
        // Novembre payé en décembre compte dans 2026, même après le renouvellement.
        let year: ArgentEstimate = ArgentTaxThreshold.yearTotals(year: 2026, job: job, config: ArgentConfig(), base: .exact, closingDay: 0, monthOffset: 1, now: now, calendar: cal)
        XCTAssertEqual(year.grossCents, 4_800)
    }

    func testTheWholeJobHasOneStartAndOneEnd() {
        let whole: ContractFact? = renewed.job(on: day(2026, 12, 20), calendar: cal)
        XCTAssertEqual(whole?.start, day(2026, 9, 1))
        XCTAssertEqual(whole?.end, day(2027, 3, 31))
        XCTAssertEqual(whole?.hourlyGross, 12)
        // Signé pour après : l'Accueil ne compte plus les jours jusqu'au 31 décembre.
        XCTAssertNil(OutilsValues.contractEnd(facts: renewed, now: day(2026, 12, 20), calendar: cal).flatMap { $0.text == "11 jours" ? $0 : nil })
        // Le CDI n'a pas de fin, et l'ancienneté part du premier jour.
        var hired: AppFacts = renewed
        hired.contracts[1] = ContractFact(kind: .cdi, start: day(2027, 1, 1), weeklyHours: 10, employerID: shop)
        XCTAssertNil(hired.job(on: day(2026, 12, 20), calendar: cal)?.end)
        XCTAssertEqual(hired.job(on: day(2027, 2, 1), calendar: cal)?.start, day(2026, 9, 1))
        // La dernière paie, elle, repart du CDI.
        XCTAssertEqual(JobHistory.whole(hired.contracts[1], in: hired.contracts, sameKind: true, calendar: cal).start, day(2027, 1, 1))
    }

    func testAnotherJobOrALongBreakStaysApart() {
        var facts: AppFacts = renewed
        facts.contracts[1].employerID = UUID()
        XCTAssertEqual(facts.job(on: day(2027, 1, 13), calendar: cal)?.start, day(2027, 1, 1))
        facts = renewed
        facts.contracts[0].end = day(2026, 11, 30)
        XCTAssertEqual(facts.job(on: day(2027, 1, 13), calendar: cal)?.start, day(2027, 1, 1))
        // Mais les heures d'avant gardent leur taux.
        XCTAssertEqual(ArgentJob.from(facts: facts, now: day(2027, 1, 13), calendar: cal).rate(on: day(2026, 11, 7), calendar: cal), 12)
        // Un stage, puis un CDD : deux histoires.
        facts = renewed
        facts.contracts[0].kind = .stage
        XCTAssertEqual(facts.job(on: day(2027, 1, 13), calendar: cal)?.start, day(2027, 1, 1))
    }

    func testARenewedSeasonIsToldOnce() {
        let all: [ContractFact] = RetroJob.whole(renewed, calendar: cal)
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.start, day(2026, 9, 1))
        XCTAssertEqual(all.first?.end, day(2027, 3, 31))
    }

    func testAMonthlyPayFollowsTheContractOfThatMonth() {
        var facts: AppFacts = renewed
        facts.contracts[1].weeklyHours = 20
        let job: ArgentJob = ArgentJob.from(facts: facts, now: day(2027, 1, 13), calendar: cal)
        XCTAssertEqual(job.contract(over: FactPeriods.month(day(2026, 11, 1), calendar: cal), calendar: cal)?.weeklyHours, 10)
        XCTAssertEqual(job.contract(over: FactPeriods.month(day(2027, 2, 1), calendar: cal), calendar: cal)?.weeklyHours, 20)
        XCTAssertNil(job.contract(over: FactPeriods.month(day(2026, 8, 1), calendar: cal), calendar: cal))
    }
}
