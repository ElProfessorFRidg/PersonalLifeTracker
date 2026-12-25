import Foundation

/// Le sablier de la fin de journée : la forme du verre et la hauteur du sable de chaque côté. Pur.
/// Largeur du verre : 1. Le goulot est en (0, 0), le haut en y positif, le bas en y négatif.
enum Hourglass {
    struct Spot: Equatable {
        let x: Double
        let y: Double
    }

    static let bulb: Double = 0.78
    static let neck: Double = 0.028
    /// Part d'une ampoule que tout le sable occupe.
    static let room: Double = 0.74
    private static let steps: Int = 60

    /// Demi-largeur du verre à cette distance du goulot, de 0 (goulot) à 1 (bout de l'ampoule).
    static func half(_ distance: Double) -> Double {
        let t: Double = min(1, max(0, distance))
        let rise: Double = min(1, t / 0.62)
        let smooth: Double = rise * rise * (3 - 2 * rise)
        // Le bout se referme un peu, comme du verre soufflé.
        let close: Double = t > 0.86 ? (t - 0.86) / 0.14 : 0
        return neck + (0.5 - neck) * smooth - 0.05 * close * close
    }

    /// Surface de l'ampoule du goulot jusqu'à chaque pas.
    private static let areas: [Double] = {
        var total: Double = 0
        var result: [Double] = [0]
        for step in 1...steps {
            let a: Double = half(Double(step - 1) / Double(steps))
            let b: Double = half(Double(step) / Double(steps))
            total += (a + b) / Double(steps)
            result.append(total)
        }
        return result
    }()

    /// Distance au goulot où la surface atteint cette part de l'ampoule.
    private static func distance(share: Double) -> Double {
        let wanted: Double = min(1, max(0, share)) * (areas.last ?? 1)
        guard let above = areas.firstIndex(where: { $0 >= wanted }), above > 0 else { return 0 }
        let inside: Double = (wanted - areas[above - 1]) / max(0.000_001, areas[above] - areas[above - 1])
        return (Double(above - 1) + inside) / Double(steps)
    }

    /// Niveau du sable en haut, compté depuis le goulot. `left` : part du temps qui reste.
    static func topLevel(left: Double) -> Double { return distance(share: min(1, max(0, left)) * room) }

    /// Niveau du sable en bas, compté depuis le goulot : 1 quand rien n'est tombé.
    static func bottomLevel(left: Double) -> Double { return distance(share: 1 - (1 - min(1, max(0, left))) * room) }

    /// Le sable du haut, creusé au milieu.
    static func top(left: Double) -> [Spot] {
        let level: Double = topLevel(left: left)
        if level <= 0.01 { return [] }
        let dip: Double = min(0.09, level * 0.35)
        return pile(from: 0, to: level) { (x: Double) -> Double in level * bulb - dip * bulb * (1 - x * x) }
    }

    /// Le sable du bas, en tas sous le filet.
    static func bottom(left: Double) -> [Spot] {
        let level: Double = bottomLevel(left: left)
        if level >= 0.999 { return [] }
        let depth: Double = 1 - level
        let heap: Double = min(0.13, depth * 0.9) * min(1, max(0.25, left * 4))
        return pile(from: 1, to: level) { (x: Double) -> Double in -level * bulb + heap * bulb * (0.1 + 0.5 * cos(Double.pi * x)) }
    }

    /// Le long d'un bord, la surface, puis l'autre bord. `surface` reçoit x de -1 à 1 dans la largeur au niveau du sable.
    private static func pile(from start: Double, to level: Double, surface: (Double) -> Double) -> [Spot] {
        let side: Double = start == 0 ? 1 : -1
        var walls: [Spot] = []
        for step in 0...24 {
            let distance: Double = start + (level - start) * Double(step) / 24
            walls.append(Spot(x: half(distance), y: side * distance * bulb))
        }
        let width: Double = half(level)
        let top: [Spot] = (0...16).map { (step: Int) -> Spot in
            let x: Double = Double(step) / 8 - 1
            return Spot(x: x * width, y: surface(x))
        }
        return walls.map { Spot(x: -$0.x, y: $0.y) } + top + walls.reversed()
    }

    /// Le contour du verre, bord droit de haut en bas puis bord gauche.
    static let outline: [Spot] = {
        let right: [Spot] = (-steps...steps).map { (step: Int) -> Spot in
            let distance: Double = Double(-step) / Double(steps)
            return Spot(x: half(abs(distance)), y: distance * bulb)
        }
        return right + right.reversed().map { Spot(x: -$0.x, y: $0.y) }
    }()

    /// Part du temps qui reste entre l'arrivée et la fin.
    static func left(start: Date, end: Date, now: Date) -> Double {
        let total: Double = end.timeIntervalSince(start)
        if total <= 0 { return 0 }
        return min(1, max(0, end.timeIntervalSince(now) / total))
    }
}
