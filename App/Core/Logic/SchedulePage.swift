import Foundation

/// Où est la feuille sur l'image. Une capture d'écran la montre souvent toute petite au milieu du noir : lue telle quelle, la moitié
/// des cases manque. Pur : Foundation seulement.
enum SchedulePage {
    /// Un point sur `width` colonnes, première ligne en haut, 0 noir, 255 blanc.
    /// Nil quand la feuille remplit déjà l'image, ou quand rien de clair ne ressort sur un fond sombre.
    static func sheet(luma: [UInt8], width: Int, height: Int) -> NormalizedRect? {
        guard width > 8, height > 8, luma.count == width * height else { return nil }
        let bright: [Bool] = luma.map { $0 > 90 }
        let rows: [Double] = (0..<height).map { (y: Int) -> Double in
            let start: Int = y * width
            return Double(bright[start..<start + width].filter { $0 }.count) / Double(width)
        }
        guard let tall = longestRun(rows, gap: max(1, height / 100)) else { return nil }
        let columns: [Double] = (0..<width).map { (x: Int) -> Double in
            Double(tall.filter { bright[$0 * width + x] }.count) / Double(tall.count)
        }
        guard let wide = longestRun(columns, gap: max(1, width / 60)) else { return nil }
        let share: Double = Double(tall.count * wide.count) / Double(width * height)
        if share < 0.06 || share > 0.85 { return nil }
        let inside: Int = tall.reduce(0) { (sum: Int, y: Int) -> Int in sum + wide.filter { bright[y * width + $0] }.count }
        let outside: Double = Double(bright.filter { $0 }.count - inside) / Double(width * height - tall.count * wide.count)
        if outside > 0.25 { return nil }
        // Un point de marge : le bord réduit tombe rarement pile sur le vrai.
        return clamped(x0: Double(wide.lowerBound - 1) / Double(width), y0: Double(tall.lowerBound - 1) / Double(height),
                       x1: Double(wide.upperBound + 1) / Double(width), y1: Double(tall.upperBound + 1) / Double(height))
    }

    /// La bande où sont les jours et les heures, avec de la marge pour la ligne ratée au bord. Nil si elle remplit déjà l'image.
    static func band(_ lines: [OCRTextLine]) -> NormalizedRect? {
        let cells: [Double] = lines.filter { (line: OCRTextLine) -> Bool in
            if ScheduleTextParser.parseDayHeader(line.text) != nil || !ScheduleTextParser.parseRanges(in: line.text).isEmpty { return true }
            if case .rest = ScheduleTextParser.parseCell(line.text) { return true }
            return false
        }.map { $0.midY }.sorted()
        guard cells.count >= 6, let first = cells.first, let last = cells.last else { return nil }
        let margin: Double = (last - first) * 0.35 + 0.03
        let found: NormalizedRect = clamped(x0: 0, y0: first - margin, x1: 1, y1: last + margin)
        return found.height > 0.7 ? nil : found
    }

    private static func clamped(x0: Double, y0: Double, x1: Double, y1: Double) -> NormalizedRect {
        let left: Double = max(0, x0), top: Double = max(0, y0)
        return NormalizedRect(x: left, y: top, width: min(1, x1) - left, height: min(1, y1) - top)
    }

    /// La plus longue suite de rangées claires à moitié au moins, en enjambant un trait ou une ligne de texte serrée.
    private static func longestRun(_ shares: [Double], gap: Int) -> Range<Int>? {
        var best: Range<Int>? = nil
        var start: Int? = nil
        var last: Int = 0
        for index in shares.indices where shares[index] >= 0.5 {
            if let from = start, index - last <= gap + 1 {
                last = index
                if last + 1 - from > (best?.count ?? 0) { best = from..<last + 1 }
            } else {
                start = index
                last = index
                if best == nil { best = index..<index + 1 }
            }
        }
        return best
    }
}
