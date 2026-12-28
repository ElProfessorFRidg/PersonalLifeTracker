import XCTest
@testable import PersonalLifeTracker

/// Trous libres, conflits, planning refait et congés : tirés au hasard (toujours les mêmes), comparés à un calcul naïf.
final class PlanningRandomTests: XCTestCase {

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 33)
        }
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

    /// Une plage au quart d'heure dans les `days` jours, de 30 min à 10 h.
    private func span(from: Date, days: Int, dice: inout Dice) -> DateInterval {
        let start: Date = from.addingTimeInterval(Double(Int.random(in: 0..<(days * 96), using: &dice)) * 900)
        return DateInterval(start: start, duration: Double(Int.random(in: 2...40, using: &dice)) * 900)
    }

    func testFreeGapsMatchAMinuteByMinuteCount() {
        for seed in 0..<60 {
            var dice: Dice = Dice(state: UInt64(seed) &* 104_729 &+ 3)
            let from: Date = date(2026, 3 + (seed % 2) * 7, 24)
            let to: Date = from.addingTimeInterval(4 * 86_400)
            let margin: Int = [0, 15, 20][seed % 3]
            let busy: [StudyBusy] = (0..<Int.random(in: 0...9, using: &dice)).map { _ in
                let s: DateInterval = span(from: from.addingTimeInterval(-43_200), days: 5, dice: &dice)
                return StudyBusy(start: s.start, end: s.end)
            }
            let gaps: [StudyBusy] = StudySlotsRules.freeIntervals(from: from, to: to, busy: busy, marginMinutes: margin)
            let slots: [StudySlot] = StudySlotsRules.slots(now: from, busy: busy, exams: [], config: StudySlotConfig(), calendar: cal)
            var wrong: Int = 0
            for step in 0..<(4 * 288) {
                let t: Date = from.addingTimeInterval(Double(step) * 300 + 60)
                let isTaken: Bool = busy.contains { t >= $0.start.addingTimeInterval(-Double(margin) * 60) && t < $0.end.addingTimeInterval(Double(margin) * 60) }
                if gaps.contains(where: { t >= $0.start && t < $0.end }) == isTaken { wrong += 1 }
                if slots.contains(where: { t >= $0.start && t < $0.end }) && busy.contains(where: { t >= $0.start && t < $0.end }) { wrong += 1 }
            }
            XCTAssertEqual(wrong, 0, "tirage \(seed)")
            let quick: BusyTimes = BusyTimes(busy.map { (start: $0.start, end: $0.end) })
            for _ in 0..<40 {
                let s: DateInterval = span(from: from, days: 4, dice: &dice)
                XCTAssertEqual(quick.touches(start: s.start, end: s.end), busy.contains { $0.start < s.end && $0.end > s.start }, "tirage \(seed)")
            }
        }
    }

    func testMeetCodeKeepsEveryBusyHalfHour() {
        for seed in 0..<40 {
            var dice: Dice = Dice(state: UInt64(seed) &* 7_919 &+ 11)
            let now: Date = date(2026, 3 + (seed % 2) * 7, 20)
            let busy: [DateInterval] = (0..<Int.random(in: 0...12, using: &dice)).map { _ in span(from: now, days: 14, dice: &dice) }
            let code: MeetCode = MeetCode.make(name: "Tom", busy: busy, now: now, calendar: cal) { _ in true }
            XCTAssertEqual(MeetCode(token: code.token, name: "Tom"), code)
            var clashes: Int = 0
            for slot in MeetUp.all([code], now: now, calendar: cal) where busy.contains(where: { $0.start < slot.end(cal) && $0.end > slot.start(cal) }) { clashes += 1 }
            XCTAssertEqual(clashes, 0, "tirage \(seed)")
        }
    }

    func testClashesAreExactAndMovesAreReallyFree() {
        for seed in 0..<80 {
            var dice: Dice = Dice(state: UInt64(seed) &* 1_299_709 &+ 7)
            let monday: Date = date(2026, 3, 23)
            let places: [UUID] = [UUID(), UUID()]
            let shifts: [ShiftFact] = (0..<6).map { _ in
                let s: DateInterval = span(from: monday, days: 7, dice: &dice)
                return ShiftFact(start: s.start, end: s.end, placeID: places.randomElement(using: &dice))
            }
            let classes: [ClassSlot] = (0..<4).map { _ in
                let s: DateInterval = span(from: monday, days: 7, dice: &dice)
                return ClassSlot(subject: "Maths", start: s.start, end: s.end, placeUID: places[0])
            }
            let now: Date = monday.addingTimeInterval(-86_400)
            let travel: (UUID?, UUID?) -> Int? = { $0 == $1 ? 0 : 20 }
            let found: [PlanningClash] = PlanningWeekRules.clashes(shifts: shifts, classes: classes, leaves: [], now: now, calendar: cal)
            let ordered: [ShiftFact] = shifts.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
            for (index, shift) in ordered.enumerated() {
                let others: [DateInterval] = ordered[..<index].map { DateInterval(start: $0.start, end: $0.end) } + classes.map { DateInterval(start: $0.start, end: $0.end) }
                var doubled: Int = 0
                for step in 0..<Int(shift.end.timeIntervalSince(shift.start) / 900) {
                    let t: Date = shift.start.addingTimeInterval(Double(step) * 900 + 60)
                    if others.contains(where: { t >= $0.start && t < $0.end }) { doubled += 15 }
                }
                XCTAssertEqual(found.first(where: { $0.id == shift.id })?.minutes ?? 0, doubled, "tirage \(seed)")
            }
            let busy: [PlanningBusy] = PlanningWeekRules.busy(shifts: shifts, classes: classes, leaves: [], calendar: cal)
            for clash in found {
                for move in PlanningWeekRules.moves(for: clash.shift, busy: busy, travel: travel, now: now, calendar: cal) {
                    XCTAssertEqual(move.end.timeIntervalSince(move.start), clash.shift.end.timeIntervalSince(clash.shift.start))
                    XCTAssertTrue(cal.isDate(move.start, inSameDayAs: clash.shift.start))
                    let isFree: Bool = !busy.contains { (b: PlanningBusy) -> Bool in
                        let road: Double = Double(travel(b.placeID, clash.shift.placeID) ?? 0) * 60
                        return b.shiftID != clash.shift.id && b.start.addingTimeInterval(-road) < move.end && b.end.addingTimeInterval(road) > move.start
                    }
                    XCTAssertTrue(isFree, "tirage \(seed), \(move.direction)")
                }
            }
        }
    }

    func testTheSamePlanningTwiceChangesNothingAndANewOneLeavesNoOverlap() {
        for seed in 0..<60 {
            var dice: Dice = Dice(state: UInt64(seed) &* 611_953 &+ 13)
            let monday: Date = date(2026, 5, 4)
            // Un créneau par jour au plus, comme sur un vrai planning.
            func week() -> [DateInterval] {
                return (0..<7).filter { _ in Bool.random(using: &dice) }.map { (day: Int) -> DateInterval in
                    let start: Date = monday.addingTimeInterval(Double(day) * 86_400 + Double(Int.random(in: 28...64, using: &dice)) * 900)
                    return DateInterval(start: start, duration: Double(Int.random(in: 8...28, using: &dice)) * 900)
                }
            }
            let old: [KnownPlanSlot] = week().map { KnownPlanSlot(id: UUID(), start: $0.start, end: $0.end, isImported: true) }
            let now: Date = monday.addingTimeInterval(-86_400)
            XCTAssertTrue(PlanningReimportRules.changes(existing: old, new: old.map { DateInterval(start: $0.start, end: $0.end) }, now: now, calendar: cal).isEmpty)
            let new: [DateInterval] = week()
            let gone: Set<UUID> = Set(PlanningReimportRules.changes(existing: old, new: new, now: now, calendar: cal).map { $0.id })
            let kept: [KnownPlanSlot] = old.filter { !gone.contains($0.id) }
            XCTAssertFalse(kept.contains { (o: KnownPlanSlot) -> Bool in new.contains { $0.start < o.end && $0.end > o.start && !($0.start == o.start && $0.end == o.end) } }, "tirage \(seed)")
            // Une semaine entière relue remplace la semaine entière.
            if new.count >= 2 { XCTAssertTrue(kept.allSatisfy { (o: KnownPlanSlot) -> Bool in new.contains { $0.start == o.start && $0.end == o.end } }, "tirage \(seed)") }
        }
    }

    func testLeaveCutInTwoCountsTheSameAndTheBalanceAddsUp() {
        for seed in 0..<40 {
            var dice: Dice = Dice(state: UInt64(seed) &* 27_644_437 &+ 17)
            let unit: LeaveUnit = seed % 2 == 0 ? .ouvrable : .ouvre
            let from: Date = cal.date(byAdding: .day, value: Int.random(in: 0...700, using: &dice), to: date(2025, 1, 1))!
            let length: Int = Int.random(in: 1...30, using: &dice)
            let cut: Int = Int.random(in: 0..<length, using: &dice)
            let middle: Date = cal.date(byAdding: .day, value: cut, to: from)!
            let last: Date = cal.date(byAdding: .day, value: length, to: from)!
            let whole: Int = LeaveRules.countedDays(from: from, to: last, unit: unit, skipsHolidays: true, calendar: cal)
            let first: Int = LeaveRules.countedDays(from: from, to: middle, unit: unit, skipsHolidays: true, calendar: cal)
            let second: Int = LeaveRules.countedDays(from: cal.date(byAdding: .day, value: 1, to: middle)!, to: last, unit: unit, skipsHolidays: true, calendar: cal)
            XCTAssertEqual(first + second, whole, "tirage \(seed)")

            // Jour après jour, sans rien poser : le solde ne baisse jamais, sauf quand une année se perd au 1er juin.
            let params: LeaveParameters = LeaveParameters.defaults(unit: unit)
            let spans: [LeaveSpan] = [LeaveSpan(start: from, end: nil)]
            var before: Double = 0
            for offset in stride(from: 0, through: 360, by: 9) {
                let day: Date = cal.date(byAdding: .day, value: offset, to: from)!
                let now: Double = LeaveRules.balance(spans: spans, ranges: [], asOf: day, params: params, calendar: cal).remaining
                XCTAssertGreaterThanOrEqual(now, before - 1e-9, "tirage \(seed), jour \(offset)")
                before = now
            }
        }
    }
}
