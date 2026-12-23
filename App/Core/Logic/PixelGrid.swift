import Foundation

/// Image en rouge, vert, bleu, pour retrouver les bords d'une case colorée ou encadrée. Pur : Foundation seulement.
struct PixelGrid {
    let width: Int
    let height: Int
    /// Trois octets par point, ligne par ligne.
    private(set) var rgb: [UInt8]

    init?(width: Int, height: Int, rgb: [UInt8]) {
        guard width > 1, height > 1, rgb.count == width * height * 3 else { return nil }
        self.width = width
        self.height = height
        self.rgb = rgb
    }

    /// Écart de couleur médian (0 à 255) sur cinq points en travers : un trait les touche tous, un grain de compression non.
    private func gap(_ x: Int, _ y: Int, _ reference: (Int, Int, Int), isVertical: Bool) -> Int {
        var values: [Int] = []
        for shift in -2...2 {
            let column: Int = min(width - 1, max(0, isVertical ? x + shift : x))
            let row: Int = min(height - 1, max(0, isVertical ? y : y + shift))
            let i: Int = (row * width + column) * 3
            values.append(max(abs(Int(rgb[i]) - reference.0), abs(Int(rgb[i + 1]) - reference.1), abs(Int(rgb[i + 2]) - reference.2)))
        }
        return values.sorted()[2]
    }

    /// Couleur médiane d'un petit carré : le point de départ ne tombe ni sur un grain ni sur un bord tout proche.
    private func color(_ x: Int, _ y: Int) -> (Int, Int, Int) {
        var channels: [[Int]] = [[], [], []]
        for row in y - 1...y + 1 {
            for column in x - 1...x + 1 {
                let i: Int = (min(height - 1, max(0, row)) * width + min(width - 1, max(0, column))) * 3
                for channel in 0..<3 { channels[channel].append(Int(rgb[i + channel])) }
            }
        }
        return (channels[0].sorted()[4], channels[1].sorted()[4], channels[2].sorted()[4])
    }

    /// Début et fin (0 à 1) de la case autour d'un point, de haut en bas ou de gauche à droite.
    /// La case s'arrête à un trait net, ou à un changement de couleur plus doux qui dure.
    func extent(x: Double, y: Double, isVertical: Bool) -> ClosedRange<Double>? {
        guard (0..<1).contains(x), (0..<1).contains(y) else { return nil }
        let px: Int = Int(x * Double(width))
        let py: Int = Int(y * Double(height))
        let reference: (Int, Int, Int) = color(px, py)
        let length: Int = isVertical ? height : width
        let origin: Int = isVertical ? py : px

        func edge(_ step: Int) -> Int {
            var position: Int = origin
            var soft: Int = 0
            while true {
                let next: Int = position + step
                if next < 0 || next >= length { return position }
                let difference: Int = isVertical
                    ? gap(px, next, reference, isVertical: true) : gap(next, py, reference, isVertical: false)
                if difference > 26 { return position - soft * step }
                soft = difference > 7 ? soft + 1 : 0
                if soft == 5 { return next - 5 * step }
                position = next
            }
        }

        let low: Double = Double(edge(-1)) / Double(length)
        let high: Double = Double(edge(1) + 1) / Double(length)
        return low < high ? low...high : nil
    }
}
