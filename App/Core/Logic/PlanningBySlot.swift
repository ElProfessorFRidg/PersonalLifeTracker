import Foundation

/// « Vendredi 15 », puis « ouverture (9h-15h) : Léa, Tom » : un planning rangé par créneau, chacun retrouve sa ligne. Pur.
enum PlanningBySlot {
    private static let time: String = "\\d{1,2}\\s?(?:[hH]|:)?\\s?(?:[0-5]\\d)?"
    private static let range: String = "(?:de\\s+)?(\(time)\\s?(?:-|–|→|/|à)\\s?\(time))"
    private static let name: String = "\\p{Lu}[\\p{L}'’-]+(?:[ ]\\p{Lu}[\\p{L}'’-]*\\.?)?"
    private static let slot: NSRegularExpression? = try? NSRegularExpression(
        pattern: "^[^\\p{L}\\d]*(?:[^\\d\\n:]{0,25}?:?)[ (]*\(range)\\s*\\)?\\s*(?::|→|=>|-|–|➡️?)\\s*(\(name)(?:\\s*(?:,|/|&|\\+|\\bet\\b|\\bET\\b)\\s*\(name))*)\\s*\\.?\\s*$")
    private static let alone: String = "^[^\\p{L}\\d]*(?:\\p{L}+\\s*:?\\s*)?[ (]*\(range)\\s*\\)?\\s*:?\\s*$"
    private static let day: String = "(?i)^\\W*(?:(?:le\\s+)?(?:lun|mar|mer|jeu|ven|sam|dim)[a-zé]*\\.?(?:\\s+\\d{1,2}(?:er)?(?:/\\d{1,2}(?:/\\d{2,4})?)?(?:\\s+[a-zéû]{3,9}\\.?(?:\\s+20\\d{2})?)?)?|\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?|\\d{1,2}(?:er)?\\s+(?:janv|f[ée]vr|mars|avr|mai|juin|juil|ao[uû]t|sept|oct|nov|d[ée]c)[a-zéû]*\\.?(?:\\s+20\\d{2})?)\\s*:?\\W*$"

    /// Le même message, une ligne par personne : « Léa : vendredi 15 9h-15h ». Sans ton prénom ni deux prénoms côte à côte, rien ne change : « Caisse » n'est pas quelqu'un.
    static func byPerson(_ raw: String, names: [String] = []) -> String {
        let text: String = byDays(raw, names: names)
        guard text.contains("\n"), let regex = slot else { return text }
        func isMe(_ person: String) -> Bool { return !names.isEmpty && ScheduleTextParser.nameScore(rowName: person, variants: names) >= 0.6 }
        var result: [String] = []
        var current: String? = nil
        var hasTeam: Bool = false
        for line in stacked(text.components(separatedBy: "\n"), isMe: isMe) {
            if line.range(of: day, options: .regularExpression) != nil {
                current = line.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
                result.append(line)
                continue
            }
            guard let today = current, let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(m.range(at: 1), in: line), let list = Range(m.range(at: 2), in: line) else {
                result.append(line)
                continue
            }
            let people: [String] = String(line[list]).replacingOccurrences(of: "\\s*(?:,|/|&|\\+|\\bet\\b|\\bET\\b)\\s*", with: "\n", options: .regularExpression)
                .components(separatedBy: "\n").filter { !$0.isEmpty }
            // « CAISSE, RAYON » : des postes, sauf si ton prénom est dans le message.
            if people.contains(where: isMe) || (people.count > 1 && people.allSatisfy { $0 != $0.uppercased() }) { hasTeam = true }
            result += people.map { "\($0.capitalized) : \(today) \(line[range])" }
        }
        return hasTeam ? result.joined(separator: "\n") : text
    }

    private static let weekday: String = "(?:[lL]undi|[mM]ardi|[mM]ercredi|[jJ]eudi|[vV]endredi|[sS]amedi|[dD]imanche)"
    private static let shared: NSRegularExpression? = try? NSRegularExpression(pattern: "^[^\\p{L}\\d]*(?:[^\\d\\n:]{0,25}?:?)[ (]*\(range)\\s*\\)?\\s*(?::|→|=>|-|–)\\s*(?=\\p{Lu})(.+)$")
    private static let turn: NSRegularExpression? = try? NSRegularExpression(pattern: "(?!\(weekday)\\b)(\(name))\\s*:?((?:(?:\\s|,|&|/|\\+|\\bet\\b)+\(weekday)\\b)+)")

    /// « Ouverture 7h-14h : Aubin lundi mardi, Léa mercredi » : chacun ses jours, une ligne par personne.
    private static func byDays(_ text: String, names: [String]) -> String {
        guard let shared = shared, let turn = turn else { return text }
        var people: Set<String> = []
        var hasMe: Bool = false
        let lines: [String] = text.components(separatedBy: "\n").flatMap { (line: String) -> [String] in
            guard let m = shared.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), let hours = Range(m.range(at: 1), in: line), let rest = Range(m.range(at: 2), in: line) else { return [line] }
            let said: String = String(line[rest])
            let whole: NSRange = NSRange(said.startIndex..., in: said)
            let found: [NSTextCheckingResult] = turn.matches(in: said, range: whole)
            // Tout doit être un prénom et ses jours, sinon la ligne reste comme elle est.
            let left: String = turn.stringByReplacingMatches(in: said, range: whole, withTemplate: "")
            guard !found.isEmpty, !left.replacingOccurrences(of: "\\bet\\b", with: "", options: .regularExpression).contains(where: { $0.isLetter || $0.isNumber }) else { return [line] }
            return found.compactMap { (one: NSTextCheckingResult) -> String? in
                guard let who = Range(one.range(at: 1), in: said), let when = Range(one.range(at: 2), in: said) else { return nil }
                let person: String = String(said[who])
                people.insert(person)
                if !names.isEmpty, ScheduleTextParser.nameScore(rowName: person, variants: names) >= 0.6 { hasMe = true }
                return "\(person) : \(said[when].trimmingCharacters(in: .whitespaces)) \(line[hours])"
            }
        }
        return hasMe || people.count > 1 ? lines.joined(separator: "\n") : text
    }

    /// « 9h-15h », puis un prénom par ligne : remis à la suite, si le tien y est.
    private static func stacked(_ lines: [String], isMe: (String) -> Bool) -> [String] {
        var result: [String] = []
        var index: Int = 0
        var hasMe: Bool = false
        while index < lines.count {
            let line: String = lines[index].trimmingCharacters(in: .whitespaces)
            index += 1
            guard line.range(of: alone, options: .regularExpression) != nil else {
                result.append(line)
                continue
            }
            var people: [String] = []
            while index < lines.count {
                let next: String = lines[index].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-•*")))
                guard next.range(of: "^\(name)$", options: .regularExpression) != nil, next.range(of: day, options: .regularExpression) == nil else { break }
                people.append(next)
                index += 1
            }
            if people.contains(where: isMe) { hasMe = true }
            result.append(people.isEmpty ? line : "\(line.trimmingCharacters(in: CharacterSet(charactersIn: ": "))) : \(people.joined(separator: ", "))")
        }
        return hasMe ? result : lines
    }
}
