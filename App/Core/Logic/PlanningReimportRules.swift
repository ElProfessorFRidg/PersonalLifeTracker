import Foundation

struct KnownPlanSlot: Equatable, Identifiable {
    let id: UUID
    let start: Date
    let end: Date
    /// Vient d'une photo, d'un message ou d'un fichier, pas d'une saisie.
    let isImported: Bool
}

/// Un créneau déjà au planning que le nouveau contredit.
struct PlanningReplacement: Equatable, Identifiable {
    let old: KnownPlanSlot
    /// Ce qu'il devient. nil : il n'est plus sur ce planning.
    let new: DateInterval?
    /// Les deux ne peuvent pas rester ensemble.
    let isRequired: Bool

    var id: UUID { return old.id }
}

/// Le responsable a refait le planning : la nouvelle photo remplace l'ancienne au lieu d'être refusée. Pur.
enum PlanningReimportRules {
    /// `cancelled` : jours écrits sans taf, quel que soit le nombre de créneaux lus.
    static func changes(existing: [KnownPlanSlot], new: [DateInterval], cancelled: [Date] = [], now: Date, calendar: Calendar) -> [PlanningReplacement] {
        let olds: [KnownPlanSlot] = existing.filter { (o: KnownPlanSlot) -> Bool in !new.contains(where: { $0.start == o.start && $0.end == o.end }) }
        var free: [DateInterval] = new.filter { (n: DateInterval) -> Bool in !existing.contains(where: { $0.start == n.start && $0.end == n.end }) }
        var found: [PlanningReplacement] = []
        var left: [KnownPlanSlot] = []
        for old in olds.sorted(by: { $0.start < $1.start }) {
            if let index = new.firstIndex(where: { $0.start < old.end && $0.end > old.start }) {
                found.append(PlanningReplacement(old: old, new: new[index], isRequired: true))
                free.removeAll { $0 == new[index] }
            } else {
                left.append(old)
            }
        }
        let isOff: (KnownPlanSlot) -> Bool = { (o: KnownPlanSlot) -> Bool in cancelled.contains { calendar.isDate($0, inSameDayAs: o.start) } }
        for old in left where old.end > now && isOff(old) { found.append(PlanningReplacement(old: old, new: nil, isRequired: false)) }
        for old in left where old.isImported && old.end > now && !isOff(old) {
            let moved: [DateInterval] = free.filter { calendar.isDate($0.start, inSameDayAs: old.start) }
            if let target = moved.first {
                found.append(PlanningReplacement(old: old, new: target, isRequired: false))
                free.removeAll { $0 == target }
                continue
            }
            // Un seul créneau envoyé par message ne dit rien du reste de la semaine.
            let sameWeek: Int = new.filter { calendar.isDate($0.start, equalTo: old.start, toGranularity: .weekOfYear) }.count
            if sameWeek >= 2 { found.append(PlanningReplacement(old: old, new: nil, isRequired: false)) }
        }
        return found.sorted { $0.old.start < $1.old.start }
    }
}
