import Foundation

/// Un tableau copié depuis un mail ou un tableur : une ligne de jours, puis une ligne par personne.
/// Chaque ligne devient « Aubin lundi 9h-13h, mercredi 14h-20h », que la lecture des messages comprend. Pur.
enum PastedTable {
    private static let hour: String = "\\d{1,2}\\s?(?:h|:|-|–|/|à)\\s?\\d{0,2}"
    private static let rest: String = "(?i)^(?:repos|off|cp|rtt|rh|cong[ée]s?|absente?|maladie|cours|[ée]cole|cfa|formation)$"

    /// Autant de lignes à la sortie qu'à l'entrée. Sans tableau, le texte ne change pas.
    static func flattened(_ text: String) -> String {
        for separator in ["\t", "|", ";"] where text.contains(separator) {
            if let result = flattened(text, separator: separator) { return result }
        }
        return text
    }

    private static func cells(_ line: String, _ separator: String) -> [String] {
        var line: String = line
        if separator == "|" {
            line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("|") { line.removeFirst() }
            if line.hasSuffix("|") { line.removeLast() }
        }
        return line.components(separatedBy: separator).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isDay(_ cell: String) -> Bool {
        return cell.count <= 24 && ScheduleTextParser.parseDayHeader(cell) != nil && ScheduleTextParser.parseRanges(in: cell).isEmpty
    }

    private static func flattened(_ text: String, separator: String) -> String? {
        var days: [Int: String] = [:]
        var name: String = ""
        var rows: Int = 0
        let lines: [String] = text.components(separatedBy: "\n").map { (line: String) -> String in
            let cells: [String] = cells(line, separator)
            let found: [Int] = cells.indices.filter { isDay(cells[$0]) }
            if found.count >= 3, found.count >= cells.filter({ !$0.isEmpty }).count - 2 {
                days = Dictionary(uniqueKeysWithValues: found.map { ($0, cells[$0]) })
                name = ""
                return "-"
            }
            guard let first = days.keys.min(), cells.count > first, line.contains(separator) else {
                if !line.trimmingCharacters(in: .whitespaces).isEmpty { days = [:] }
                return line
            }
            // Une ligne sans nom suit la personne du dessus : son après-midi.
            let own: String = cells.prefix(first).first { $0.contains(where: { $0.isLetter }) } ?? ""
            if !own.isEmpty { name = own }
            let parts: [String] = days.keys.sorted().compactMap { (index: Int) -> String? in
                guard index < cells.count, let day = days[index] else { return nil }
                let cell: String = cells[index]
                let isRead: Bool = cell.range(of: hour, options: .regularExpression) != nil || cell.range(of: rest, options: .regularExpression) != nil
                return isRead ? "\(day) \(cell)" : nil
            }
            rows += 1
            return parts.isEmpty ? "-" : (name.isEmpty ? "" : name + " ") + parts.joined(separator: ", ")
        }
        return rows > 0 ? lines.joined(separator: "\n") : nil
    }
}
