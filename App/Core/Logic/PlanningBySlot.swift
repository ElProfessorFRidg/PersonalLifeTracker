import Foundation

/// « Vendredi 15 », puis « ouverture (9h-15h) : Léa, Tom » : un planning rangé par créneau, chacun retrouve sa ligne. Pur.
enum PlanningBySlot {
    private static let time: String = "\\d{1,2}\\s?(?:h|:)?\\s?(?:[0-5]\\d)?"
    private static let name: String = "\\p{Lu}[\\p{Ll}'’-]+(?:[ ]\\p{Lu}[\\p{Ll}'’-]*\\.?)?"
    private static let slot: NSRegularExpression? = try? NSRegularExpression(
        pattern: "^[^\\p{L}\\d]*(?:[^\\d\\n:]{0,25}?)[ (]*(?:de\\s+)?(\(time)\\s?(?:-|–|→|/|à)\\s?\(time))\\s*\\)?\\s*(?::|→|=>|-|–)\\s*(\(name)(?:\\s*(?:,|/|&|\\+|et)\\s*\(name))*)\\s*\\.?\\s*$")
    private static let day: String = "(?i)^\\W*(?:(?:le\\s+)?(?:lun|mar|mer|jeu|ven|sam|dim)[a-zé]*\\.?(?:\\s+\\d{1,2}(?:er)?(?:/\\d{1,2})?(?:\\s+[a-zéû]{3,9}\\.?)?)?|\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?|\\d{1,2}(?:er)?\\s+(?:janv|f[ée]vr|mars|avr|mai|juin|juil|ao[uû]t|sept|oct|nov|d[ée]c)[a-zéû]*\\.?)\\s*:?\\W*$"

    /// Le même message, une ligne par personne : « Léa : vendredi 15 9h-15h ». Sans deux prénoms côte à côte, rien ne change : « Caisse » n'est pas quelqu'un.
    static func byPerson(_ text: String) -> String {
        guard text.contains("\n"), let regex = slot else { return text }
        var result: [String] = []
        var current: String? = nil
        var hasTeam: Bool = false
        for line in text.components(separatedBy: "\n") {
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
            let people: [String] = String(line[list]).replacingOccurrences(of: "\\s*(?:,|/|&|\\+|\\bet\\b)\\s*", with: "\n", options: .regularExpression)
                .components(separatedBy: "\n").filter { !$0.isEmpty }
            if people.count > 1 { hasTeam = true }
            result += people.map { "\($0) : \(today) \(line[range])" }
        }
        return hasTeam ? result.joined(separator: "\n") : text
    }
}
