import Foundation

/// Ce que vaut une lecture de planning, pour comparer deux lectures de la même page. Le total imprimé sous chaque nom sert de juge :
/// « 11:00 » lu à la place de « 14:00 » ne se voit que là. Pur.
struct ScheduleReading {
    struct Row {
        let band: NormalizedRect?
        /// Le total imprimé tombe juste, tombe à côté, ou n'est pas écrit.
        let matchesTotal: Bool?
        let unreadable: Int
        let shifts: Int
        let empty: Int
        /// Heures lues sans certitude, que rien ne confirme.
        let blurred: Int

        var isDoubtful: Bool { return matchesTotal == false || unreadable + blurred > 0 }
    }

    let lines: [OCRTextLine]
    let rows: [Row]
    let isChosen: Bool

    /// Au-delà, juger chaque ligne coûterait trop cher.
    static let maximum: Int = 60

    init(_ lines: [OCRTextLine], options: ScheduleParseOptions) {
        self.lines = lines
        let first: ScheduleParseResult = ScheduleReader.read(lines: lines, options: options)
        isChosen = first.chosenRowIndex != nil
        if first.rowNames == [""] {
            rows = [ScheduleReading.row(first)]
        } else if first.failure == .noText || first.failure == .noHeader || first.rowNames.count > ScheduleReading.maximum {
            rows = []
        } else {
            rows = first.rowNames.indices.map { (index: Int) -> Row in
                var one: ScheduleParseOptions = options
                one.forcedRowIndex = index
                return ScheduleReading.row(ScheduleReader.read(lines: lines, options: one))
            }
        }
    }

    private static func row(_ result: ScheduleParseResult) -> Row {
        return Row(band: result.highlight, matchesTotal: result.matchesTotal, unreadable: result.unreadable.count,
                   shifts: result.shifts.count, empty: result.emptyCellCount,
                   blurred: result.shifts.filter { $0.reason == ScheduleTextParser.blurredReason }.count)
    }

    /// Un tableau d'équipe, ou la semaine d'une seule personne avec des heures.
    var isTable: Bool { return rows.count >= 2 || rows.reduce(0) { $0 + $1.shifts } >= 2 }

    var isDoubtful: Bool { return !isTable || rows.contains { $0.isDoubtful } }

    var hasEmptyCells: Bool { return rows.contains { $0.empty > 0 } }

    var score: Int {
        if !isTable { return 0 }
        return (isChosen ? 100 : 0) + rows.reduce(0) { (sum: Int, row: Row) -> Int in
            let total: Int = row.matchesTotal.map { $0 ? 12 : -12 } ?? 0
            return sum + 20 + total + min(7, row.shifts) - 3 * row.unreadable - 2 * row.blurred - row.empty
        }
    }

    /// Les lignes qui ne tombent pas juste ici sont reprises dans l'autre lecture, si elles y tombent juste. Même image, mêmes positions.
    func completed(by other: ScheduleReading, options: ScheduleParseOptions) -> ScheduleReading {
        let best: ScheduleReading = other.score > score ? other : self
        let second: ScheduleReading = other.score > score ? self : other
        if best.rows.count != second.rows.count { return best }
        var result: ScheduleReading = best.rows.contains { $0.blurred > 0 } ? ScheduleReading(best.confirmed(by: second), options: options) : best
        for index in best.rows.indices where best.rows[index].isDoubtful && !second.rows[index].isDoubtful {
            guard let old = result.rows[index].band, let new = second.rows[index].band else { continue }
            let mixed: [OCRTextLine] = result.lines.filter { !ScheduleReading.isInside($0, old) } + second.lines.filter { ScheduleReading.isInside($0, new) }
            let candidate: ScheduleReading = ScheduleReading(mixed, options: options)
            if candidate.rows.count == result.rows.count && candidate.score > result.score { result = candidate }
        }
        return result
    }

    /// Les mêmes heures lues deux fois au même endroit : elles sont sûres.
    private func confirmed(by other: ScheduleReading) -> [OCRTextLine] {
        return lines.map { (line: OCRTextLine) -> OCRTextLine in
            let ranges: [ShiftTimeRange] = ScheduleTextParser.parseRanges(in: line.text)
            guard line.confidence < 0.9, !ranges.isEmpty, other.lines.contains(where: { (twin: OCRTextLine) -> Bool in
                abs(twin.midX - line.midX) < line.width / 2 && abs(twin.midY - line.midY) < line.height / 2
                    && ScheduleTextParser.parseRanges(in: ScheduleLineCleaner.repairTimes(twin.text)) == ranges
            }) else { return line }
            return OCRTextLine(text: line.text, minX: line.minX, minY: line.minY, width: line.width, height: line.height, confidence: 0.9)
        }
    }

    private static func isInside(_ line: OCRTextLine, _ band: NormalizedRect) -> Bool {
        return line.midY >= band.y && line.midY <= band.y + band.height && line.midX >= band.x && line.midX <= band.x + band.width
    }
}
