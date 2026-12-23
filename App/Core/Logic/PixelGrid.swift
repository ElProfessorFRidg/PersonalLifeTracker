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

    /// Plus grand écart de couleur entre deux points, 0 à 255.
    private func gap(_ x: Int, _ y: Int, _ reference: (Int, Int, Int)) -> Int {
        let i: Int = (y * width + x) * 3
        return max(abs(Int(rgb[i]) - reference.0), abs(Int(rgb[i + 1]) - reference.1), abs(Int(rgb[i + 2]) - reference.2))
    }

    /// Début et fin (0 à 1) de la case autour d'un point, de haut en bas ou de gauche à droite.
    /// La case s'arrête à un trait net, ou à un changement de couleur plus doux qui dure.
    func extent(x: Double, y: Double, isVertical: Bool) -> ClosedRange<Double>? {
        guard (0..<1).contains(x), (0..<1).contains(y) else { return nil }
        let px: Int = Int(x * Double(width))
        let py: Int = Int(y * Double(height))
        let i: Int = (py * width + px) * 3
        let reference: (Int, Int, Int) = (Int(rgb[i]), Int(rgb[i + 1]), Int(rgb[i + 2]))
        let length: Int = isVertical ? height : width
        let origin: Int = isVertical ? py : px

        func edge(_ step: Int) -> Int {
            var position: Int = origin
            var soft: Int = 0
            while true {
                let next: Int = position + step
                if next < 0 || next >= length { return position }
                let difference: Int = isVertical ? gap(px, next, reference) : gap(next, py, reference)
                if difference > 26 { return position - soft * step }
                soft = difference > 12 ? soft + 1 : 0
                if soft == 3 { return next - 3 * step }
                position = next
            }
        }

        let low: Double = Double(edge(-1)) / Double(length)
        let high: Double = Double(edge(1) + 1) / Double(length)
        return low < high ? low...high : nil
    }
}
