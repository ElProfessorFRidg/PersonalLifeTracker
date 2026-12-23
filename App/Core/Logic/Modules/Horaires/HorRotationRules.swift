import Foundation

/// Rotation (section 88) : `weeks` sont les semaines types (0 = A), posées sur le lundi `anchor` dans l'ordre `order`.
struct HorRotation: Codable, Equatable {
    var anchor: Date
    var weeks: [[HorSlot]] = []
    /// Ordre du cycle, en indices de `weeks` (A B B A : 0, 1, 1, 0). Nil : A, B, C, D qui tournent.
    var order: [Int]? = nil

    /// L'ordre réellement suivi. Un indice sans semaine type est ignoré.
    var sequence: [Int] {
        let valid: [Int] = (order ?? []).filter { weeks.indices.contains($0) }
        return valid.isEmpty ? Array(weeks.indices) : valid
    }
}

/// Un cycle de semaines, commun au taf et aux cours : `order[i]` est la lettre (0 = A) de la position i.
enum WeekCycleRules {
    static let maximumLength: Int = 8

    static func letter(_ index: Int) -> String {
        let letters: [String] = ["A", "B", "C", "D"]
        return index >= 0 && index < letters.count ? letters[index] : "\(index + 1)"
    }

    static func text(_ order: [Int]) -> String {
        return order.map { letter($0) }.joined(separator: " ")
    }

    /// L'ordre en grand. Une seule semaine type : une lettre toute seule ne dirait rien.
    static func headline(_ order: [Int]) -> String {
        return Set(order).count == 1 ? "Pareil chaque semaine" : text(order)
    }

    static func weekTitle(_ index: Int, of count: Int) -> String {
        return count == 1 ? "Ta semaine" : "Semaine \(letter(index))"
    }

    /// Position dans le cycle, `weeks` semaines après le départ (négatif avant lui).
    static func position(weeks: Int, count: Int) -> Int {
        if count <= 0 { return 0 }
        return ((weeks % count) + count) % count
    }

    /// La position touchée passe à la lettre suivante, parmi les `letters` premières.
    static func toggled(_ order: [Int], at position: Int, letters: Int) -> [Int] {
        guard order.indices.contains(position), letters > 0 else { return order }
        var result: [Int] = order
        result[position] = (result[position] + 1) % letters
        return result
    }

    /// Une semaine de plus à la suite, avec la lettre qui suit la dernière parmi celles déjà là.
    static func appended(_ order: [Int], letters: Int) -> [Int] {
        if order.count >= maximumLength { return order }
        let used: Int = min(max(1, letters), max(2, (order.max() ?? -1) + 1))
        return order + [order.last.map { ($0 + 1) % used } ?? 0]
    }

    static func removedLast(_ order: [Int]) -> [Int] {
        return order.count > 1 ? Array(order.dropLast()) : order
    }

    /// « B », ou « B (2e sur 4) » quand la lettre revient plusieurs fois.
    static func choice(_ position: Int, in order: [Int]) -> String {
        guard order.indices.contains(position) else { return "" }
        let name: String = letter(order[position])
        if order.filter({ $0 == order[position] }).count < 2 { return name }
        return "\(name) (\(position + 1)\(position == 0 ? "re" : "e") sur \(order.count))"
    }

    /// « 28 déc. : B ».
    static func line(_ monday: Date, letter: Int, calendar: Calendar) -> String {
        let pattern: String = calendar.component(.day, from: monday) == 1 ? "d'er' MMM" : "d MMM"
        return "\(Formatting.formatter(pattern, calendar: calendar).string(from: monday)) : \(self.letter(letter))"
    }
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
    static let detectionTolerance: Int = 15

    static func letter(_ index: Int) -> String {
        return WeekCycleRules.letter(index)
    }

    /// Position dans l'ordre de la semaine qui commence à `monday`.
    static func weekPosition(_ rotation: HorRotation, monday: Date, calendar: Calendar) -> Int? {
        let count: Int = rotation.sequence.count
        if count == 0 { return nil }
        // En jours de calendrier : une semaine de changement d'heure compte 7 jours comme les autres.
        let days: Int = calendar.dateComponents([.day], from: rotation.anchor, to: monday).day ?? 0
        let weeks: Int = Int((Double(days) / 7).rounded())
        return WeekCycleRules.position(weeks: weeks, count: count)
    }

    /// Semaine type (indice de `weeks`) de la semaine qui commence à `monday`.
    static func weekIndex(_ rotation: HorRotation, monday: Date, calendar: Calendar) -> Int? {
        guard let position = weekPosition(rotation, monday: monday, calendar: calendar) else { return nil }
        return rotation.sequence[position]
    }

    /// « Cette semaine c'est la B » : déplace le point de départ. `week` est une position dans l'ordre.
    static func anchoring(_ rotation: HorRotation, week position: Int, onMonday monday: Date, calendar: Calendar) -> HorRotation {
        var result: HorRotation = rotation
        result.anchor = PlanningRules.shiftWeek(monday, by: -position, calendar: calendar)
        return result
    }

    /// Change l'ordre sans déplacer la semaine en cours dans le cycle.
    static func reordered(_ rotation: HorRotation, order: [Int], onMonday monday: Date, calendar: Calendar) -> HorRotation {
        if order.isEmpty { return rotation }
        let current: Int = weekPosition(rotation, monday: monday, calendar: calendar) ?? 0
        var result: HorRotation = rotation
        result.order = order
        return anchoring(result, week: min(current, order.count - 1), onMonday: monday, calendar: calendar)
    }

    /// Les `count` semaines qui suivent celle de `monday`, avec leur semaine type.
    static func upcoming(_ rotation: HorRotation, after monday: Date, count: Int, calendar: Calendar) -> [(monday: Date, index: Int)] {
        return (1...max(1, count)).compactMap { (offset: Int) -> (monday: Date, index: Int)? in
            let week: Date = PlanningRules.shiftWeek(monday, by: offset, calendar: calendar)
            return weekIndex(rotation, monday: week, calendar: calendar).map { (monday: week, index: $0) }
        }
    }

    /// Retrouve l'ordre dans des semaines consécutives : le plus court qui explique toutes les semaines connues,
    /// avec au moins une semaine revue à sa place. Une semaine vide ou avec congé est inconnue. Nil si rien ne colle.
    static func detect(_ history: [HorWeek], leaves: [LeaveFact] = [], tolerance: Int = detectionTolerance,
                       calendar: Calendar) -> HorRotation? {
        guard let first = history.first else { return nil }
        var models: [[HorSlot]] = []
        var latest: [[HorSlot]] = []
        var labels: [Int?] = []
        for week in history {
            let isOff: Bool = (0..<7).contains { (offset: Int) -> Bool in
                guard let day = calendar.date(byAdding: .day, value: offset, to: week.monday) else { return false }
                return leaves.contains { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
            }
            if week.slots.isEmpty || isOff {
                labels.append(nil)
            } else if let known = models.firstIndex(where: { HorPatternRules.similar($0, week.slots, tolerance: tolerance) }) {
                latest[known] = week.slots
                labels.append(known)
            } else {
                models.append(week.slots)
                latest.append(week.slots)
                labels.append(models.count - 1)
            }
        }
        if models.isEmpty || models.count > 4 { return nil }
        for period in 1...WeekCycleRules.maximumLength {
            var slots: [Int?] = Array(repeating: nil, count: period)
            var isRepeated: Bool = false
            var fits: Bool = true
            for (i, label) in labels.enumerated() {
                guard let label = label else { continue }
                if let known = slots[i % period] {
                    if known != label { fits = false; break }
                    isRepeated = true
                } else {
                    slots[i % period] = label
                }
            }
            let order: [Int] = slots.compactMap { $0 }
            if !fits || !isRepeated || order.count < period { continue }
            // La première semaine du cycle est la A, la suivante nouvelle la B...
            var seen: [Int] = []
            for label in order where !seen.contains(label) { seen.append(label) }
            return HorRotation(anchor: first.monday, weeks: seen.map { latest[$0] },
                               order: order.map { seen.firstIndex(of: $0) ?? 0 })
        }
        return nil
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
