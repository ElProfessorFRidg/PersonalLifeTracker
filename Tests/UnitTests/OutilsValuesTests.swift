import XCTest
@testable import PersonalLifeTracker

/// Valeurs des favoris d'Outils. Le 16 novembre 2026 est un lundi. Résultats attendus calculés à la main.
final class OutilsValuesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func nov18(_ hour: Int) -> Date { return makeDate(cal, 2026, 11, 18, hour, 0) }

    private func workFacts() -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.base = .exact
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 13, hourlyGross: 12)]
        facts.sessions = [
            SessionFact(start: nov16(14, 0), end: nov16(17, 0)),
            SessionFact(start: nov17(9, 0), end: nov17(11, 0), isConfirmed: false)
        ]
        facts.shifts = [ShiftFact(start: nov18(18), end: nov18(21))]
        return facts
    }

    func testContractHoursLeavesUnconfirmedOut() {
        let value: OutilsValue? = OutilsValues.contractHours(facts: workFacts(), now: nov17(20, 0), calendar: cal)
        XCTAssertEqual(value, OutilsValue(text: "3 h", caption: "sur 13 h, 1 à confirmer", activity: .work, done: 180, planned: 180, target: 780))
    }

    func testRotationShowsThisWeeksLetter() {
        func week(_ hour: Int) -> [HorSlot] { return [HorSlot(day: 0, startMinutes: hour * 60, endMinutes: (hour + 5) * 60)] }
        let two: HorRotation = HorRotation(anchor: makeDate(cal, 2026, 11, 9, 0, 0), weeks: [week(8), week(14)])
        XCTAssertEqual(OutilsValues.rotation(facts: workFacts(), saved: two, now: nov17(20, 0), calendar: cal), OutilsValue(text: "B", caption: "cette semaine", activity: .work))
        XCTAssertNil(OutilsValues.rotation(facts: workFacts(), saved: HorRotation(anchor: nov18(0), weeks: []), now: nov17(20, 0), calendar: cal))
    }

    /// Un seul jour confirmé ce mois-ci : 10 km aller, 0,50 € du km.
    func testTravelShowsTheMonth() {
        func value(_ data: ArgentTravelData) -> OutilsValue? {
            return OutilsValues.travel(data, facts: workFacts(), now: nov17(20, 0), calendar: cal) { (amount: Double) -> String in "\(Int(amount)) €" }
        }
        XCTAssertEqual(value(ArgentTravelData(mode: .car, oneWayKm: 10, costPerKm: 0.5)), OutilsValue(text: "10 €", caption: "de trajets ce mois"))
        XCTAssertNil(value(ArgentTravelData(mode: .car, oneWayKm: 0, costPerKm: 0.5)))
        XCTAssertNil(value(ArgentTravelData(mode: .walk, oneWayKm: 2, costPerKm: 0)))
    }

    func testTipsShowTheMonthThenTheLastOne() {
        func value(_ tips: [Tip]) -> OutilsValue? {
            return OutilsValues.tips(tips, now: nov17(20, 0), calendar: cal) { (amount: Double) -> String in "\(Int(amount)) €" }
        }
        let october: Tip = Tip(date: makeDate(cal, 2026, 10, 30, 22, 0), cents: 2_500)
        XCTAssertEqual(value([october, Tip(date: nov16(17, 0), cents: 800)]), OutilsValue(text: "8 €", caption: "de pourboires ce mois"))
        XCTAssertEqual(value([october])?.caption, "de pourboires le mois dernier")
        XCTAssertNil(value([]))
    }

    func testEmptyTileSaysWhatIsMissing() {
        var facts: AppFacts = AppFacts()
        let now: Date = nov17(20, 0)
        func missing(_ id: String, rate: Bool = false, classes: Bool = false) -> String? {
            return OutilsValues.missing(id, facts: facts, hasRate: rate, hasClasses: classes, now: now, calendar: cal)
        }
        XCTAssertEqual(missing("pay"), "Ajoute ton taux")
        XCTAssertEqual(missing("contract_hours"), "Ajoute ton contrat")
        XCTAssertEqual(missing("school_timetable"), "Ajoute tes cours")
        XCTAssertNil(missing("pay", rate: true))
        XCTAssertNil(missing("school_timetable", classes: true))
        XCTAssertNil(missing("leave"))
        facts = workFacts()
        XCTAssertNil(missing("contract_hours"))
    }

    func testNoContractMeansNoValue() {
        var facts: AppFacts = workFacts()
        facts.contracts = []
        XCTAssertNil(OutilsValues.contractHours(facts: facts, now: nov17(20, 0), calendar: cal))
    }

    func testPayIsNetOfConfirmedHours() {
        let facts: AppFacts = workFacts()
        var config: ArgentConfig = ArgentConfig()
        config.netRatio = Decimal(80) / 100
        let job: ArgentJob = ArgentJob.from(facts: facts, now: nov17(20, 0), calendar: cal)
        // 3 h à 12 € : 36 € brut, 28,80 € net à 80 %.
        let value: OutilsValue? = OutilsValues.pay(facts: facts, config: config, job: job, now: nov17(20, 0), calendar: cal,
                                                   money: { (amount: Double) -> String in "\(Int((amount * 100).rounded())) c" })
        XCTAssertEqual(value?.text, "≈ 2880 c")
        XCTAssertEqual(value?.caption, "net ce mois")
    }

    func testPayWithoutRateOrHoursIsNil() {
        var facts: AppFacts = workFacts()
        facts.contracts[0].hourlyGross = nil
        let noRate: ArgentJob = ArgentJob.from(facts: facts, now: nov17(20, 0), calendar: cal)
        XCTAssertNil(OutilsValues.pay(facts: facts, config: ArgentConfig(), job: noRate, now: nov17(20, 0), calendar: cal, money: { "\($0)" }))
        facts = workFacts()
        facts.sessions = []
        let noHours: ArgentJob = ArgentJob.from(facts: facts, now: nov17(20, 0), calendar: cal)
        XCTAssertNil(OutilsValues.pay(facts: facts, config: ArgentConfig(), job: noHours, now: nov17(20, 0), calendar: cal, money: { "\($0)" }))
    }

    func testNextClassSkipsTheOneAlreadyStarted() {
        let classes: [ClassSlot] = [
            ClassSlot(subject: "Physique", start: nov16(10, 0), end: nov16(12, 0), placeUID: nil),
            ClassSlot(subject: "Maths", start: nov17(8, 0), end: nov17(10, 0), placeUID: nil)
        ]
        let value: OutilsValue? = OutilsValues.nextClass(classes, now: nov16(11, 0), calendar: cal)
        XCTAssertEqual(value?.text, "08:00")
        XCTAssertEqual(value?.caption, "demain, Maths")
        XCTAssertNil(OutilsValues.nextClass(classes, now: nov17(9, 0), calendar: cal))
    }

    func testEndOfDayFollowsThePlanning() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: nov16(18, 0), end: nil)]
        XCTAssertNil(OutilsValues.endOfDay(facts: facts, now: nov16(20, 0), calendar: cal))
        facts.shifts = [ShiftFact(start: nov16(18, 0), end: nov16(21, 0))]
        let value: OutilsValue? = OutilsValues.endOfDay(facts: facts, now: nov16(20, 0), calendar: cal)
        XCTAssertEqual(value, OutilsValue(text: "21:00", caption: "fin prévue", activity: .work, done: 120, target: 180))
        XCTAssertNil(OutilsValues.endOfDay(facts: facts, now: nov16(21, 30), calendar: cal))
    }

    func testFreeSlotsAndNextWeekLoad() {
        XCTAssertNil(OutilsValues.freeSlots([]))
        XCTAssertEqual(OutilsValues.freeSlots([[.free, .busy, .rather], [.free, .free, .busy]])?.text, "3")
        XCTAssertEqual(OutilsValues.freeSlots([[.free, .busy, .busy]])?.caption, "moment libre la semaine prochaine")
        var facts: AppFacts = AppFacts()
        XCTAssertNil(OutilsValues.nextWeekLoad(facts: facts, now: nov16(12, 0), calendar: cal))
        facts.shifts = [
            ShiftFact(start: nov18(14), end: nov18(17)),
            ShiftFact(start: makeDate(cal, 2026, 11, 24, 14, 0), end: makeDate(cal, 2026, 11, 24, 18, 30)),
            ShiftFact(start: makeDate(cal, 2026, 11, 25, 8, 0), end: makeDate(cal, 2026, 11, 25, 12, 0), activity: .education)
        ]
        XCTAssertEqual(OutilsValues.nextWeekLoad(facts: facts, now: nov16(12, 0), calendar: cal)?.text, "8 h 30", "taf et cours, comme l'écran")
    }

    func testNextLeaveIgnoresPastOnes() {
        var facts: AppFacts = AppFacts()
        facts.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 11, 2, 0, 0), endDay: makeDate(cal, 2026, 11, 3, 0, 0))]
        XCTAssertNil(OutilsValues.nextLeave(facts: facts, now: nov16(12, 0), calendar: cal))
        facts.leaves.append(LeaveFact(startDay: nov16(0, 0), endDay: nov17(0, 0)))
        XCTAssertEqual(OutilsValues.nextLeave(facts: facts, now: nov17(12, 0), calendar: cal)?.text, "En cours")
        XCTAssertEqual(OutilsValues.nextLeave(facts: facts, now: makeDate(cal, 2026, 11, 15, 12, 0), calendar: cal)?.caption, "prochain congé")
    }

    func testNextHolidayPayDayAndContractEnd() {
        let now: Date = nov17(20, 0)
        XCTAssertEqual(OutilsValues.nextHoliday(now: now, calendar: cal), OutilsValue(text: "38 jours", caption: "Noël"))
        XCTAssertEqual(OutilsValues.nextHoliday(now: makeDate(cal, 2026, 12, 24, 9, 0), calendar: cal)?.text, "Demain")
        XCTAssertNil(OutilsValues.nextHoliday(now: makeDate(cal, 2026, 8, 20, 9, 0), calendar: cal))
        XCTAssertNil(OutilsValues.payDay(rule: nil, now: now, calendar: cal))
        var facts: AppFacts = workFacts()
        XCTAssertNil(OutilsValues.contractEnd(facts: facts, now: now, calendar: cal))
        facts.contracts[0].end = makeDate(cal, 2026, 11, 30, 0, 0)
        XCTAssertEqual(OutilsValues.contractEnd(facts: facts, now: now, calendar: cal), OutilsValue(text: "13 jours", caption: "fin de contrat", activity: .work))
    }

    func testTheTimetableSaysWhenHolidaysEnd() {
        let all: [SchoolBreak] = [SchoolBreak(id: "noel", name: "Noël", zone: "all", startDay: "2026-12-19", endDay: "2027-01-03", isCustom: true)]
        XCTAssertEqual(OutilsValues.backToSchool(all, zone: nil, now: makeDate(cal, 2026, 12, 25, 9, 0), calendar: cal),
                       OutilsValue(text: "4 janv.", caption: "fin des vacances", activity: .education))
        XCTAssertNil(OutilsValues.backToSchool(all, zone: nil, now: makeDate(cal, 2027, 1, 4, 9, 0), calendar: cal))
    }

    func testSchoolBreakSwapsAndExtraTime() {
        let all: [SchoolBreak] = [SchoolBreak(id: "noel", name: "Noël", zone: "all", startDay: "2026-12-19", endDay: "2027-01-03", isCustom: true)]
        XCTAssertEqual(OutilsValues.schoolBreak(all, zone: nil, now: makeDate(cal, 2026, 12, 9, 9, 0), calendar: cal), OutilsValue(text: "10 jours", caption: "Noël", activity: .education))
        XCTAssertEqual(OutilsValues.schoolBreak(all, zone: nil, now: makeDate(cal, 2026, 12, 25, 9, 0), calendar: cal)?.caption, "fin des vacances")
        XCTAssertNil(OutilsValues.schoolBreak(all, zone: nil, now: makeDate(cal, 2026, 8, 1, 9, 0), calendar: cal))
        let now: Date = nov17(20, 0)
        let took: EchSwap = EchSwap(date: now, person: "Léa", direction: .took, minutes: 300)
        let gave: EchSwap = EchSwap(date: now, person: "Tom", direction: .gave, minutes: 180)
        XCTAssertNil(OutilsValues.swaps([]))
        XCTAssertEqual(OutilsValues.swaps([took, gave]), OutilsValue(text: "2 h", caption: "qu'on te doit", activity: .work))
        XCTAssertEqual(OutilsValues.swaps([gave]), OutilsValue(text: "3 h", caption: "à rendre", activity: .work))
        XCTAssertNil(OutilsValues.extraTime([], now: now, calendar: cal))
        XCTAssertEqual(OutilsValues.extraTime([CTExtraEntry(date: now, label: "Briefing", minutes: 60)], now: now, calendar: cal)?.caption, "en plus ce mois-ci")
        XCTAssertEqual(OutilsValues.extraTime([CTExtraEntry(date: makeDate(cal, 2026, 9, 1, 9, 0), label: "Briefing", minutes: 120, paid: "no")], now: now, calendar: cal),
                       OutilsValue(text: "2 h", caption: "pas payées", activity: .work))
    }

    func testMonthEndHolidayAndExam() {
        let now: Date = nov17(20, 0)
        var facts: AppFacts = workFacts()
        XCTAssertEqual(OutilsValues.monthEnd(facts: facts, now: now, calendar: cal)?.text, "encore 3 h")
        XCTAssertEqual(OutilsValues.monthEnd(facts: facts, now: nov18(19), calendar: cal)?.text, "encore 2 h", "la fin du service en cours compte")
        XCTAssertNil(OutilsValues.monthEnd(facts: facts, now: nov18(21), calendar: cal))
        XCTAssertNil(OutilsValues.workedHoliday(facts: facts, now: now, calendar: cal))
        facts.shifts.append(ShiftFact(start: makeDate(cal, 2026, 12, 25, 8, 0), end: makeDate(cal, 2026, 12, 25, 12, 0)))
        XCTAssertNil(OutilsValues.workedHoliday(facts: facts, now: now, calendar: cal))
        XCTAssertEqual(OutilsValues.workedHoliday(facts: facts, now: makeDate(cal, 2026, 12, 1, 8, 0), calendar: cal)?.caption, "férié au taf")
        XCTAssertEqual(OutilsValues.exam(nov18(9), now: now, calendar: cal)?.text, "Demain")
        XCTAssertNil(OutilsValues.exam(nil, now: now, calendar: cal))
        XCTAssertNil(OutilsValues.exam(nov16(9, 0), now: now, calendar: cal))
    }

    func testToConfirm() {
        XCTAssertEqual(OutilsValues.toConfirm(facts: workFacts())?.text, "1")
        XCTAssertNil(OutilsValues.toConfirm(facts: AppFacts()))
    }

    func testFeaturedTool() {
        let value: OutilsValue = OutilsValue(text: "1", caption: "")
        let all: [String: OutilsValue] = ["pay": value, "contract_hours": value, "school_timetable": value, "leave": value]
        let pinned: [String] = ["leave", "pay", "contract_hours", "school_timetable"]
        let now: Date = nov16(20, 0)
        XCTAssertEqual(OutilsValues.featured(pinned: pinned, values: all, isRunning: false, nextClass: nov17(8, 0), now: now), "school_timetable")
        XCTAssertEqual(OutilsValues.featured(pinned: pinned, values: all, isRunning: false, nextClass: nov17(14, 0), now: now), "contract_hours")
        XCTAssertEqual(OutilsValues.featured(pinned: ["leave", "pay"], values: all, isRunning: false, nextClass: nil, now: now), "pay")
        XCTAssertEqual(OutilsValues.featured(pinned: ["leave"], values: all, isRunning: false, nextClass: nil, now: now), "leave")
        XCTAssertNil(OutilsValues.featured(pinned: ["glossary"], values: all, isRunning: false, nextClass: nil, now: now))
        // Premier jour, tout est vide : rien en grand.
        XCTAssertNil(OutilsValues.featured(pinned: pinned, values: all, isRunning: false, nextClass: nil, isNew: true, now: now))
        // Une session sans fin connue n'a pas de valeur : on garde le choix normal.
        XCTAssertEqual(OutilsValues.featured(pinned: pinned, values: all, isRunning: true, nextClass: nil, now: now), "contract_hours")
        var running: [String: OutilsValue] = all
        running["end_of_day_countdown"] = value
        XCTAssertEqual(OutilsValues.featured(pinned: pinned, values: running, isRunning: true, nextClass: nil, now: now), "end_of_day_countdown")
    }

    func testDaysInARowLeaveHolidaysOut() {
        var facts: AppFacts = workFacts()
        XCTAssertEqual(OutilsValues.daysInARow(facts: facts, now: nov17(20, 0), calendar: cal)?.text, "3 jours")
        facts.leaves = [LeaveFact(startDay: nov18(0), endDay: nov18(0))]
        XCTAssertEqual(OutilsValues.daysInARow(facts: facts, now: nov17(20, 0), calendar: cal)?.text, "2 jours")
        facts.sessions = []
        XCTAssertNil(OutilsValues.daysInARow(facts: facts, now: nov17(20, 0), calendar: cal))
    }

    func testSavingsExpensesAndExperience() {
        XCTAssertNil(OutilsValues.savings([]))
        let goals: [ArgentGoal] = [ArgentGoal(name: "Permis", targetCents: 100_000, savedCents: 40_000),
                                   ArgentGoal(name: "Vélo", targetCents: 20_000, savedCents: 25_000)]
        XCTAssertEqual(OutilsValues.savings(goals)?.text, "50\u{00A0}%")
        let spent: [ArgentExpense] = [ArgentExpense(date: nov16(12, 0), cents: 1200, category: "Repas", reimbursedCents: 200),
                                      ArgentExpense(date: makeDate(cal, 2026, 10, 2, 12, 0), cents: 900, category: "Repas")]
        XCTAssertEqual(OutilsValues.expenses(spent, now: nov17(20, 0), calendar: cal, money: { "\(Int($0)) €" })?.text, "10 €")
        XCTAssertNil(OutilsValues.expenses([], now: nov17(20, 0), calendar: cal, money: { "\($0)" }))
        XCTAssertEqual(OutilsValues.experience(facts: workFacts(), now: nov17(20, 0), calendar: cal)?.text, "3\u{00A0}h")
    }

    func testWakeSaysTheHourAndTheDay() {
        XCTAssertNil(OutilsValues.wake(nil, now: nov17(20, 0), calendar: cal))
        XCTAssertNil(OutilsValues.wake(nov17(7, 0), now: nov17(20, 0), calendar: cal))
        XCTAssertEqual(OutilsValues.wake(nov18(7), now: nov17(20, 0), calendar: cal), OutilsValue(text: "07:00", caption: "demain"))
    }
}
