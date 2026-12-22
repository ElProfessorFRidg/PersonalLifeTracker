import Foundation

struct HorEndSample: Equatable {
    let placeID: UUID?
    let weekday: Int
    let plannedMinutes: Int
    /// Fin réelle moins fin prévue.
    let deltaMinutes: Int
}

struct HorEndPrediction: Equatable {
    let deltaMinutes: Int
    let samples: Int
    /// Vrai si la moitié centrale des écarts tient dans 20 minutes.
    let isStable: Bool
}

enum HorEndRules {
    static let minimumSamples: Int = 8

    /// Un échantillon par créneau de taf passé qui a une session terminée et confirmée qui le recoupe.
    static func samples(shifts: [ShiftFact], sessions: [SessionFact], now: Date, calendar: Calendar) -> [HorEndSample] {
        var result: [HorEndSample] = []
        for shift in shifts where shift.activity == .work && shift.end < now {
            let match: SessionFact? = sessions
                .filter { $0.activity == .work && $0.isConfirmed && $0.end != nil && $0.start < shift.end && ($0.end ?? $0.start) > shift.start }
                .max(by: { ($0.end ?? $0.start) < ($1.end ?? $1.start) })
            guard let session = match, let end = session.end else { continue }
            let delta: Int = Int(end.timeIntervalSince(shift.end)) / 60
            if abs(delta) > 240 { continue }
            result.append(HorEndSample(placeID: shift.placeID, weekday: HorBlockedRules.weekdayIndex(shift.start, calendar: calendar),
                                       plannedMinutes: shift.minutes, deltaMinutes: delta))
        }
        return result
    }

    /// Créneaux comparables : même lieu et durée à deux heures près.
    static func comparable(_ samples: [HorEndSample], placeID: UUID?, plannedMinutes: Int) -> [HorEndSample] {
        return samples.filter { $0.placeID == placeID && abs($0.plannedMinutes - plannedMinutes) <= 120 }
    }

    static func predict(_ samples: [HorEndSample], minimum: Int = minimumSamples) -> HorEndPrediction? {
        let deltas: [Int] = samples.map { $0.deltaMinutes }.sorted()
        guard deltas.count >= max(1, minimum) else { return nil }
        let n: Int = deltas.count
        let median: Int = n % 2 == 1 ? deltas[n / 2] : (deltas[n / 2 - 1] + deltas[n / 2]) / 2
        let spread: Int = deltas[(n * 3) / 4 >= n ? n - 1 : (n * 3) / 4] - deltas[n / 4]
        return HorEndPrediction(deltaMinutes: median, samples: n, isStable: spread <= 20)
    }
}

struct HorWeekLoad: Equatable {
    /// Minutes par jour, lundi en premier.
    let days: [Int]
    var total: Int { return days.reduce(0, +) }
    var busiest: Int? {
        guard total > 0, let top = days.max() else { return nil }
        return days.firstIndex(of: top)
    }
}

enum HorLoadRules {
    static func load(shifts: [ShiftFact], monday: Date, calendar: Calendar) -> HorWeekLoad {
        let slots: [PlanSlot] = shifts.map { PlanSlot(id: $0.id, start: $0.start, end: $0.end, activity: $0.activity) }
        let days: [Int] = PlanningRules.days(ofWeekStarting: monday, calendar: calendar).map {
            PlanningRules.plannedMinutes(day: $0, slots: slots, calendar: calendar)
        }
        return HorWeekLoad(days: days)
    }

    /// Moyenne des semaines passées qui ont un planning (8 au plus), nil s'il n'y en a aucune.
    static func average(shifts: [ShiftFact], before monday: Date, calendar: Calendar) -> Int? {
        var totals: [Int] = []
        for back in 1...8 {
            let week: Date = PlanningRules.shiftWeek(monday, by: -back, calendar: calendar)
            let t: Int = load(shifts: shifts, monday: week, calendar: calendar).total
            if t > 0 { totals.append(t) }
        }
        return totals.isEmpty ? nil : totals.reduce(0, +) / totals.count
    }

    /// Chargée : au-dessus du maximum choisi, sinon 20 % et 4 h de plus que la moyenne.
    static func isHeavy(total: Int, average: Int?, maximum: Int?) -> Bool {
        if let maximum = maximum, maximum > 0 { return total > maximum }
        guard let average = average else { return false }
        return Double(total) >= Double(average) * 1.2 && total - average >= 240
    }
}

struct HorLowWeek: Equatable, Identifiable {
    var id: Date { return monday }
    let monday: Date
    let targetMinutes: Int
    let plannedMinutes: Int
    let leaveDays: Int
    let blockedDays: Int
    let contractEnded: Bool
    var hasPlanning: Bool { return plannedMinutes > 0 }
    /// Manque estimé : quota moins prévu moins congés (un cinquième du quota par jour de semaine posé).
    var shortfallMinutes: Int {
        return max(0, targetMinutes - plannedMinutes - targetMinutes * min(leaveDays, 5) / 5)
    }
}

enum HorLowRules {
    static func weeks(facts: AppFacts, blocks: [HorBlock], from monday: Date, count: Int, calendar: Calendar) -> [HorLowWeek] {
        var result: [HorLowWeek] = []
        guard let base = facts.contract(on: monday, calendar: calendar), base.weeklyHours > 0 else { return [] }
        for offset in 0..<max(0, count) {
            let week: Date = PlanningRules.shiftWeek(monday, by: offset, calendar: calendar)
            let contract: ContractFact? = facts.contract(on: week, calendar: calendar)
            let days: [Date] = PlanningRules.days(ofWeekStarting: week, calendar: calendar)
            let leave: Int = days.prefix(5).filter { (day: Date) -> Bool in
                return facts.leaves.contains { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
            }.count
            let blocked: Int = days.filter { (day: Date) -> Bool in
                let next: Date = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                return !HorBlockedRules.blocks(blocks, touching: day, end: next, hardOnly: false, calendar: calendar).isEmpty
            }.count
            result.append(HorLowWeek(monday: week, targetMinutes: Int(((contract?.weeklyHours ?? 0) * 60).rounded()),
                                     plannedMinutes: HorLoadRules.load(shifts: facts.shifts(in: FactPeriods.week(week, calendar: calendar), activity: .work), monday: week, calendar: calendar).total,
                                     leaveDays: leave, blockedDays: blocked, contractEnded: contract == nil))
        }
        return result
    }
}
