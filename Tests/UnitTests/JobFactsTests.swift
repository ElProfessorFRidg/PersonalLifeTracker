import XCTest
@testable import PersonalLifeTracker

/// Deux contrats en même temps : la semaine se compare aux deux, Mon contrat au sien.
final class JobFactsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()
    private let bakery: UUID = UUID()
    private let shopPlace: UUID = UUID()
    private let bakeryPlace: UUID = UUID()
    private var now: Date { return makeDate(cal, 2027, 1, 13, 12, 0) }

    private func facts(isBakeryUsed: Bool = true) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 11, 1, 0, 0), weeklyHours: 8, employerID: bakery, employerName: "Boulangerie", placeIDs: [bakeryPlace]),
                           ContractFact(start: makeDate(cal, 2026, 12, 1, 0, 0), weeklyHours: 14, employerID: shop, employerName: "Monop", placeIDs: [shopPlace])]
        facts.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 11, 17, 0), end: makeDate(cal, 2027, 1, 11, 20, 0), placeID: shopPlace)]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 15, 17, 0), end: makeDate(cal, 2027, 1, 15, 21, 0), placeID: shopPlace, employerID: shop)]
        if isBakeryUsed {
            facts.sessions.append(SessionFact(start: makeDate(cal, 2027, 1, 12, 7, 0), end: makeDate(cal, 2027, 1, 12, 9, 0), placeID: bakeryPlace))
            facts.shifts.append(ShiftFact(start: makeDate(cal, 2027, 1, 16, 7, 0), end: makeDate(cal, 2027, 1, 16, 12, 0), placeID: bakeryPlace, employerID: bakery))
        }
        return facts
    }

    func testTheWeekIsMeasuredAgainstBothContracts() {
        let week: AccueilWeek = AccueilRules.week(facts: facts(), confirmed: [], now: now, calendar: cal)
        XCTAssertEqual(week.doneMinutes, 5 * 60)
        XCTAssertEqual(week.plannedMinutes, 9 * 60)
        XCTAssertEqual(week.quotaMinutes, 22 * 60)
        XCTAssertEqual(ContractHoursInputs.target(facts: facts(), week: FactPeriods.week(now, calendar: cal), now: now, calendar: cal)?.minutes, 22 * 60)
    }

    /// Un ancien job resté sans date de fin ne gonfle pas le quota.
    func testAForgottenContractDoesNotCount() {
        let known: AppFacts = facts(isBakeryUsed: false)
        XCTAssertEqual(known.liveJobs(on: now, calendar: cal).map { $0.employerID }, [shop])
        XCTAssertEqual(known.weekContract(on: now, calendar: cal)?.weeklyHours, 14)
        XCTAssertEqual(known.weekContract(on: now, calendar: cal)?.isSum, false)
    }

    func testAnAmendmentReplacesTheOldContract() {
        var known: AppFacts = facts(isBakeryUsed: false)
        known.contracts.append(ContractFact(start: makeDate(cal, 2027, 1, 4, 0, 0), weeklyHours: 20, employerID: shop, employerName: "Monop", placeIDs: [shopPlace]))
        XCTAssertEqual(known.weekContract(on: now, calendar: cal)?.weeklyHours, 20)
    }

    func testOneJobKeepsOnlyItsHours() throws {
        let known: AppFacts = facts()
        let own: AppFacts = known.only(try XCTUnwrap(known.contracts.first), on: now, calendar: cal)
        XCTAssertEqual(own.sessions.map { $0.placeID }, [bakeryPlace])
        XCTAssertEqual(own.shifts.map { $0.employerID }, [bakery])
    }

    /// Des heures de contrat inconnues : pas de quota plutôt qu'un quota faux.
    func testAnUnknownContractGivesNoTarget() {
        var known: AppFacts = facts()
        known.contracts[0].weeklyHours = 0
        XCTAssertNil(ContractHoursInputs.target(facts: known, week: FactPeriods.week(now, calendar: cal), now: now, calendar: cal))
    }

    /// Un congé d'un seul job garde le reste de la semaine.
    func testALeaveFromOneJobKeepsTheOther() throws {
        var known: AppFacts = facts()
        known.leaves = [LeaveFact(startDay: makeDate(cal, 2027, 1, 16, 0, 0), endDay: makeDate(cal, 2027, 1, 16, 0, 0), employerID: bakery)]
        let sum: ContractFact = try XCTUnwrap(known.weekContract(on: now, calendar: cal))
        let parts = ContractHoursInputs.split(shifts: known.shifts, leaves: known.leaves, contract: sum, calendar: cal)
        XCTAssertEqual(parts.planned.count, 1)
        XCTAssertEqual(parts.leave.shifts.count, 1)
        XCTAssertTrue(parts.leave.days.isEmpty)
    }

    /// Chaque job garde ses sessions, et une session trouve le sien par son lieu.
    func testEachJobHasItsOwnPay() {
        var known: AppFacts = facts()
        known.contracts[0].hourlyGross = 15
        known.contracts[1].hourlyGross = 12
        let jobs: [ArgentJob] = ArgentJob.every(facts: known, now: now, calendar: cal)
        XCTAssertEqual(jobs.map { $0.employerName }, ["Boulangerie", "Monop"])
        XCTAssertEqual(jobs.map { $0.sessions.count }, [1, 1])
        XCTAssertEqual(ArgentJob.at(bakeryPlace, on: now, facts: known, now: now, calendar: cal).employerName, "Boulangerie")
        XCTAssertEqual(ArgentJob.at(shopPlace, on: now, facts: known, now: now, calendar: cal).employerName, "Monop")
        // 2 h à 15 € et 3 h à 12 €.
        var config: ArgentConfig = ArgentConfig()
        config.netRatio = 1
        let value: OutilsValue? = OutilsValues.pay(facts: known, jobs: jobs.map { (job: $0, config: config) }, now: now, calendar: cal, money: { "\(Int($0.rounded()))" })
        XCTAssertEqual(value?.text, "≈ 66")
    }

    /// Le trajet estimé va au taf où tu vas vraiment, pas au premier de la liste.
    func testTheCommuteGoesToTheUsualJob() {
        var known: AppFacts = facts()
        known.places = [PlaceFact(name: "Maison", type: .domicile, latitude: 48.90, longitude: 2.35),
                        PlaceFact(id: bakeryPlace, name: "Boulangerie", type: .taf, latitude: 48.99, longitude: 2.35),
                        PlaceFact(id: shopPlace, name: "Monop", type: .taf, latitude: 48.91, longitude: 2.35)]
        known.sessions.append(SessionFact(start: makeDate(cal, 2027, 1, 12, 17, 0), end: makeDate(cal, 2027, 1, 12, 20, 0), placeID: shopPlace))
        XCTAssertEqual(ArgentTravel.estimate(facts: known, mode: .car)?.km, 1)
        known.sessions = []
        XCTAssertEqual(ArgentTravel.estimate(facts: known, mode: .car)?.km, 13)
    }
}
