import Foundation

/// Un tableau copié depuis un mail ou un tableur : une ligne de jours, puis une ligne par personne.
/// Chaque ligne devient « Aubin lundi 9h-13h, mercredi 14h-20h », que la lecture des messages comprend. Pur.
enum PastedTable {
    private static let hour: String = "\\d{1,2}\\s?(?:h|:|-|–|/|à)\\s?\\d{0,2}"
    private static let rest: String = "(?i)^(?:repos|off|cp|rtt|rh|cong[ée]s?|absente?|maladie|cours|[ée]cole|cfa|formation)$"

    /// Autant de lignes à la sortie qu'à l'entrée. Sans tableau, le texte ne change pas.
    static func flattened(_ raw: String) -> String {
        let text: String = raw.components(separatedBy: "\n").map { lettered($0) }.joined(separator: "\n")
        for separator in ["\t", "|", ";"] where text.contains(separator) {
            if let result = flattened(text, separator: separator) { return result }
        }
        if text.contains("  "), let tabbed = tabbed(text), let result = flattened(tabbed, separator: "\t") { return result }
        if let tabbed = spaced(text), let result = flattened(tabbed, separator: "\t") { return result }
        return raw
    }

    /// « LUN MAR MER JEU » puis « Aubin R 9-13 14-20 R » : une seule espace entre les cases. Il en faut pile une par jour.
    private static func spaced(_ text: String) -> String? {
        let day: String = "(?:lun|mar|mer|jeu|ven|sam|dim)(?:di|credi|dredi|edi|anche)?\\.?"
        let header: String = "(?i)^\\s*(?:\(day)(?: \\d{1,2}(?:/\\d{1,2})?)?\\s*){3,7}$"
        let clock: String = "\\d{1,2}(?:[h:]\\d{0,2})?"
        let cell: String = "(?i)^(?:\(clock)[-–/]\(clock)|r|rh|repos|off|cp|rtt|cong[ée]s?|x|-|–|—)$"
        var count: Int = 0
        var rows: Int = 0
        let lines: [String] = text.components(separatedBy: "\n").map { (line: String) -> String in
            if line.range(of: header, options: .regularExpression) != nil {
                let days: [String] = DonneesText.matches("(?i)\(day)(?: \\d{1,2}(?:/\\d{1,2})?)?", in: line).compactMap { $0.first }.map { fullDay($0) }
                count = days.count
                return ([""] + days).joined(separator: "\t")
            }
            guard count > 0 else { return line }
            let tight: String = line.replacingOccurrences(of: "(?<=[\\dh])\\s*[-–]\\s*(?=\\d)", with: "-", options: .regularExpression)
            // « 9-13 - 14-18 » : le tiret seul est un jour vide, sauf s'il manque des cases sans lui.
            let plain: [String] = line.split(separator: " ").map { String($0) }
            let isWhole: Bool = plain.count >= count && plain.suffix(count).allSatisfy { $0.range(of: cell, options: .regularExpression) != nil }
            let parts: [String] = isWhole ? plain : tight.split(separator: " ").map { String($0) }
            guard parts.count >= count, parts.count <= count + 3 else { return line }
            let cells: [String] = Array(parts.suffix(count))
            let name: [String] = Array(parts.dropLast(count))
            guard cells.allSatisfy({ $0.range(of: cell, options: .regularExpression) != nil }), cells.contains(where: { $0.contains(where: { $0.isNumber }) }),
                  name.allSatisfy({ (word: String) -> Bool in word.contains(where: { $0.isLetter }) && !word.contains(where: { $0.isNumber }) }) else { return line }
            rows += 1
            return ([name.joined(separator: " ")] + cells).joined(separator: "\t")
        }
        return rows > 0 ? lines.joined(separator: "\n") : nil
    }

    /// « MAR 19 » : « mardi 19 ».
    private static func fullDay(_ said: String) -> String {
        let names: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
        let start: String = String(said.lowercased().prefix(3))
        guard let name = names.first(where: { $0.hasPrefix(start) }) else { return said }
        return name + (said.firstIndex(of: " ").map { String(said[$0...]) } ?? "")
    }

    /// « L 18  M 19  M 20 », « L  M  M  J  V » : les jours en une lettre, seuls sur leur ligne, remis en entier.
    private static func lettered(_ line: String) -> String {
        let pattern: String = "(?<![\\p{L}\\d])([LMJVSD])\\.?(?: ?(\\d{1,2}))?(?![\\p{L}\\d])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return line }
        let found: [NSTextCheckingResult] = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
        guard (3...7).contains(found.count), regex.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "").allSatisfy({ " \t|;,".contains($0) }) else { return line }
        let letters: String = found.compactMap { Range($0.range(at: 1), in: line).map { String(line[$0]) } }.joined()
        let numbers: Int = found.filter { $0.range(at: 2).location != NSNotFound }.count
        // Une semaine se lit dans l'ordre : « LMMJV » n'a qu'une place dans « LMMJVSD ».
        let week: String = "LMMJVSDLMMJVSD"
        guard numbers == 0 || numbers == found.count, let place = week.range(of: letters) else { return line }
        let first: Int = week.distance(from: week.startIndex, to: place.lowerBound)
        let names: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
        var result: String = line
        for (index, match) in found.enumerated().reversed() {
            guard let whole = Range(match.range, in: line) else { continue }
            let number: String = Range(match.range(at: 2), in: line).map { " " + line[$0] } ?? ""
            result.replaceSubrange(whole, with: names[(first + index) % 7] + number)
        }
        return result
    }

    /// Des colonnes alignées par des espaces. Une ligne qui n'a pas une case par jour reste telle quelle : on ne devine pas la colonne.
    private static func tabbed(_ text: String) -> String? {
        var count: Int = 0
        var rows: Int = 0
        let lines: [String] = text.components(separatedBy: "\n").map { (line: String) -> String in
            let cells: [String] = line.replacingOccurrences(of: "\\s{2,}", with: "\t", options: .regularExpression).components(separatedBy: "\t")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let days: [String] = cells.filter { isDay($0) }
            if days.count >= 3, days.count >= cells.count - 1, days == Array(cells.suffix(days.count)) {
                count = days.count
                return ([""] + days).joined(separator: "\t")
            }
            guard count > 0, let first = cells.first, !isDay(first), cells.count == count || cells.count == count + 1 else { return line }
            // Sans prénom devant, la première case est déjà un jour.
            let isHour: Bool = first.range(of: hour, options: .regularExpression) != nil || first.range(of: rest, options: .regularExpression) != nil
            guard isHour == (cells.count == count) else { return line }
            rows += 1
            return (isHour ? [""] + cells : cells).joined(separator: "\t")
        }
        return rows > 0 ? lines.joined(separator: "\n") : nil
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
                let cell: String = cells[index].uppercased() == "R" ? "repos" : cells[index]
                let isRead: Bool = cell.range(of: hour, options: .regularExpression) != nil || cell.range(of: rest, options: .regularExpression) != nil
                return isRead ? "\(day) \(cell)" : nil
            }
            rows += 1
            return parts.isEmpty ? "-" : (name.isEmpty ? "" : name + " ") + parts.joined(separator: ", ")
        }
        return rows > 0 ? lines.joined(separator: "\n") : nil
    }
}
