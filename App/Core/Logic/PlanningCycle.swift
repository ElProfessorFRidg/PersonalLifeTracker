import Foundation

/// Un créneau à poser d'après une semaine type, avec le lieu et l'employeur de la dernière fois.
struct PlanningCycleItem: Equatable {
    let start: Date
    let end: Date
    let activity: ActivityType
    var placeID: UUID? = nil
    var employerID: UUID? = nil
}

/// Le rythme des semaines de taf : celui réglé dans Rotation, sinon celui reconnu dans le planning. Pur.
struct PlanningCycle: Equatable {
    /// Semaines remplies d'un coup.
    static let batch: Int = 4

    let rotation: HorRotation

    /// Nil tant qu'aucun rythme n'explique toutes les semaines connues.
    static func of(shifts: [ShiftFact], leaves: [LeaveFact], saved: HorRotation, now: Date, calendar: Calendar) -> PlanningCycle? {
        if !saved.weeks.isEmpty { return PlanningCycle(rotation: saved) }
        let next: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: 1, calendar: calendar)
        let known: [HorWeek] = HorPatternRules.weeks(shifts: shifts, before: next, calendar: calendar)
        return HorRotationRules.detect(known, leaves: leaves, calendar: calendar).map { PlanningCycle(rotation: $0) }
    }

    /// « B ». Nil quand toutes les semaines se ressemblent.
    func letter(_ week: Date, calendar: Calendar) -> String? {
        if rotation.weeks.count < 2 { return nil }
        return HorRotationRules.weekIndex(rotation, monday: week, calendar: calendar).map { HorRotationRules.letter($0) }
    }

    /// Les semaines sans taf à remplir, à partir de celle-ci.
    static func emptyWeeks(from week: Date, shifts: [ShiftFact], now: Date, calendar: Calendar) -> [Date] {
        return (0..<batch).map { PlanningRules.shiftWeek(week, by: $0, calendar: calendar) }.filter { (monday: Date) -> Bool in
            let end: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
            return monday > now && !shifts.contains { $0.activity == .work && $0.start >= monday && $0.start < end }
        }
    }

    /// Créneaux de ces semaines. Congés, jours bloqués et jours déjà pris sont sautés.
    func items(weeks: [Date], shifts: [ShiftFact], leaves: [LeaveFact], blocks: [HorBlock], now: Date, calendar: Calendar) -> [PlanningCycleItem] {
        let models: [(slot: HorSlot, shift: ShiftFact)] = shifts.filter { $0.activity == .work && $0.start < now }.sorted { $0.start > $1.start }
            .map { (slot: HorPatternRules.slot(for: $0, calendar: calendar), shift: $0) }
        return weeks.flatMap { (week: Date) -> [PlanningCycleItem] in
            HorRotationRules.generate(rotation, from: week, count: 1, existing: shifts, leaves: leaves, blocks: blocks, now: now, calendar: calendar)
                .map { (p: HorPlanned) -> PlanningCycleItem in
                    let slot: HorSlot = HorPatternRules.slot(for: ShiftFact(start: p.start, end: p.end, activity: p.activity), calendar: calendar)
                    let model: ShiftFact? = models.first(where: {
                        HorPatternRules.similar([$0.slot], [slot], tolerance: HorRotationRules.detectionTolerance)
                    })?.shift
                    return PlanningCycleItem(start: p.start, end: p.end, activity: p.activity, placeID: model?.placeID, employerID: model?.employerID)
                }
        }
    }
}
