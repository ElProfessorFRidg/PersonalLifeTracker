import Foundation

/// Créneau gardé dans l'instantané de planning.
struct HorSnapSlot: Codable, Equatable {
    var id: UUID
    var start: Date
    var end: Date
    var activity: String
}

struct HorSnapshot: Codable, Equatable {
    var takenAt: Date
    /// Lundis des semaines déjà connues : on ne compare que la même semaine à elle-même.
    var weeks: [Date]
    var slots: [HorSnapSlot]
}

enum HorChange: Equatable {
    case added(HorSnapSlot)
    case removed(HorSnapSlot)
    case moved(from: HorSnapSlot, to: HorSnapSlot)

    var date: Date {
        switch self {
        case .added(let s): return s.start
        case .removed(let s): return s.start
        case .moved(_, let to): return to.start
        }
    }
}

enum HorDiffRules {
    /// Créneaux de la semaine en cours et des suivantes.
    static func current(shifts: [ShiftFact], now: Date, calendar: Calendar) -> HorSnapshot {
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let slots: [HorSnapSlot] = shifts.filter { $0.start >= monday }.map { (s: ShiftFact) -> HorSnapSlot in
            return HorSnapSlot(id: s.id, start: s.start, end: s.end, activity: s.activity.rawValue)
        }
        let weeks: Set<Date> = Set(slots.map { PlanningRules.weekStart(for: $0.start, calendar: calendar) })
        return HorSnapshot(takenAt: now, weeks: weeks.sorted(), slots: slots)
    }

    /// Différences sur les semaines que l'instantané connaissait déjà (une semaine nouvelle n'est pas un changement).
    static func changes(previous: HorSnapshot, current: HorSnapshot, now: Date, calendar: Calendar) -> [HorChange] {
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let known: Set<Date> = Set(previous.weeks.filter { $0 >= monday })
        let inKnown: (HorSnapSlot) -> Bool = { known.contains(PlanningRules.weekStart(for: $0.start, calendar: calendar)) }
        var old: [HorSnapSlot] = previous.slots.filter(inKnown)
        var new: [HorSnapSlot] = current.slots.filter(inKnown)
        // Mêmes heures et même activité : rien n'a changé, même si le créneau a été recréé.
        for o in previous.slots.filter(inKnown) {
            if let i = new.firstIndex(where: { $0.start == o.start && $0.end == o.end && $0.activity == o.activity }),
               let j = old.firstIndex(where: { $0.id == o.id }) {
                new.remove(at: i)
                old.remove(at: j)
            }
        }
        var result: [HorChange] = []
        for o in old.sorted(by: { $0.start < $1.start }) {
            if let i = new.firstIndex(where: { $0.id == o.id || calendar.isDate($0.start, inSameDayAs: o.start) }) {
                result.append(.moved(from: o, to: new[i]))
                new.remove(at: i)
            } else {
                result.append(.removed(o))
            }
        }
        result += new.map { HorChange.added($0) }
        return result.sorted { $0.date < $1.date }
    }

    /// Ajoute à la référence les semaines apparues depuis : elles ne seront comparées qu'aux fois suivantes.
    static func absorbingNewWeeks(previous: HorSnapshot, current: HorSnapshot, calendar: Calendar) -> HorSnapshot {
        var result: HorSnapshot = previous
        let fresh: [Date] = current.weeks.filter { !previous.weeks.contains($0) }
        result.weeks += fresh
        result.slots += current.slots.filter { fresh.contains(PlanningRules.weekStart(for: $0.start, calendar: calendar)) }
        return result
    }

    static func span(_ s: HorSnapSlot, calendar: Calendar) -> String {
        return "\(DonneesText.dayTitle(s.start, calendar: calendar)), \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(s.end, calendar: calendar))"
    }

    static func describe(_ change: HorChange, calendar: Calendar) -> String {
        switch change {
        case .added(let s): return "Ajouté : \(span(s, calendar: calendar))"
        case .removed(let s): return "Supprimé : \(span(s, calendar: calendar))"
        case .moved(let from, let to): return "Déplacé : \(span(from, calendar: calendar)) devient \(span(to, calendar: calendar))"
        }
    }
}
