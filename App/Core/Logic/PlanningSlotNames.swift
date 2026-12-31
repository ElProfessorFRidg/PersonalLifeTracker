import Foundation

/// « Service du midi : mardi, jeudi », et plus bas « midi 11h30-15h, soir 18h30-23h » : chaque nom de service devient ses heures. Pur.
enum PlanningSlotNames {
    private static let slotName: String = "matin(?:[ée]e)?s?|midis?|apr[eè]s-midis?|aprems?|soir(?:[ée]e)?s?|nuits?|journ[ée]es?|ouvertures?|fermetures?"
    private static let clock: String = "\\d{1,2}\\s?(?:[hH]|:)?\\s?(?:[0-5]\\d)?"
    private static let entry: String = "(?:(?:le|la|l'|de|du|service)\\s*)*(\(slotName))\\s*[:=]?\\s*(?:de\\s+|\\()?(\(clock)\\s?(?:-|–|→|/|à)\\s?\(clock))\\)?"
    private static let hasDay: String = "(?i)\\b(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)s?|(?:lun|mar|mer|jeu|ven|sam|dim)\\.?|\\d{1,2}/\\d{1,2})(?!\\p{L})"

    static func filled(_ text: String) -> String {
        guard text.contains("\n") else { return text }
        var lines: [String] = text.components(separatedBy: "\n")
        guard let at = lines.firstIndex(where: { hours(in: $0) != nil }), let hours = hours(in: lines[at]) else { return text }
        var used: Int = 0
        for index in lines.indices where index != at {
            guard let line = filled(lines[index], hours: hours) else { continue }
            lines[index] = line
            used += 1
        }
        if used == 0 { return text }
        lines[at] = "-"
        return lines.joined(separator: "\n")
    }

    /// Une ligne qui ne dit que des noms et leurs heures, au moins deux, sans jour.
    private static func hours(in line: String) -> [String: String]? {
        guard line.range(of: hasDay, options: .regularExpression) == nil, let regex = try? NSRegularExpression(pattern: "(?i)" + entry) else { return nil }
        let whole: NSRange = NSRange(line.startIndex..., in: line)
        let left: String = regex.stringByReplacingMatches(in: line, range: whole, withTemplate: "")
        guard !left.replacingOccurrences(of: "(?i)\\b(?:et|les?|la|nos|horaires?|heures?|service|l[ée]gende)\\b", with: "", options: .regularExpression).contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        var found: [String: String] = [:]
        for match in regex.matches(in: line, range: whole) {
            guard let name = Range(match.range(at: 1), in: line), let range = Range(match.range(at: 2), in: line) else { continue }
            found[key(String(line[name]))] = String(line[range]).trimmingCharacters(in: .whitespaces)
        }
        return found.count > 1 ? found : nil
    }

    /// « matinées », « Matin » et « matin » sont le même service.
    private static func key(_ word: String) -> String {
        let folded: String = DonneesText.fold(word)
        if folded.hasPrefix("apr") { return "aprem" }
        return ["matin", "midi", "soir", "nuit", "journ", "ouvert", "fermet"].first { folded.hasPrefix($0) } ?? folded
    }

    /// Une ligne avec un jour et des services, sans heure écrite.
    private static func filled(_ line: String, hours: [String: String]) -> String? {
        guard line.range(of: hasDay, options: .regularExpression) != nil,
              line.range(of: "\\d\\s?(?:h|H|:\\d)|\\d\\s?[-–]\\s?\\d", options: .regularExpression) == nil else { return nil }
        // « Service du midi : mardi, jeudi » : les jours d'abord.
        let first: String = "(?i)^\\W*(?:(?:le|la|les|l'|du|de|service|services|[ée]quipe)\\s*)*(\(slotName))\\s*(?::|=|→|-)\\s*(.+)$"
        if let regex = try? NSRegularExpression(pattern: first), let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let name = Range(match.range(at: 1), in: line), let days = Range(match.range(at: 2), in: line), let range = hours[key(String(line[name]))] {
            let said: String = String(line[days])
            if said.range(of: "(?i)\\b(?:\(slotName))\\b", options: .regularExpression) == nil { return "\(said) \(range)" }
        }
        guard let regex = try? NSRegularExpression(pattern: "(?i)(?:\\ble\\s+)?(?<!\\p{L})(\(slotName))(?!\\p{L})") else { return nil }
        var result: String = line
        var count: Int = 0
        for match in regex.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed() {
            guard let whole = Range(match.range, in: line), let name = Range(match.range(at: 1), in: line), let range = hours[key(String(line[name]))] else { continue }
            result.replaceSubrange(whole, with: range)
            count += 1
        }
        return count > 0 ? result : nil
    }
}
