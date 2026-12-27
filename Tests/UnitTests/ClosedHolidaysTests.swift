import XCTest
@testable import PersonalLifeTracker

final class ClosedHolidaysTests: XCTestCase {

    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()

    /// Tous les vendredis de 14 h à 18 h jusqu'au 18 décembre 2026, rien le 25.
    private func fridays(contractStart: Date? = nil, kind: ContractKind = .cdd) -> AppFacts {
        var facts: AppFacts = AppFacts()
        let start: Date = contractStart ?? makeDate(cal, 2026, 9, 1, 0, 0)
        facts.contracts = [ContractFact(kind: kind, start: start, weeklyHours: 13, hourlyGross: 12.5, employerID: shop)]
        facts.shifts = (0..<7).map { (week: Int) -> ShiftFact in
            let from: Date = cal.date(byAdding: .day, value: -7 * week, to: makeDate(cal, 2026, 12, 18, 14, 0)) ?? start
            return ShiftFact(start: from, end: from.addingTimeInterval(4 * 3600), activity: .work, employerID: shop)
        }.reversed()
        return facts
    }

    private var boxingDay: Date { return makeDate(cal, 2026, 12, 26, 10, 0) }

    /// Noël et le jour de l'an tombent un vendredi : les deux se demandent, avec les heures habituelles.
    func testAUsualDayOnAHolidayIsAsked() throws {
        let found: [ClosedHoliday] = ClosedHolidays.find(facts: fridays(), now: boxingDay, calendar: cal)
        XCTAssertEqual(found.map { $0.name }, ["Noël", "Jour de l'an"])
        let noel: ClosedHoliday = try XCTUnwrap(found.first)
        XCTAssertEqual(noel.start, makeDate(cal, 2026, 12, 25, 14, 0))
        XCTAssertEqual(noel.minutes, 240)
        XCTAssertTrue(noel.isPaid)
        XCTAssertNil(noel.shiftID)
        XCTAssertEqual(noel.employerID, shop)
        XCTAssertEqual(ClosedHolidays.nudge(fridays(), now: boxingDay, calendar: cal)?.title, "Noël, magasin fermé ?")
    }

    /// Travaillé, déjà noté, prévu au planning, pas un jour à toi, ou en stage : rien.
    func testNothingIsAskedWhenTheAnswerIsKnown() {
        func count(_ change: (inout AppFacts) -> Void) -> Int {
            var facts: AppFacts = fridays()
            change(&facts)
            return ClosedHolidays.find(facts: facts, now: boxingDay, calendar: cal).filter { $0.name == "Noël" }.count
        }
        let noel: Date = makeDate(cal, 2026, 12, 25, 14, 0)
        XCTAssertEqual(count { _ in }, 1)
        XCTAssertEqual(count { $0.sessions = [SessionFact(activity: .work, start: noel, end: noel.addingTimeInterval(3600))] }, 0)
        XCTAssertEqual(count { $0.leaves = [LeaveFact(startDay: noel, endDay: noel, kind: "holiday")] }, 0)
        XCTAssertEqual(count { $0.shifts = [] }, 0)
        XCTAssertEqual(count { $0.contracts = [ContractFact(kind: .stage, start: makeDate(self.cal, 2026, 9, 1, 0, 0), weeklyHours: 35)] }, 0)
        var planned: AppFacts = fridays()
        let newYear: Date = makeDate(cal, 2027, 1, 1, 14, 0)
        planned.shifts.append(ShiftFact(start: newYear, end: newYear.addingTimeInterval(4 * 3600), activity: .work, employerID: shop))
        XCTAssertEqual(ClosedHolidays.find(facts: planned, now: boxingDay, calendar: cal).map { $0.name }, ["Noël"])
    }

    /// Trois mois de contrat, contrats d'avant compris. Le 1er mai et l'intérim n'attendent pas.
    func testThreeMonthsBeforeItIsPaid() throws {
        let start: Date = makeDate(cal, 2026, 11, 2, 0, 0)
        let recent: AppFacts = fridays(contractStart: start)
        let noel: ClosedHoliday = try XCTUnwrap(ClosedHolidays.find(facts: recent, now: boxingDay, calendar: cal).first)
        XCTAssertEqual(noel.paidFrom, makeDate(cal, 2027, 2, 2, 0, 0))
        XCTAssertNil(ClosedHolidays.nudge(recent, now: boxingDay, calendar: cal))
        let contract: ContractFact = try XCTUnwrap(recent.contracts.first)
        func from(_ day: Date, _ c: ContractFact, _ before: [ContractFact] = []) -> Date? {
            return ClosedHolidays.paidFrom(day, contract: c, contracts: before + [c], calendar: cal)
        }
        XCTAssertNil(from(makeDate(cal, 2027, 5, 1, 0, 0), ContractFact(kind: .cdi, start: makeDate(cal, 2027, 4, 1, 0, 0), weeklyHours: 13)))
        XCTAssertNil(from(noel.day, ContractFact(kind: .interim, start: start, weeklyHours: 13)))
        let summer: ContractFact = ContractFact(kind: .cdd, start: makeDate(cal, 2026, 7, 1, 0, 0), end: makeDate(cal, 2026, 8, 31, 0, 0), weeklyHours: 35, employerID: shop)
        XCTAssertNil(from(noel.day, contract, [summer]))
    }

    /// Payé quatre heures au taux normal, sans majoration de férié, et la semaine ne manque de rien.
    func testAClosedHolidayKeepsItsPayWithoutTheHolidayBonus() throws {
        var facts: AppFacts = fridays()
        let noel: Date = makeDate(cal, 2026, 12, 25, 14, 0)
        facts.shifts.append(ShiftFact(start: noel, end: noel.addingTimeInterval(4 * 3600), activity: .work, employerID: shop))
        facts.leaves = [LeaveFact(startDay: cal.startOfDay(for: noel), endDay: cal.startOfDay(for: noel), kind: "holiday", employerID: shop)]
        let job: ArgentJob = ArgentJob.from(facts: facts, now: boxingDay, calendar: cal)
        XCTAssertEqual(job.paidLeave.count, 1)
        XCTAssertTrue(job.unpaidLeave.isEmpty)
        var config: ArgentConfig = ArgentConfig()
        config.rules.publicHoliday = PackHolidayRule(scope: PackHolidayRule.scopeAll, percent: 100, source: "essai")
        let day: DateInterval = FactPeriods.day(noel, calendar: cal)
        func gross(_ sessions: [PaySessionInput]) -> Int {
            return ArgentEstimate.compute(sessions: sessions, rates: job.rates, config: config, base: .exact, interval: day, now: boxingDay, calendar: cal).grossCents
        }
        XCTAssertEqual(gross(job.paid), 5_000)
        XCTAssertEqual(gross([PaySessionInput(start: noel, end: noel.addingTimeInterval(4 * 3600))]), 10_000)
        // La veille, le même jour prévu reste au taux normal.
        let eve: ArgentJob = ArgentJob.from(facts: facts, now: makeDate(cal, 2026, 12, 24, 10, 0), calendar: cal)
        XCTAssertEqual(gross(eve.plannedSessions(after: makeDate(cal, 2026, 12, 24, 10, 0))), 5_000)
        let week: DateInterval = FactPeriods.week(noel, calendar: cal)
        let target: HoursWeekTarget = try XCTUnwrap(ContractHoursInputs.target(facts: facts, week: week, now: boxingDay, calendar: cal))
        XCTAssertLessThan(target.minutes, 13 * 60)
    }

    /// « Non, j'ai bossé » : la question ne revient pas pour ce férié.
    func testAWorkedHolidayIsNotAskedAgain() throws {
        let found: ClosedHoliday = try XCTUnwrap(ClosedHolidays.find(facts: fridays(), now: boxingDay, calendar: cal).first)
        XCTAssertNotNil(ClosedHolidays.nudge(fridays(), now: boxingDay, calendar: cal))
        XCTAssertNil(ClosedHolidays.nudge(fridays(), now: boxingDay, calendar: cal, worked: [HolidayWorkedAnswers.id(found.day)]))
    }
}
