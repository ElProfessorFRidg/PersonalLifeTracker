import Foundation

/// Codes d'horaires d'un planning : « M », « S1 », « Matin ». Lus dans la légende, ou appris quand tu donnes leurs heures. Pur.
enum ShiftCodes {
    static let defaultsKey: String = "plt.planning.codes"

    /// Forme comparable d'une case qui ressemble à un code : courte, avec une lettre, sans heure. nil sinon.
    static func key(_ text: String) -> String? {
        let folded: String = ScheduleTextParser.fold(text).trimmingCharacters(in: CharacterSet(charactersIn: " .:*()"))
        guard (1...12).contains(folded.count), folded.contains(where: { $0.isLetter }), folded.split(separator: " ").count <= 2,
              ScheduleTextParser.parseRanges(in: folded).isEmpty else { return nil }
        return folded.uppercased()
    }

    /// « M = 6h-14h », « S : 14h-22h   N : 22h-6h », ou le code et ses heures dans deux cases côte à côte sous le tableau.
    static func legend(_ lines: [OCRTextLine]) -> [String: [ShiftTimeRange]] {
        var found: [String: [ShiftTimeRange]] = [:]
        guard let pattern = try? NSRegularExpression(pattern: "(\\p{L}[\\p{L}\\d+*]{0,11})\\s*[=:(]\\s*(?=\\d)") else { return found }
        for line in lines {
            let text: NSString = line.text as NSString
            let matches: [NSTextCheckingResult] = pattern.matches(in: line.text, range: NSRange(location: 0, length: text.length))
            for (index, match) in matches.enumerated() {
                let end: Int = index + 1 < matches.count ? matches[index + 1].range.location : text.length
                let from: Int = match.range.location + match.range.length
                guard let code = key(text.substring(with: match.range(at: 1))) else { continue }
                let ranges: [ShiftTimeRange] = ScheduleTextParser.parseRanges(in: text.substring(with: NSRange(location: from, length: end - from)))
                if !ranges.isEmpty { found[code] = found[code] ?? ranges }
            }
        }
        let height: Double = ScheduleTextParser.median(lines.map { $0.height })
        for row in ScheduleTextParser.clusterRows(lines, tolerance: max(0.006, height * 0.6)) where (2...3).contains(row.lines.count) {
            let cells: [OCRTextLine] = row.lines.sorted { $0.midX < $1.midX }
            let timed: [[ShiftTimeRange]] = cells.map { ScheduleTextParser.parseRanges(in: $0.text) }
            guard let code = key(cells[0].text), timed.filter({ !$0.isEmpty }).count == 1, let ranges = timed.first(where: { !$0.isEmpty }) else { continue }
            found[code] = found[code] ?? ranges
        }
        return found
    }

    // MARK: Codes appris

    static func saved(_ defaults: UserDefaults = .standard) -> [String: [ShiftTimeRange]] {
        return (defaults.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]).compactMapValues { decode($0) }
    }

    static func save(_ codes: [String: [ShiftTimeRange]], _ defaults: UserDefaults = .standard) {
        defaults.set(codes.mapValues { encode($0) }, forKey: defaultsKey)
    }

    static func encode(_ ranges: [ShiftTimeRange]) -> String {
        return ranges.map { "\($0.startMinutes)-\($0.endMinutes)" }.joined(separator: ",")
    }

    static func decode(_ text: String) -> [ShiftTimeRange]? {
        let ranges: [ShiftTimeRange] = text.components(separatedBy: ",").compactMap { (part: String) -> ShiftTimeRange? in
            let ends: [Int] = part.components(separatedBy: "-").compactMap { Int($0) }
            guard ends.count == 2, (0..<1440).contains(ends[0]), ends[1] > ends[0], ends[1] <= ends[0] + 1440 else { return nil }
            return ShiftTimeRange(startMinutes: ends[0], endMinutes: ends[1], crossesMidnight: ends[1] > 1440)
        }
        return ranges.isEmpty ? nil : ranges
    }
}
