import XCTest
@testable import PersonalLifeTracker

/// Un seul brut pour toute l'app : les récaps, « Demande-moi » et les échanges comptent les mêmes majorations que Paie.
final class WorkPayTests: XCTestCase {
    private let cal: Calendar = {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        return c
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private let employer: UUID = UUID()

    /// 8 h par semaine à 10 €, dimanche +50 %, soirée dès 21 h +20 %, heures en plus +10 % puis +25 %.
    private func facts(weekly: Double = 8, sessions: [SessionFact] = [], shifts: [ShiftFact] = [], withRules: Bool = true, hasSunday: Bool = true) -> AppFacts {
        let contract: ContractFact = ContractFact(start: at(1, 0), weeklyHours: weekly, hourlyGross: 10, employerID: employer)
        var f: AppFacts = AppFacts()
        f.base = .exact
        f.contracts = [contract]
        f.employers = [EmployerFact(id: employer, name: "Super U")]
        f.sessions = sessions
        f.shifts = shifts
        var pack: ConventionRules = ConventionRules()
        pack.night = PackNightRule(startMinute: 1260, endMinute: 360, percent: 20, source: "Test")
        if hasSunday { pack.sunday = PackPercentRule(percent: 50, source: "Test") }
        pack.overtime = PackOvertimeRule(weeklyThresholdMinutes: 2100, bands: [PackOvertimeBand(overMinutes: nil, percent: 25)], source: "Test")
        pack.complementary = PackComplementaryRule(firstPercent: 10, beyondPercent: 25, source: "Test")
        let all: ConventionPack = ConventionPack(id: "test", name: "Test", summary: "", sourceNote: "", rules: pack)
        if withRules {
            f.payRules = .given([contract.id: ConventionOverrides.effectiveRules(pack: all, overrides: ConventionRules(), weeklyMinutes: Int(weekly * 60))])
        }
        return f
    }

    private func work(_ day: Int, _ from: Int, _ to: Int) -> SessionFact {
        return SessionFact(activity: .work, start: at(day, from), end: at(day, to))
    }

    func testAMonthMatchesThePayScreen() {
        // Lundi 16, mercredi 18 jusqu'à 23 h, dimanche 22 : 5 + 5 + 4 h, pour 8 h au contrat.
        let f: AppFacts = facts(sessions: [work(16, 9, 14), work(18, 18, 23), work(22, 9, 13)])
        let month: DateInterval = FactPeriods.month(at(16, 0), calendar: cal)
        let now: Date = at(25, 12)
        let job: ArgentJob = ArgentJob.from(facts: f, now: now, calendar: cal)
        var config: ArgentConfig = ArgentConfig()
        config.rules = f.rules(for: f.contracts[0], calendar: cal) ?? ConventionRules()
        let paid: ArgentEstimate = ArgentEstimate.compute(sessions: job.sessions, rates: job.rates, config: config, base: .exact, interval: month, now: now, calendar: cal)
        XCTAssertGreaterThan(paid.majorationCents, 0)
        XCTAssertEqual(f.grossEstimate(in: month, now: now, calendar: cal) ?? 0, Double(paid.grossCents) / 100, accuracy: 0.001)
    }

    func testWithoutRulesNothingIsAdded() {
        let f: AppFacts = facts(sessions: [work(22, 9, 13)], withRules: false)
        XCTAssertEqual(f.grossEstimate(in: FactPeriods.month(at(16, 0), calendar: cal), now: at(25, 12), calendar: cal) ?? 0, 40, accuracy: 0.001)
        XCTAssertEqual(f.payNote, "sans majoration ni prime")
    }

    /// Un dimanche seul : 4 h à 10 €, +50 %.
    func testAPlannedSundayCountsItsRate() {
        let shift: ShiftFact = ShiftFact(start: at(22, 9), end: at(22, 13))
        let f: AppFacts = facts(shifts: [shift])
        XCTAssertEqual(f.gross(of: [shift], now: at(20, 12), calendar: cal) ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(facts(shifts: [shift], withRules: false).gross(of: [shift], now: at(20, 12), calendar: cal) ?? 0, 40, accuracy: 0.001)
    }

    /// 8 h déjà faites sur 8 : les 2 h de plus passent à +10 % sur le premier dixième (48 min), +25 % ensuite.
    func testAnExtraShiftSitsOnTopOfTheWeek() {
        let extra: ShiftFact = ShiftFact(start: at(20, 9), end: at(20, 11))
        let f: AppFacts = facts(sessions: [work(16, 9, 17)])
        XCTAssertEqual(f.gross(of: [extra], now: at(18, 12), calendar: cal) ?? 0, 20 + 0.8 + 3, accuracy: 0.011)
        XCTAssertEqual(f.gross(of: [extra], isAlone: true, now: at(18, 12), calendar: cal) ?? 0, 20, accuracy: 0.001)
    }

    /// Fait lundi, regardé pour le seul vendredi : le quota de la semaine compte quand même.
    func testOneDayKnowsItsWeek() {
        let f: AppFacts = facts(sessions: [work(16, 9, 17), work(20, 9, 11)])
        let friday: DateInterval = FactPeriods.day(at(20, 0), calendar: cal)
        XCTAssertEqual(f.grossEstimate(in: friday, now: at(25, 12), calendar: cal) ?? 0, 23.8, accuracy: 0.011)
    }

    func testAnUnknownSundayRateIsSaid() {
        let sunday: Date = at(22, 0)
        XCTAssertEqual(facts(hasSunday: false).dayNote(sunday, calendar: cal), "Sans majoration du dimanche : choisis la tienne dans Paie.")
        XCTAssertEqual(facts().dayNote(sunday, calendar: cal), "Majorations connues comprises, sans les primes.")
    }

    /// Le 11 novembre 2026 est un mercredi férié : le mercredi type est le suivant.
    func testATypicalDayIsNotAHoliday() {
        XCTAssertEqual(AppFacts.plainDay(3, after: at(9, 12), calendar: cal), at(18, 0))
    }

    func testEmployersCountTheirRates() {
        let f: AppFacts = facts(sessions: [work(22, 9, 13)])
        let rows: [CTEmployerTotal] = ContratWork.totals(facts: f, placeMemory: [:], in: FactPeriods.month(at(16, 0), calendar: cal), now: at(25, 12), calendar: cal)
        XCTAssertEqual(rows.first?.gross ?? 0, 60, accuracy: 0.001)
    }
}
