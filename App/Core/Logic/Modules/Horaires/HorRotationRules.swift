import Foundation

/// Rotation (section 88) : `weeks[0]` est la semaine A, posée sur le lundi `anchor`.
struct HorRotation: Codable, Equatable {
    var anchor: Date
    var weeks: [[HorSlot]] = []
}

struct HorPlanned: Equatable, Identifiable {
    var id: Date { return start }
    let start: Date
    let end: Date
    let activity: ActivityType
    /// Matière d'un cours, vide sinon.
    var note: String = ""
}

enum HorRotationRules {
    static func letter(_ index: Int) -> String {
        let letters: [String] = ["A", "B", "C", "D"]
        return index >= 0 && index < letters.count ? letters[index] : "\(index + 1)"
    }

    static func weekIndex(_ rotation: HorRotation, monday: Date, calendar: Calendar) -> Int? {
        let count: Int = rotation.weeks.count
        if count == 0 { return nil }
        let days: Int = calendar.dateComponents([.day], from: rotation.anchor, to: monday).day ?? 0
        let weeks: Int = Int((Double(days) / 7).rounded())
        return ((weeks % count) + count) % count
    }

    /// « Cette semaine c'est la B » : déplace le point de départ.
    static func anchoring(_ rotation: HorRotation, week index: Int, onMonday monday: Date, calendar: Calendar) -> HorRotation {
        var result: HorRotation = rotation
        result.anchor = PlanningRules.shiftWeek(monday, by: -index, calendar: calendar)
        return result
    }

    /// Créneaux à ajouter sur `count` semaines. Le planning réel prime : un jour qui a déjà un créneau est laissé tel quel,
    /// les jours passés et les jours de congé ou bloqués sont sautés.
    static func generate(_ rotation: HorRotation, from monday: Date, count: Int, existing: [ShiftFact],
                         leaves: [LeaveFact], blocks: [HorBlock], now: Date, calendar: Calendar) -> [HorPlanned] {
        var result: [HorPlanned] = []
        for offset in 0..<max(0, count) {
            let week: Date = PlanningRules.shiftWeek(monday, by: offset, calendar: calendar)
            guard let index = weekIndex(rotation, monday: week, calendar: calendar) else { return [] }
            for slot in rotation.weeks[index] {
                let dates = HorPatternRules.interval(slot, monday: week, calendar: calendar)
                if dates.start <= now || dates.end <= dates.start { continue }
                if existing.contains(where: { calendar.isDate($0.start, inSameDayAs: dates.start) }) { continue }
                if leaves.contains(where: { PlanningRules.leaveCovers(day: dates.start, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }) { continue }
                if !HorBlockedRules.blocks(blocks, touching: dates.start, end: dates.end, hardOnly: true, calendar: calendar).isEmpty { continue }
                result.append(HorPlanned(start: dates.start, end: dates.end,
                                         activity: ActivityType(rawValue: slot.activity) ?? .work))
            }
        }
        return result
    }
}
