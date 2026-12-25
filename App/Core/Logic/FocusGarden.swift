import Foundation

/// Une séance de concentration, gardée sous la forme de la plante qu'elle a fait pousser.
struct FocusPlant: Codable, Equatable, Identifiable {
    /// Fin prévue de la séance, en secondes : une séance ne se plante jamais deux fois.
    var id: Int
    var date: Date
    var minutes: Int
    var species: Int
    /// 1 : la séance est allée au bout.
    var growth: Double = 1

    var kind: FocusSpecies { return FocusSpecies(rawValue: species) ?? .sunflower }
}

enum FocusSpecies: Int, CaseIterable {
    case sunflower, tulips, cactus, lavender, monstera, cherry

    var name: String {
        switch self {
        case .sunflower: return "Tournesol"
        case .tulips: return "Tulipes"
        case .cactus: return "Cactus"
        case .lavender: return "Lavande"
        case .monstera: return "Monstera"
        case .cherry: return "Cerisier"
        }
    }

    var next: FocusSpecies { return FocusSpecies(rawValue: (rawValue + 1) % FocusSpecies.allCases.count) ?? .sunflower }
}

enum FocusGarden {
    /// Arrêtée avant, une séance ne laisse rien.
    static let shortest: Int = 5
    /// Assez pour des années, sans laisser grossir le fichier.
    static let kept: Int = 2000

    /// Ce que laisse une séance qui s'arrête à `now`, finie ou non. Nil : trop courte.
    static func harvest(endAt: Double, minutes: Int, species: Int, now: Date) -> FocusPlant? {
        guard endAt > 0, minutes > 0 else { return nil }
        let end: Date = Date(timeIntervalSince1970: endAt)
        let start: Date = end.addingTimeInterval(-Double(minutes) * 60)
        let stop: Date = min(end, now)
        let done: Int = Int(stop.timeIntervalSince(start)) / 60
        if done < min(shortest, minutes) { return nil }
        return FocusPlant(id: Int(endAt), date: stop, minutes: min(minutes, done), species: species, growth: progress(endAt: endAt, minutes: minutes, now: now))
    }

    /// Où en est la séance, de 0 à 1.
    static func progress(endAt: Double, minutes: Int, now: Date) -> Double {
        let total: Double = Double(max(1, minutes)) * 60
        return min(1, max(0, 1 - (endAt - now.timeIntervalSince1970) / total))
    }

    /// Ajoutée une seule fois, la plus récente à la fin.
    static func adding(_ plant: FocusPlant, to plants: [FocusPlant]) -> [FocusPlant] {
        if plants.contains(where: { $0.id == plant.id }) { return plants }
        return Array((plants + [plant]).suffix(kept))
    }

    static func minutes(_ plants: [FocusPlant], in interval: DateInterval) -> Int {
        return plants.filter { $0.date >= interval.start && $0.date < interval.end }.reduce(0) { $0 + $1.minutes }
    }
}

/// Un morceau de plante. Repère : largeur du dessin = 1, x au centre, y = 0 à la terre et vers le haut, angles depuis la verticale.
struct PlantPart: Equatable {
    enum Shape: Equatable {
        case line(points: [CGPoint], width: Double)
        case disc(radius: Double)
        case leaf(angle: Double, length: Double, width: Double, hasVein: Bool)
        case heart(angle: Double, size: Double)
        case shine(angle: Double, length: Double, width: Double)
    }

    enum Ink: CaseIterable {
        case green, darkGreen, lightGreen, stem, sun, orange, brown, pink, palePink, blush, red, violet, paleViolet, cactus, darkCactus, bark, cream
    }

    var at: CGPoint = .zero
    var shape: Shape
    var ink: Ink
}

/// Six plantes dessinées par le calcul : `growth` de 0 (la graine) à 1 (en fleur).
enum PlantArt {
    static func parts(_ species: FocusSpecies, seed: Int, growth: Double) -> [PlantPart] {
        let g: Double = min(1, max(0, growth))
        switch species {
        case .sunflower: return sunflower(seed, g)
        case .tulips: return tulips(seed, g)
        case .cactus: return cactus(g)
        case .lavender: return lavender(seed, g)
        case .monstera: return monstera(seed, g)
        case .cherry: return cherry(seed, g)
        }
    }

    /// Montée douce de 0 à 1 entre `from` et `to`.
    static func step(_ g: Double, _ from: Double, _ to: Double) -> Double {
        let t: Double = min(1, max(0, (g - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }

    private static func noise(_ index: Int, _ seed: Int) -> Double { return CoinJar.noise(index, seed % 1000) }

    private static func line(_ marks: [Double], width: Double, ink: PlantPart.Ink, _ path: (Double) -> CGPoint) -> PlantPart {
        return PlantPart(shape: .line(points: marks.map(path), width: width), ink: ink)
    }

    private static func leaf(_ at: CGPoint, _ angle: Double, _ length: Double, _ width: Double, _ ink: PlantPart.Ink, vein: Bool = false) -> PlantPart {
        return PlantPart(at: at, shape: .leaf(angle: angle, length: length, width: width, hasVein: vein), ink: ink)
    }

    private static func disc(_ x: Double, _ y: Double, _ radius: Double, _ ink: PlantPart.Ink) -> PlantPart {
        return PlantPart(at: CGPoint(x: x, y: y), shape: .disc(radius: radius), ink: ink)
    }

    private static let five: [Double] = [0, 0.2, 0.4, 0.6, 0.8, 1]
    private static let four: [Double] = [0, 0.25, 0.5, 0.75, 1]
    private static let two: [Double] = [0, 0.5, 1]

    private static func sunflower(_ seed: Int, _ g: Double) -> [PlantPart] {
        var out: [PlantPart] = []
        let height: Double = 0.92 * step(g, 0, 0.75)
        let bend: Double = (noise(1, seed) - 0.5) * 0.16
        func stem(_ t: Double) -> CGPoint { return CGPoint(x: bend * sin(t * 2.6) * t, y: height * t) }
        out.append(line(five, width: 0.035, ink: .stem, stem))
        let leaves: [(t: Double, side: Double)] = [(0.28, 1), (0.42, -1), (0.6, 1), (0.74, -1)]
        for (i, one) in leaves.enumerated() {
            let e: Double = step(g, 0.2 + Double(i) * 0.1, 0.45 + Double(i) * 0.1)
            if e <= 0 { continue }
            out.append(leaf(stem(one.t), one.side * (1.05 + noise(i + 2, seed) * 0.25), 0.27 * e, 0.085 * e, i % 2 == 0 ? .green : .darkGreen, vein: true))
        }
        let e: Double = step(g, 0.6, 1)
        if e <= 0 { return out }
        let top: CGPoint = stem(1)
        for i in 0..<14 { out.append(leaf(top, Double(i) / 14 * 2 * Double.pi + 0.1, 0.225 * e, 0.05 * e, .orange)) }
        for i in 0..<14 { out.append(leaf(top, (Double(i) + 0.5) / 14 * 2 * Double.pi + 0.1, 0.195 * e, 0.045 * e, .sun)) }
        out.append(PlantPart(at: top, shape: .disc(radius: 0.088 * e), ink: .brown))
        for i in 0..<9 {
            let angle: Double = Double(i) * 2.4
            let far: Double = 0.022 * Double(i).squareRoot() * e
            out.append(disc(top.x + cos(angle) * far, top.y + sin(angle) * far, 0.009 * e, .orange))
        }
        return out
    }

    private static func tulips(_ seed: Int, _ g: Double) -> [PlantPart] {
        var out: [PlantPart] = []
        let leaves: [(angle: Double, length: Double)] = [(-0.48, 0.5), (0.45, 0.56), (-0.18, 0.4), (0.21, 0.36)]
        for (i, one) in leaves.enumerated() {
            let e: Double = step(g, 0.02 + Double(i) * 0.08, 0.4 + Double(i) * 0.1)
            if e > 0 { out.append(leaf(.zero, one.angle, one.length * e, 0.07 * e, i % 2 == 0 ? .green : .darkGreen, vein: true)) }
        }
        let inks: [PlantPart.Ink] = [.pink, .red, .violet]
        let first: Int = Int(noise(9, seed) * 3)
        let stems: [(side: Double, height: Double, late: Double)] = [(0, 0.86, 0), (-0.2, 0.66, 0.12), (0.21, 0.7, 0.2)]
        for (i, one) in stems.enumerated() {
            let e: Double = step(g, 0.15 + one.late, 0.72 + one.late)
            if e <= 0 { continue }
            func stem(_ t: Double) -> CGPoint { return CGPoint(x: one.side * e * (t * t + 0.15 * t), y: one.height * t * e) }
            out.append(line(four, width: 0.026, ink: .stem, stem))
            let f: Double = step(g, 0.5 + one.late, 0.8 + one.late)
            if f <= 0 { continue }
            let top: CGPoint = stem(1)
            let base: CGPoint = CGPoint(x: top.x, y: top.y - 0.02)
            let tilt: Double = one.side * 0.9
            let ink: PlantPart.Ink = inks[(i + first) % 3]
            out.append(leaf(base, tilt - 0.42, 0.2 * f, 0.075 * f, ink))
            out.append(leaf(base, tilt + 0.42, 0.2 * f, 0.075 * f, ink))
            out.append(leaf(base, tilt, 0.21 * f, 0.085 * f, ink))
            out.append(PlantPart(at: top, shape: .shine(angle: tilt, length: 0.15 * f, width: 0.03 * f), ink: .cream))
        }
        return out
    }

    private static func cactus(_ g: Double) -> [PlantPart] {
        var out: [PlantPart] = []
        let height: Double = 0.72 * step(g, 0, 0.7)
        let width: Double = 0.27 * (0.5 + 0.5 * step(g, 0, 0.4))
        let arms: [(side: Double, y: Double, reach: Double, up: Double, from: Double)] = [(1, 0.36, 0.2, 0.25, 0.35), (-1, 0.24, 0.18, 0.3, 0.45)]
        for arm in arms {
            let e: Double = step(g, arm.from, arm.from + 0.35)
            if e <= 0 { continue }
            let elbow: Double = arm.side * (0.05 + arm.reach * min(1, e * 2))
            out.append(PlantPart(shape: .line(points: [CGPoint(x: arm.side * 0.05, y: arm.y), CGPoint(x: elbow, y: arm.y)], width: 0.115), ink: .darkCactus))
            if e > 0.5 {
                out.append(PlantPart(shape: .line(points: [CGPoint(x: elbow, y: arm.y), CGPoint(x: elbow, y: arm.y + arm.up * (e - 0.5) * 2)], width: 0.115), ink: .darkCactus))
            }
        }
        out.append(PlantPart(shape: .line(points: [.zero, CGPoint(x: 0, y: height)], width: width), ink: .cactus))
        if g > 0.2 {
            for row in 0..<7 {
                for column in -1...1 {
                    let x: Double = Double(column) * 0.075
                    let y: Double = 0.06 + Double(row) * 0.1 + (column == 0 ? 0.05 : 0)
                    if y >= height - 0.02 { continue }
                    let spine: [CGPoint] = [CGPoint(x: x - 0.014, y: y + 0.016), CGPoint(x: x, y: y), CGPoint(x: x + 0.014, y: y + 0.016)]
                    out.append(PlantPart(shape: .line(points: spine, width: 0.009), ink: .cream))
                }
            }
        }
        let e: Double = step(g, 0.75, 1)
        if e > 0 {
            let top: CGPoint = CGPoint(x: 0, y: height + 0.12)
            for i in 0..<9 { out.append(leaf(top, Double(i - 4) * 0.36, 0.17 * e, 0.045 * e, i % 2 == 0 ? .palePink : .pink)) }
            out.append(disc(0, top.y + 0.015, 0.032 * e, .sun))
        }
        return out
    }

    private static func lavender(_ seed: Int, _ g: Double) -> [PlantPart] {
        var out: [PlantPart] = []
        for i in 0..<7 {
            let e: Double = step(g, 0.02 + Double(i) * 0.03, 0.35 + Double(i) * 0.03)
            if e > 0 { out.append(leaf(.zero, Double(i - 3) * 0.4, 0.3 * e, 0.026 * e, i % 2 == 0 ? .green : .darkGreen)) }
        }
        for (i, k) in [3, 1, 5, 0, 6, 2, 4].enumerated() {
            let late: Double = Double(i) * 0.05
            let angle: Double = Double(k - 3) * 0.17 + (noise(k, seed) - 0.5) * 0.07
            let length: Double = 0.98 - 0.05 * Double(abs(k - 3)) - 0.1 * noise(k + 9, seed)
            let e: Double = step(g, 0.1 + late, 0.6 + late)
            if e <= 0 { continue }
            func stem(_ t: Double) -> CGPoint { return CGPoint(x: sin(angle) * length * t * t * e, y: cos(angle) * length * t * e) }
            out.append(line(two, width: 0.016, ink: .stem, stem))
            let f: Double = step(g, 0.4 + late, 0.7 + late)
            for bud in 0..<8 where Double(bud) / 8 < f {
                let at: CGPoint = stem(0.58 + Double(bud) * 0.056)
                let radius: Double = 0.031 * (1 - Double(bud) * 0.075)
                out.append(disc(at.x - radius * 0.75, at.y, radius, .violet))
                out.append(disc(at.x + radius * 0.75, at.y + 0.008, radius, .paleViolet))
            }
        }
        return out
    }

    private static func monstera(_ seed: Int, _ g: Double) -> [PlantPart] {
        var out: [PlantPart] = []
        let leaves: [(angle: Double, length: Double, size: Double)] = [(-0.95, 0.56, 0.3), (0.9, 0.6, 0.31), (-0.45, 0.8, 0.33), (0.5, 0.84, 0.34), (0, 0.98, 0.36)]
        for (i, one) in leaves.enumerated() {
            let e: Double = step(g, Double(i) * 0.13, 0.42 + Double(i) * 0.13)
            if e <= 0 { continue }
            func stem(_ t: Double) -> CGPoint {
                return CGPoint(x: sin(one.angle) * one.length * 0.62 * t * t * e, y: one.length * (1 - 0.16 * abs(one.angle)) * t * e * 0.8)
            }
            out.append(line(four, width: 0.022, ink: .stem, stem))
            let ink: PlantPart.Ink = i == 4 ? .lightGreen : (i % 2 == 0 ? .darkGreen : .green)
            out.append(PlantPart(at: stem(1), shape: .heart(angle: one.angle * 1.25 + (noise(i, seed) - 0.5) * 0.2, size: one.size * e), ink: ink))
        }
        return out
    }

    private static func cherry(_ seed: Int, _ g: Double) -> [PlantPart] {
        var out: [PlantPart] = []
        let rise: Double = step(g, 0, 0.5)
        func trunk(_ t: Double) -> CGPoint { return CGPoint(x: 0.07 * sin(t * 3.4) * rise, y: 0.62 * rise * t) }
        out.append(line(five, width: 0.03 + 0.045 * rise, ink: .bark, trunk))
        let branches: [(t: Double, side: Double, reach: Double, up: Double)] = [(0.62, -1, 0.26, 0.1), (0.78, 1, 0.27, 0.12), (1, -1, 0.14, 0.2), (1, 1, 0.12, 0.22)]
        var tips: [CGPoint] = []
        for (i, one) in branches.enumerated() {
            let e: Double = step(g, 0.25 + Double(i) * 0.05, 0.55 + Double(i) * 0.05)
            if e <= 0 { continue }
            let from: CGPoint = trunk(one.t)
            func branch(_ t: Double) -> CGPoint { return CGPoint(x: from.x + one.side * one.reach * t * e, y: from.y + one.up * t * t * e) }
            out.append(line(two, width: 0.036, ink: .bark, branch))
            tips.append(branch(1))
        }
        tips.append(trunk(1))
        let f: Double = step(g, 0.45, 1)
        if f <= 0 { return out }
        let inks: [PlantPart.Ink] = [.palePink, .pink, .blush]
        for (i, tip) in tips.enumerated() {
            for bloom in 0..<9 {
                let angle: Double = Double(bloom) * 2.4 + Double(i)
                let far: Double = 0.052 * Double(bloom).squareRoot() * f
                out.append(disc(tip.x + cos(angle) * far * 1.15, tip.y + 0.05 + sin(angle) * far * 0.85,
                                (0.05 + 0.018 * noise(bloom + i * 9, seed)) * f, inks[bloom % 3]))
            }
        }
        return out
    }
}
