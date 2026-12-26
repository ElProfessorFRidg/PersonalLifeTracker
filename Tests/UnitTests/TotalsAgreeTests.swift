import XCTest
@testable import PersonalLifeTracker

/// Un hasard toujours pareil : un échec se rejoue à l'identique.
struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z: UInt64 = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Des mois inventés, toujours les mêmes : nuits, pauses, changements d'heure, heures choisies. Chaque écran doit dire le même total.
final class TotalsAgreeTests: XCTestCase {

    private let cal: Calendar = TestCalendar.paris

    private func sessions(from first: Date, to last: Date, dice: inout Dice) -> [SessionFact] {
        var list: [SessionFact] = []
        var clock: Date = first
        while clock < last {
            let start: Date = clock.addingTimeInterval(Double(Int.random(in: 1_800...216_000, using: &dice)))
            let end: Date = start.addingTimeInterval(Double(Int.random(in: 120...39_600, using: &dice)))
            var one: SessionFact = SessionFact(activity: .work, start: start, end: end)
            if Bool.random(using: &dice) {
                let cut: Date = start.addingTimeInterval(end.timeIntervalSince(start) * Double.random(in: 0...0.7, using: &dice))
                one.unpaid = [BreakInterval(start: cut, end: min(end, cut.addingTimeInterval(Double(Int.random(in: 60...3_600, using: &dice)))))]
            }
            if let choice = SessionDurations.doubtChoices(for: start, calendar: cal), Bool.random(using: &dice) {
                one.chosenStart = [choice.floor, choice.ceil, start].randomElement(using: &dice)
            }
            if let choice = SessionDurations.doubtChoices(for: end, calendar: cal), Bool.random(using: &dice) {
                one.chosenEnd = [choice.floor, choice.ceil, end].randomElement(using: &dice)
            }
            list.append(one)
            clock = end.addingTimeInterval(3_600)
        }
        return list
    }

    func testStatsPayAndSessionsGiveTheSameMonth() {
        var dice: Dice = Dice(state: 26_122_026)
        for round in 0..<72 {
            let month: Date = makeDate(cal, 2026, round % 12 + 1, 1, 0, 0)
            let next: Date = ArgentPeriod.addMonths(1, to: month, calendar: cal)
            let now: Date = next.addingTimeInterval(864_000)
            var facts: AppFacts = AppFacts()
            facts.base = round % 2 == 0 ? .fullHours : .exact
            facts.sessions = sessions(from: month.addingTimeInterval(-172_800), to: next.addingTimeInterval(86_400), dice: &dice)
            facts.contracts = [ContractFact(kind: .cdi, start: makeDate(cal, 2025, 1, 6, 0, 0), weeklyHours: 35, hourlyGross: 12)]
            let inputs: [DaySessionInput] = facts.sessions.map {
                DaySessionInput(id: $0.id, start: $0.start, end: $0.end, activity: .work, chosenStart: $0.chosenStart, chosenEnd: $0.chosenEnd, unpaid: $0.unpaid)
            }
            let stats: Int = StatsAggregator.aggregate(period: .month, reference: month, inputs: inputs, base: facts.base, now: now, calendar: cal).workSeconds
            let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: cal)
            let pay: ArgentEstimate = ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: ArgentConfig(), base: facts.base,
                                                             interval: DateInterval(start: month, end: next), now: now, calendar: cal)
            XCTAssertEqual(pay.seconds, stats, "Paie et Stats, tirage \(round)")

            // Session par session : ses jours mis bout à bout font sa durée.
            for (one, input) in zip(facts.sessions, inputs) {
                let day: Date = cal.startOfDay(for: one.start)
                let days: Int = (-1...1).reduce(0) { (sum: Int, offset: Int) -> Int in
                    sum + DaySummary.total(activity: .work, day: ArgentPeriod.addDays(offset, to: day, calendar: cal), inputs: [input], base: facts.base,
                                           now: now, calendar: cal).seconds
                }
                XCTAssertEqual(days, one.countedSeconds(base: facts.base, now: now, calendar: cal), "\(one.start) à \(String(describing: one.end))")
            }
        }
    }
}
