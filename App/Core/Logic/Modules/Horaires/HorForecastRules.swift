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
        let done: [SessionFact] = sessions.filter { $0.isConfirmed && $0.end != nil && $0.activity == .work }.sorted { $0.start < $1.start }
        // Les deux listes avancent ensemble : un créneau ne regarde que les sessions de ses jours.
        var from: Int = 0
        for shift in ShiftChain.merged(shifts) where shift.activity == .work && shift.end < now {
            while from < done.count && (done[from].end ?? done[from].start) <= shift.start.addingTimeInterval(-86_400) { from += 1 }
            let match: SessionFact? = done[from...]
                .prefix(while: { $0.start < shift.end })
                .filter { ShiftChain.covers($0, shift, now: now) }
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

    /// La semaine montrée en arrivant : la prochaine, sinon celle-ci s'il y reste quelque chose, sinon celle d'après.
    static func opening(shifts: [ShiftFact], now: Date, calendar: Calendar) -> Int {
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let coming: [ShiftFact] = shifts.filter { $0.end > now }
        return [1, 0, 2].first { (offset: Int) -> Bool in
            load(shifts: coming, monday: PlanningRules.shiftWeek(monday, by: offset, calendar: calendar), calendar: calendar).total > 0
        } ?? 1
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

    /// Légère : 20 % et 4 h de moins que la moyenne.
    static func isLight(total: Int, average: Int?) -> Bool {
        guard let average = average else { return false }
        return Double(total) <= Double(average) * 0.8 && average - total >= 240
    }
}

struct HorLowWeek: Equatable, Identifiable {
    var id: Date { return monday }
    let monday: Date
    let targetMinutes: Int
    let plannedMinutes: Int
    let leaveDays: Int
    /// Heures des créneaux tombés sur un congé, en plus de `plannedMinutes`.
    var leaveMinutes: Int = 0
    let blockedDays: Int
    let contractEnded: Bool
    var hasPlanning: Bool { return plannedMinutes + leaveMinutes > 0 }
    /// Congé sans créneau prévu : on ne sait pas combien d'heures il retire, donc on n'annonce pas de manque.
    var isLackExcused: Bool { return leaveDays > 0 && leaveMinutes == 0 && plannedMinutes < targetMinutes }
    /// Manque estimé : quota moins prévu, moins les vraies heures des créneaux en congé.
    var shortfallMinutes: Int {
        return isLackExcused ? 0 : max(0, targetMinutes - plannedMinutes - leaveMinutes)
    }
}

enum HorLowRules {
    static func weeks(facts: AppFacts, blocks: [HorBlock], from monday: Date, count: Int, calendar: Calendar) -> [HorLowWeek] {
        var result: [HorLowWeek] = []
        guard let base = facts.weekContract(on: monday, calendar: calendar), base.weeklyHours > 0 else { return [] }
        for offset in 0..<max(0, count) {
            let week: Date = PlanningRules.shiftWeek(monday, by: offset, calendar: calendar)
            let contract: ContractFact? = facts.weekContract(on: week, calendar: calendar)
            let days: [Date] = PlanningRules.days(ofWeekStarting: week, calendar: calendar)
            let parts = ContractHoursInputs.split(shifts: facts.shifts(in: FactPeriods.week(week, calendar: calendar), activity: .work),
                                                  leaves: facts.leaves, employerID: contract?.employerID, isSum: contract?.isSum ?? false, calendar: calendar)
            let leave: Int = days.filter { (day: Date) -> Bool in parts.leave.days.contains(where: { $0.start <= day && $0.end > day }) }.count
            let blocked: Int = days.filter { (day: Date) -> Bool in
                let next: Date = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                return !HorBlockedRules.blocks(blocks, touching: day, end: next, hardOnly: false, calendar: calendar).isEmpty
            }.count
            result.append(HorLowWeek(monday: week, targetMinutes: Int(((contract?.weeklyHours ?? 0) * 60).rounded()),
                                     plannedMinutes: minutes(parts.planned, week: week, calendar: calendar), leaveDays: leave,
                                     leaveMinutes: minutes(parts.leave.shifts, week: week, calendar: calendar), blockedDays: blocked,
                                     contractEnded: contract == nil))
        }
        return result
    }

    private static func minutes(_ shifts: [HoursPlannedShift], week: Date, calendar: Calendar) -> Int {
        let facts: [ShiftFact] = shifts.map { ShiftFact(start: $0.start, end: $0.end) }
        return HorLoadRules.load(shifts: facts, monday: week, calendar: calendar).total
    }
}
