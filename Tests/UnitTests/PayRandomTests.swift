import XCTest
@testable import PersonalLifeTracker

/// Des mois tirés au hasard (toujours les mêmes), comparés à un calcul naïf minute par minute.
final class PayRandomTests: XCTestCase {

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 33)
        }
    }

    private struct Key: Hashable {
        let category: PayCategory
        let band: Int?
        let percent: Decimal
        let rate: Decimal
    }

    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        c.locale = Locale(identifier: "fr_FR")
        c.firstWeekday = 2
        return c
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        return cal.date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// Sessions sans chevauchement, à la minute, avec parfois une pause et une nuit après minuit.
    private func sessions(from start: Date, days: Int, dice: inout Dice) -> [PaySessionInput] {
        var out: [PaySessionInput] = []
        var cursor: Date = start
        let end: Date = cal.date(byAdding: .day, value: days, to: start)!
        while cursor < end {
            let begin: Date = cursor.addingTimeInterval(Double(Int.random(in: 30...1_800, using: &dice) * 60))
            let stop: Date = begin.addingTimeInterval(Double(Int.random(in: 5...660, using: &dice) * 60))
            var pauses: [BreakInterval] = []
            if Bool.random(using: &dice) {
                let from: Date = begin.addingTimeInterval(Double(Int.random(in: 0...300, using: &dice) * 60))
                pauses.append(BreakInterval(start: from, end: from.addingTimeInterval(Double(Int.random(in: 1...60, using: &dice) * 60))))
            }
            out.append(PaySessionInput(start: begin, end: stop, unpaid: pauses))
            cursor = stop
        }
        return out
    }

    private func rules(_ dice: inout Dice) -> ConventionRules {
        let bands: [PackOvertimeBand] = Bool.random(using: &dice)
            ? [PackOvertimeBand(overMinutes: 480, percent: 25), PackOvertimeBand(overMinutes: nil, percent: 50)]
            : [PackOvertimeBand(overMinutes: nil, percent: 10)]
        return ConventionRules(night: PackNightRule(startMinute: [20, 21, 22].randomElement(using: &dice)! * 60, endMinute: [5, 6].randomElement(using: &dice)! * 60,
                                                    percent: 20, source: "t"),
                               sunday: PackPercentRule(percent: 30, source: "t"),
                               publicHoliday: PackHolidayRule(scope: PackHolidayRule.scopeAll, percent: 100, source: "t"),
                               overtime: PackOvertimeRule(weeklyThresholdMinutes: [600, 1_200, 2_100].randomElement(using: &dice)!, bands: bands, source: "t"),
                               cumulation: Bool.random(using: &dice) ? "sum" : "highest")
    }

    /// Le même calcul, sans aucune astuce : chaque minute est classée seule.
    private func naive(_ list: [PaySessionInput], rules: ConventionRules, rates: [PayRateEntry], from: Date, to: Date) -> [Key: Int] {
        var week: [Date: Int] = [:]
        var out: [Key: Int] = [:]
        for s in list {
            var minute: Date = s.start
            while minute < s.end! {
                defer { minute = minute.addingTimeInterval(60) }
                if s.unpaid.contains(where: { $0.start <= minute && minute < $0.end! }) { continue }
                let monday: Date = PayRules.weekStart(of: minute, calendar: cal)
                let before: Int = week[monday] ?? 0
                week[monday] = before + 1
                if minute < from || minute >= to { continue }
                let kind = PayRules.classify(at: minute, rules: rules, calendar: cal)
                var band: Int? = nil
                if let over = rules.overtime, before >= over.weeklyThresholdMinutes {
                    band = over.bands.firstIndex(where: { $0.overMinutes == nil || before - over.weeklyThresholdMinutes < $0.overMinutes! })
                }
                let extra: Decimal? = band.map { Decimal(rules.overtime!.bands[$0].percent) }
                let percent: Decimal = extra.map { rules.cumulationMode == .sum ? kind.percent + $0 : max(kind.percent, $0) } ?? kind.percent
                guard percent > 0, let rate = PayCalculator.rate(on: minute, rates: rates, calendar: cal) else { continue }
                out[Key(category: kind.category, band: band, percent: percent, rate: rate), default: 0] += 60
            }
        }
        return out
    }

    func testMajorationsMatchANaiveMinuteByMinuteCount() {
        // Les changements d'heure, Pâques, Noël et mai.
        let months: [(Int, Int)] = [(2026, 10), (2027, 3), (2026, 12), (2027, 5), (2027, 1)]
        for seed in 0..<15 {
            var dice: Dice = Dice(state: UInt64(seed) &* 7919 &+ 1)
            let (year, month) = months[seed % months.count]
            let from: Date = date(year, month, 1)
            let to: Date = cal.date(byAdding: .month, value: 1, to: from)!
            let list: [PaySessionInput] = sessions(from: cal.date(byAdding: .day, value: -9, to: from)!, days: 44, dice: &dice)
            let set: ConventionRules = rules(&dice)
            let rates: [PayRateEntry] = [PayRateEntry(effectiveDate: date(2026, 1, 1), hourlyGross: 12), PayRateEntry(effectiveDate: date(year, month, 14), hourlyGross: 13)]
            let detail: PayDetailResult = PayCalculator.monthDetail(year: year, month: month, sessions: list, rates: rates, base: .exact, netRatio: 78, rules: set,
                                                                    premiums: [], now: date(2028, 1, 1), calendar: cal)
            var got: [Key: Int] = [:]
            for l in detail.rules.lines { got[Key(category: l.category, band: l.band, percent: l.percent, rate: l.hourlyGross), default: 0] += l.seconds }
            XCTAssertEqual(got, naive(list, rules: set, rates: rates, from: from, to: to), "tirage \(seed)")
            XCTAssertEqual(detail.grossCents, detail.baseGrossCents + detail.rules.majorationCents)
        }
    }

    func testEveryScreenCountsTheSameSeconds() {
        for seed in 0..<40 {
            for base in [CalculationBase.exact, .fullHours] {
                var dice: Dice = Dice(state: UInt64(seed) &* 104_729 &+ 3)
                let from: Date = date(2026, 1 + seed % 12, 1)
                let to: Date = cal.date(byAdding: .month, value: 1, to: from)!
                let list: [PaySessionInput] = sessions(from: cal.date(byAdding: .day, value: -9, to: from)!, days: 44, dice: &dice)
                let now: Date = date(2028, 1, 1)
                let detail: PayDetailResult = PayCalculator.monthDetail(year: 2026, month: 1 + seed % 12, sessions: list,
                                                                        rates: [PayRateEntry(effectiveDate: date(2025, 1, 1), hourlyGross: 12)], base: base, netRatio: 78,
                                                                        rules: rules(&dice), premiums: [], now: now, calendar: cal)
                XCTAssertEqual(detail.month.retainedSeconds, detail.rules.totalSeconds, "tirage \(seed), \(base)")
                XCTAssertEqual(detail.month.days.reduce(0) { $0 + $1.retainedSeconds }, detail.month.retainedSeconds)
                let sheet: HoursStatement = HoursStatementBuilder.build(year: 2026, month: 1 + seed % 12, sessions: list, base: base, rules: ConventionRules(),
                                                                       employerName: "", packName: "", now: now, calendar: cal)
                XCTAssertEqual(sheet.totalSeconds, detail.month.retainedSeconds, "relevé, tirage \(seed), \(base)")
                // Deux moitiés de mois font le mois.
                let middle: Date = cal.date(byAdding: .day, value: 13, to: from)!
                let halves: Int = [DateInterval(start: from, end: middle), DateInterval(start: middle, end: to)].reduce(0) { (sum: Int, part: DateInterval) -> Int in
                    return sum + PayCalculator.month(year: 2026, month: 1, sessions: list, rates: [], base: base, netRatio: 78, period: part, now: now, calendar: cal).retainedSeconds
                }
                XCTAssertEqual(halves, detail.month.retainedSeconds, "moitiés, tirage \(seed), \(base)")
            }
        }
    }

    func testStatsPayContractAndBilansAgreeOnTheSameWeeksAndMonths() {
        for seed in 0..<20 {
            for base in [CalculationBase.exact, .fullHours] {
                var dice: Dice = Dice(state: UInt64(seed) &* 15_485_863 &+ 5)
                let from: Date = date(2026, 1 + seed % 11, 1)
                let list: [PaySessionInput] = sessions(from: from, days: 60, dice: &dice).map { (s: PaySessionInput) -> PaySessionInput in
                    // Le GPS donne des secondes : c'est là que les arrondis s'additionnent.
                    PaySessionInput(start: s.start.addingTimeInterval(Double(Int.random(in: 0...59, using: &dice))),
                                    end: s.end!.addingTimeInterval(Double(Int.random(in: 0...59, using: &dice))), unpaid: s.unpaid)
                }
                let now: Date = date(2028, 1, 1)
                var facts: AppFacts = AppFacts()
                facts.base = base
                facts.sessions = list.map { SessionFact(start: $0.start, end: $0.end, unpaid: $0.unpaid) }
                let inputs: [DaySessionInput] = list.map { DaySessionInput(id: $0.id, start: $0.start, end: $0.end, activity: .work, chosenStart: nil, chosenEnd: nil, unpaid: $0.unpaid) }
                let month: DateInterval = FactPeriods.month(from, calendar: cal)
                let shown: Int = facts.minutes(in: month, activity: .work, now: now, calendar: cal)
                XCTAssertEqual(StatsAggregator.aggregate(period: .month, reference: from, inputs: inputs, base: base, now: now, calendar: cal).workSeconds / 60, shown)
                XCTAssertEqual(PayCalculator.month(year: 2026, month: 1 + seed % 11, sessions: list, rates: [], base: base, netRatio: 78, now: now, calendar: cal).retainedSeconds / 60, shown)
                XCTAssertEqual(ContratWork.totals(facts: facts, placeMemory: [:], in: month, now: now, calendar: cal).reduce(0) { $0 + $1.minutes }, shown)
                let week: DateInterval = FactPeriods.week(cal.date(byAdding: .day, value: 16, to: from)!, calendar: cal)
                let report: ContractHoursReport = ContractHoursBalance.report(contract: HoursContractInput(weeklyMinutes: 780, start: from, end: nil),
                                                                              sessions: ContractHoursInputs.sessions(facts.sessions, base: base, now: now, calendar: cal),
                                                                              planned: [], today: now, rule: .unknown, calendar: cal)
                let line: Int? = report.weeks.first(where: { $0.weekStart == week.start })?.doneMinutes
                XCTAssertEqual(line, facts.minutes(in: week, activity: .work, now: now, calendar: cal), "semaine, tirage \(seed), \(base)")
            }
        }
    }

    func testAShiftPastMidnightIsOneDayAndOneEvening() {
        let start: Date = cal.date(bySettingHour: 20, minute: 0, second: 0, of: date(2026, 11, 13))!
        let list: [PaySessionInput] = [PaySessionInput(start: start, end: start.addingTimeInterval(6 * 3_600),
                                                       unpaid: [BreakInterval(start: start.addingTimeInterval(4.25 * 3_600), end: start.addingTimeInterval(4.5 * 3_600))])]
        func cents(_ frequency: PremiumFrequency, _ condition: PremiumCondition) -> Int {
            let one: PayPremium = PayPremium(employerKey: "e", name: "Prime", amountCents: 500, frequency: frequency, condition: condition, eveningStartMinute: 21 * 60)
            return PayCalculator.monthDetail(year: 2026, month: 11, sessions: list, rates: [], base: .exact, netRatio: 78, rules: ConventionRules(), premiums: [one],
                                             now: date(2026, 12, 1), calendar: cal).premiums.grossCents
        }
        XCTAssertEqual(cents(.perDay, .none), 500)
        XCTAssertEqual(cents(.perDay, .evening), 500)
        XCTAssertEqual(cents(.perSession, .evening), 500)
        // De 21 h à 2 h, moins un quart d'heure de pause.
        XCTAssertEqual(cents(.perHour, .evening), 2_375)
        XCTAssertEqual(cents(.perHour, .none), 2_875)
    }
}
