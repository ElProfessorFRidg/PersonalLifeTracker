import Foundation

/// Le bocal d'un objectif d'épargne : combien de pièces, où elles se posent, comment elles tombent. Pur, et toujours pareil d'une ouverture à l'autre.
enum CoinJar {
    /// Une pièce posée. `x` de 0 à 1 dans la largeur du bocal, `y` depuis le fond, dans la même unité.
    struct Spot: Equatable {
        let x: Double
        let y: Double
        let angle: Double
        let isSilver: Bool
    }

    static let radius: Double = 0.115
    /// Bocal plein, hauteur comprise dans `height`.
    static let capacity: Int = 41
    static let height: Double = 1.3

    /// Rangées de 5 puis 4, chacune remplie du milieu vers les bords, comme un tas.
    static let spots: [Spot] = {
        var result: [Spot] = []
        var row: Int = 0
        while result.count < capacity {
            let size: Int = row % 2 == 0 ? 5 : 4
            let step: Double = (1 - 2 * radius - 0.02) / 4
            let left: Double = radius + 0.01 + (size == 5 ? 0 : step / 2)
            let middle: Double = Double(size - 1) / 2
            let order: [Int] = (0..<size).sorted { (a: Int, b: Int) -> Bool in
                let da: Double = abs(Double(a) - middle)
                let db: Double = abs(Double(b) - middle)
                return da == db ? (a + row) % 2 == 0 && b != a : da < db
            }
            for column in order where result.count < capacity {
                let index: Int = result.count
                let shift: Double = size == 5 && (column == 0 || column == 4) ? 0 : (noise(index, 1) - 0.5) * 0.04
                result.append(Spot(x: left + Double(column) * step + shift, y: radius + Double(row) * 0.122 + noise(index, 2) * 0.03,
                                   angle: (noise(index, 3) - 0.5) * 60, isSilver: noise(index, 4) < 0.15))
            }
            row += 1
        }
        return result
    }()

    /// Hasard fixe entre 0 et 1.
    static func noise(_ index: Int, _ salt: Int) -> Double {
        let value: Double = sin(Double(index * 73 + salt * 191 + 7)) * 43_758.5453
        return value - value.rounded(.down)
    }

    /// Une pièce dès le premier euro, plein seulement quand l'objectif est atteint.
    static func count(savedCents: Int, targetCents: Int) -> Int {
        if savedCents <= 0 || targetCents <= 0 { return 0 }
        if savedCents >= targetCents { return capacity }
        return min(capacity - 1, max(1, Int(Double(capacity) * Double(savedCents) / Double(targetCents))))
    }

    /// Hauteur au-dessus de sa place pendant la chute, 1 en haut, 0 posée. Deux petits rebonds.
    static func drop(_ progress: Double) -> Double {
        let t: Double = min(1, max(0, progress))
        if t < 0.55 { return 1 - (t / 0.55) * (t / 0.55) }
        if t < 0.83 { return hop((t - 0.55) / 0.28) * 0.12 }
        return hop((t - 0.83) / 0.17) * 0.03
    }

    /// Un saut : 0, 1 au milieu, 0.
    static func hop(_ progress: Double) -> Double {
        let t: Double = min(1, max(0, progress))
        return 4 * t * (1 - t)
    }

    /// Montants à toucher, selon la taille de l'objectif. Jamais plus que ce qui manque, et le reste exact quand il est proche.
    static func amounts(targetCents: Int, remainingCents: Int) -> [Int] {
        if remainingCents <= 0 { return [] }
        let steps: [Int] = targetCents < 100_00 ? [2_00, 5_00, 10_00] : (targetCents < 1000_00 ? [10_00, 20_00, 50_00] : [20_00, 50_00, 100_00])
        let fitting: [Int] = steps.filter { $0 < remainingCents }
        return remainingCents <= (steps.last ?? 0) ? fitting + [remainingCents] : fitting
    }
}
