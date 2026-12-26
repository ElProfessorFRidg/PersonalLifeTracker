import XCTest
@testable import PersonalLifeTracker

final class SickPayTests: XCTestCase {

    private let cal: Calendar = TestCalendar.paris

    /// 13 h par semaine à 12,51 €, une session chaque samedi et dimanche depuis septembre.
    private func facts(weeks: Int = 16, kind: ContractKind = .cdi, start: Date? = nil) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(kind: kind, start: start ?? makeDate(cal, 2025, 9, 1, 0, 0), weeklyHours: 13, hourlyGross: 12.51)]
        let last: Date = makeDate(cal, 2026, 12, 19, 9, 0)
        facts.sessions = (0..<weeks).flatMap { (back: Int) -> [SessionFact] in
            guard let day = cal.date(byAdding: .day, value: -7 * back, to: last), let next = cal.date(byAdding: .day, value: 1, to: day) else { return [] }
            return [SessionFact(activity: .work, start: day, end: day.addingTimeInterval(7 * 3600)),
                    SessionFact(activity: .work, start: next, end: next.addingTimeInterval(6 * 3600))]
        }.sorted { $0.start < $1.start }
        return facts
    }

    private func pay(_ facts: AppFacts, _ from: Date, _ to: Date) -> SickPay? {
        let now: Date = from.addingTimeInterval(9 * 3600)
        return SickPay.of(from: from, to: to, facts: facts, job: ArgentJob.from(facts: facts, now: now, calendar: cal), config: ArgentConfig(), now: now, calendar: cal)
    }

    /// Septembre, octobre, novembre : 13 week-ends ou presque, plus de 150 h.
    func testThreeWaitingDaysThenHalfPay() throws {
        let mine: AppFacts = facts()
        let ill: SickPay = try XCTUnwrap(pay(mine, makeDate(cal, 2026, 12, 21, 0, 0), makeDate(cal, 2026, 12, 27, 0, 0)))
        XCTAssertEqual(ill.paidDays, 4)
        XCTAssertTrue(ill.hasHours)
        XCTAssertEqual(ill.sendBy, makeDate(cal, 2026, 12, 23, 0, 0))
        let gross: Int = [9, 10, 11].reduce(0) { (sum: Int, month: Int) -> Int in
            let period: DateInterval = DateInterval(start: makeDate(cal, 2026, month, 1, 0, 0), end: makeDate(cal, 2026, month + 1, 1, 0, 0))
            let job: ArgentJob = ArgentJob.from(facts: mine, now: makeDate(cal, 2026, 12, 21, 9, 0), calendar: cal)
            return sum + ArgentMonthlyPay.estimate(job: job, config: ArgentConfig(), base: mine.base, interval: period, now: makeDate(cal, 2026, 12, 21, 9, 0), calendar: cal).grossCents
        }
        XCTAssertGreaterThan(gross, 150_000)
        // Le premier week-end suivi est celui du 5 septembre : les quatre jours d'avant comptent au contrat.
        XCTAssertEqual(Double(ill.dayCents), Double(gross) / 182.5, accuracy: 60)
        XCTAssertEqual(ill.totalCents, ill.dayCents * 4)
        XCTAssertFalse(ill.hasTopUp)
    }

    /// L'exemple de service-public : 2 000 € par mois donnent 32,87 € ; au-delà de 1,4 SMIC, 42,97 € en décembre 2026 et 43,67 € en janvier 2027.
    func testCeilingMatchesTheOfficialAmounts() throws {
        var rich: AppFacts = facts(weeks: 0)
        rich.contracts[0].weeklyHours = 35
        rich.contracts[0].hourlyGross = 40
        XCTAssertEqual(pay(rich, makeDate(cal, 2026, 12, 7, 0, 0), makeDate(cal, 2026, 12, 7, 0, 0))?.dayCents, 4297)
        XCTAssertEqual(pay(rich, makeDate(cal, 2027, 1, 4, 0, 0), makeDate(cal, 2027, 1, 4, 0, 0))?.dayCents, 4367)
    }

    /// L'app vient d'arriver : tes heures de contrat remplacent ce qu'elle n'a pas vu.
    func testANewAppUsesTheContract() throws {
        let ill: SickPay = try XCTUnwrap(pay(facts(weeks: 1), makeDate(cal, 2026, 12, 21, 0, 0), makeDate(cal, 2026, 12, 21, 0, 0)))
        XCTAssertTrue(ill.hasHours)
        XCTAssertEqual(ill.paidDays, 0)
        XCTAssertGreaterThan(ill.dayCents, 1_000)
        let young: SickPay = try XCTUnwrap(pay(facts(weeks: 1, start: makeDate(cal, 2026, 12, 7, 0, 0)), makeDate(cal, 2026, 12, 21, 0, 0), makeDate(cal, 2026, 12, 21, 0, 0)))
        XCTAssertFalse(young.hasHours)
        XCTAssertEqual(young.dayCents, 0)
    }

    /// Une prolongation, ou une reprise de deux jours : pas trois nouveaux jours sans rien.
    func testAFollowUpKeepsCounting() throws {
        var mine: AppFacts = facts()
        mine.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 12, 14, 0, 0), endDay: makeDate(cal, 2026, 12, 18, 0, 0), kind: "sick")]
        XCTAssertEqual(pay(mine, makeDate(cal, 2026, 12, 21, 0, 0), makeDate(cal, 2026, 12, 22, 0, 0))?.paidDays, 2)
        XCTAssertEqual(pay(mine, makeDate(cal, 2026, 12, 22, 0, 0), makeDate(cal, 2026, 12, 23, 0, 0))?.paidDays, 0)
    }

    func testPlannedShiftsAreTheLoss() throws {
        var mine: AppFacts = facts()
        mine.shifts = [ShiftFact(start: makeDate(cal, 2026, 12, 23, 18, 0), end: makeDate(cal, 2026, 12, 23, 21, 0), activity: .work)]
        let before: SickPay = try XCTUnwrap(pay(mine, makeDate(cal, 2026, 12, 21, 0, 0), makeDate(cal, 2026, 12, 29, 0, 0)))
        XCTAssertEqual(before.lostMinutes, 180)
        XCTAssertEqual(before.lostCents, 3753)
        XCTAssertTrue(before.hasTopUp)
        mine.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 12, 21, 0, 0), endDay: makeDate(cal, 2026, 12, 29, 0, 0), kind: "sick")]
        XCTAssertEqual(pay(mine, makeDate(cal, 2026, 12, 21, 0, 0), makeDate(cal, 2026, 12, 29, 0, 0))?.lostMinutes, 180)
    }

    func testAnInternshipHasNoSickPay() {
        XCTAssertNil(pay(facts(kind: .stage), makeDate(cal, 2026, 12, 21, 0, 0), makeDate(cal, 2026, 12, 25, 0, 0)))
    }

    func testTheReminderLastsTwoDays() {
        var mine: AppFacts = facts()
        mine.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 12, 21, 0, 0), endDay: makeDate(cal, 2026, 12, 27, 0, 0), kind: "sick")]
        XCTAssertEqual(SickPay.nudge(mine, now: makeDate(cal, 2026, 12, 21, 10, 0), calendar: cal)?.title, "Envoie ton arrêt avant mercredi 23 décembre")
        XCTAssertEqual(SickPay.nudge(mine, now: makeDate(cal, 2026, 12, 23, 10, 0), calendar: cal)?.title, "Envoie ton arrêt aujourd'hui")
        XCTAssertNil(SickPay.nudge(mine, now: makeDate(cal, 2026, 12, 24, 10, 0), calendar: cal))
    }

    private func hurt(_ facts: AppFacts, _ from: Date, _ to: Date) throws -> SickPay {
        let now: Date = from.addingTimeInterval(9 * 3600)
        return try XCTUnwrap(SickPay.of(from: from, to: to, isAccident: true, facts: facts, job: ArgentJob.from(facts: facts, now: now, calendar: cal),
                                        config: ArgentConfig(), now: now, calendar: cal))
    }

    /// Service-public F175 : 1 800 € le mois d'avant donnent 59,17 € par jour, 60 % puis 80 % sans dépasser le net d'une journée (46,75 €).
    func testAnAccidentIsPaidFromTheFirstDay() throws {
        var mine: AppFacts = facts(weeks: 0, start: makeDate(cal, 2026, 11, 16, 0, 0))
        mine.contracts[0].weeklyHours = 35
        mine.contracts[0].hourlyGross = 1_800 * 12 / 52 / 35
        let short: SickPay = try hurt(mine, makeDate(cal, 2026, 12, 7, 0, 0), makeDate(cal, 2026, 12, 9, 0, 0))
        XCTAssertEqual(short.paidDays, 3)
        XCTAssertEqual(short.dayCents, 3_550, accuracy: 2)
        XCTAssertEqual(short.totalCents, short.dayCents * 3)
        XCTAssertEqual(short.sendBy, makeDate(cal, 2026, 12, 8, 0, 0))
        let long: SickPay = try hurt(mine, makeDate(cal, 2026, 12, 1, 0, 0), makeDate(cal, 2026, 12, 30, 0, 0))
        XCTAssertEqual(long.lateDays, 2)
        XCTAssertEqual(long.lateCents, 4_674, accuracy: 3)
        XCTAssertEqual(long.totalCents, 28 * long.dayCents + 2 * long.lateCents)
    }

    /// Les plafonds officiels : 240,49 € avant novembre 2026, puis 65,17 € et 86,90 €, puis 66,31 € et 88,41 € en 2027.
    func testTheAccidentCeilingDroppedInNovember() throws {
        var rich: AppFacts = facts(weeks: 0)
        rich.contracts[0].weeklyHours = 35
        rich.contracts[0].hourlyGross = 200
        func day(_ y: Int, _ m: Int) throws -> [Int] {
            let one: SickPay = try hurt(rich, makeDate(cal, y, m, 5, 0, 0), makeDate(cal, y, m, 5, 0, 0))
            return [one.dayCents, one.lateCents]
        }
        XCTAssertEqual(try day(2026, 10), [24_049, 32_066])
        XCTAssertEqual(try day(2026, 11), [6_517, 8_690])
        XCTAssertEqual(try day(2027, 1), [6_631, 8_841])
    }

    /// Le jour où tu travaillais encore reste payé par l'employeur.
    func testTheDayOfTheAccidentIsPaidByTheBoss() throws {
        let mine: AppFacts = facts()
        let from: Date = makeDate(cal, 2026, 12, 19, 0, 0)
        XCTAssertEqual(try hurt(mine, from, makeDate(cal, 2026, 12, 22, 0, 0)).paidDays, 3)
        var noted: AppFacts = mine
        noted.leaves = [LeaveFact(startDay: from, endDay: makeDate(cal, 2026, 12, 22, 0, 0), kind: "accident")]
        XCTAssertEqual(SickPay.nudge(noted, now: makeDate(cal, 2026, 12, 19, 18, 0), calendar: cal)?.moduleID, "work_messages")
        XCTAssertNil(SickPay.nudge(noted, now: makeDate(cal, 2026, 12, 21, 8, 0), calendar: cal))
    }
}
