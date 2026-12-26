import Foundation

/// Ce qu'une copie découpe en plusieurs lignes : le mois en titre, le début et la fin l'un sous l'autre. Remis sur une ligne avant la lecture. Pur.
enum PlanningLines {
    static func joined(_ text: String) -> String {
        if !text.contains("\n") { return text }
        return clocks(months(text.components(separatedBy: "\n"))).joined(separator: "\n")
    }

    private static func matches(_ line: String, _ pattern: String) -> Bool {
        return line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// « Janvier », puis « 16 : 10h-18h » : le mois vaut pour les lignes qui suivent.
    private static func months(_ lines: [String]) -> [String] {
        let names: String = "(?:janvier|f[ée]vrier|mars|avril|mai|juin|juillet|ao[uû]t|septembre|octobre|novembre|d[ée]cembre)"
        var month: String? = nil
        return lines.map { (line: String) -> String in
            let clean: String = line.trimmingCharacters(in: .whitespaces)
            if matches(clean, "^(?:(?:mon |ton )?planning (?:de |d['’])?)?\(names)(?: 20\\d{2})?\\s*:?$") {
                month = clean.range(of: names + "(?: 20\\d{2})?", options: [.regularExpression, .caseInsensitive]).map { String(clean[$0]) }
                return ""
            }
            guard let month, let day = clean.range(of: "^\\d{1,2}(?:er)?(?=\\s*(?::|-|–|\\s)\\s*(?:de\\s+)?(?:\\d{1,2}\\s?(?:h|:)|repos|off))", options: [.regularExpression, .caseInsensitive]) else { return line }
            // « 9 : 30 » serait une heure, pas le 9.
            if matches(clean, "^\\d{1,2}\\s*:\\s*\\d{2}(?!\\s?(?:h|:))") { return line }
            let rest: String = String(clean[day.upperBound...]).replacingOccurrences(of: "^\\s*[:–-]\\s*", with: " : ", options: .regularExpression)
            return "\(clean[day]) \(month)\(rest)"
        }
    }

    /// « 10:00 » puis « 18:00 », seules sur leur ligne : une plage. Deux ou quatre à la suite, sinon on ne devine pas.
    private static func clocks(_ lines: [String]) -> [String] {
        func isClock(_ line: String) -> Bool { return matches(line.trimmingCharacters(in: .whitespaces), "^\\d{1,2}\\s?(?:h|:)\\s?\\d{0,2}$") }
        var result: [String] = []
        var index: Int = 0
        while index < lines.count {
            var end: Int = index
            while end < lines.count, isClock(lines[end]) { end += 1 }
            let count: Int = end - index
            if count == 2 || count == 4 {
                let own: [String] = lines[index..<end].map { $0.trimmingCharacters(in: .whitespaces) }
                for pair in stride(from: 0, to: count, by: 2) { result.append("\(own[pair])-\(own[pair + 1])") }
                index = end
            } else if count > 0 {
                result += lines[index..<end]
                index = end
            } else {
                result.append(lines[index])
                index += 1
            }
        }
        return result
    }
}
