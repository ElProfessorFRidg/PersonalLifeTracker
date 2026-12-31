import Foundation

/// Un bloc de la grille de semaine.
struct WeekBlock: Identifiable, Equatable {
    let id: UUID
    /// 0 = premier jour affiché.
    let day: Int
    let startHour: Double
    let endHour: Double
    let tone: PLTTone
    var isPlanned: Bool = false
    var isConflict: Bool = false
    /// Passé, rien de noté : contour en pointillé.
    var isMissed: Bool = false
    /// Écrits dans le bloc quand il est assez grand : « 14:00 », « 18:00 ».
    var startText: String = ""
    var endText: String = ""
    /// Lu par VoiceOver : « Taf, lundi, 14:00 à 17:00 ».
    let label: String
}

/// Placement des blocs, sans SwiftUI.
enum WeekGridMath {
    /// Heures affichées : de 8 h à 20 h au moins, élargies aux blocs, à l'heure ronde.
    static func hours(for blocks: [WeekBlock]) -> ClosedRange<Int> {
        let first: Double = blocks.map { $0.startHour }.min() ?? 8
        let last: Double = blocks.map { $0.endHour }.max() ?? 20
        return max(0, min(8, Int(first.rounded(.down))))...min(24, max(20, Int(last.rounded(.up))))
    }

    /// Heure ronde touchée, `position` en heures depuis le haut de la grille.
    static func hour(at position: Double, in hours: ClosedRange<Int>) -> Int {
        return min(max(hours.lowerBound, hours.lowerBound + Int(position.rounded(.down))), min(23, hours.upperBound - 1))
    }

    /// Colonne de chaque bloc quand plusieurs se chevauchent : (rang, nombre de rangs du groupe).
    static func lanes(_ blocks: [WeekBlock]) -> [UUID: (lane: Int, count: Int)] {
        var result: [UUID: (lane: Int, count: Int)] = [:]
        for (_, dayBlocks) in Dictionary(grouping: blocks, by: { $0.day }) {
            let sorted: [WeekBlock] = dayBlocks.sorted { ($0.startHour, $0.endHour) < ($1.startHour, $1.endHour) }
            var group: [(id: UUID, lane: Int)] = []
            var laneEnds: [Double] = []
            var groupEnd: Double = -1
            for block in sorted {
                if block.startHour >= groupEnd {
                    for item in group { result[item.id] = (item.lane, laneEnds.count) }
                    group = []
                    laneEnds = []
                }
                let lane: Int = laneEnds.firstIndex(where: { $0 <= block.startHour }) ?? laneEnds.count
                if lane == laneEnds.count { laneEnds.append(block.endHour) } else { laneEnds[lane] = block.endHour }
                group.append((id: block.id, lane: lane))
                groupEnd = max(groupEnd, block.endHour)
            }
            for item in group { result[item.id] = (item.lane, laneEnds.count) }
        }
        return result
    }
}
