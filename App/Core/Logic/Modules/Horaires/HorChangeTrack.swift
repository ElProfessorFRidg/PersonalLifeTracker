import Foundation

/// Un changement posé sur une règle d'heures : avant, après, et ce que ça change en trois mots.
struct HorChangeTrack: Equatable {
    /// Minutes depuis minuit du jour de début. La fin d'une nuit dépasse 1440.
    let before: Range<Int>?
    let after: Range<Int>?
    let axis: Range<Int>
    let day: Date
    let summary: String

    init(_ change: HorChange, calendar: Calendar) {
        func range(_ s: HorSnapSlot) -> Range<Int> {
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: s.start)
            let from: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            return from..<(from + max(15, Int(s.end.timeIntervalSince(s.start)) / 60))
        }
        switch change {
        case .added(let s):
            before = nil
            after = range(s)
            day = s.start
            summary = "En plus"
        case .removed(let s):
            before = range(s)
            after = nil
            day = s.start
            summary = "Annulé"
        case .moved(let from, let to):
            let old: Range<Int> = range(from), new: Range<Int> = range(to)
            before = old
            after = new
            day = to.start
            summary = calendar.isDate(from.start, inSameDayAs: to.start) ? HorChangeTrack.words(old, new)
                : "Avant : \(DonneesText.dayTitle(from.start, calendar: calendar))"
        }
        let all: [Range<Int>] = [before, after].compactMap { $0 }
        let low: Int = all.map { $0.lowerBound }.min() ?? 540
        let high: Int = all.map { $0.upperBound }.max() ?? 1080
        // Une heure d'air de chaque côté, et au moins huit heures : un créneau court reste court à l'œil.
        let air: Int = max(60, (480 - (high - low)) / 2)
        axis = (low - air)..<(high + air)
    }

    private static func words(_ old: Range<Int>, _ new: Range<Int>) -> String {
        let shift: Int = new.lowerBound - old.lowerBound
        let longer: Int = new.count - old.count
        if shift != 0 && longer == 0 { return "\(Formatting.duration(minutes: abs(shift))) plus \(shift < 0 ? "tôt" : "tard")" }
        if longer != 0 && (shift == 0 || new.upperBound == old.upperBound) {
            return "\(Formatting.duration(minutes: abs(longer))) de \(longer > 0 ? "plus" : "moins")"
        }
        return "Autres heures"
    }

    func share(_ minutes: Int) -> Double {
        return Double(minutes - axis.lowerBound) / Double(max(1, axis.count))
    }
}

extension HorDiffRules {
    /// Garder un seul changement : la référence le connaît, les autres restent à voir.
    static func accepting(_ change: HorChange, in snapshot: HorSnapshot) -> HorSnapshot {
        var result: HorSnapshot = snapshot
        func drop(_ s: HorSnapSlot) { result.slots.removeAll { $0 == s } }
        switch change {
        case .added(let s): result.slots.append(s)
        case .removed(let s): drop(s)
        case .moved(let from, let to):
            drop(from)
            result.slots.append(to)
        }
        return result
    }
}
