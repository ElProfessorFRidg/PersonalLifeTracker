import Foundation

/// Un commerce, une école ou une entreprise que Plans connaît près d'un lieu.
struct PlaceVenue: Codable, Hashable {
    let name: String
    /// Type déduit de la catégorie Plans, nil si elle ne dit rien.
    let type: PlaceType?
    let meters: Double
}

/// Quel nom donner à un lieu. Pur : Plans, l'employeur et l'adresse arrivent en paramètres.
enum PlaceNamingRules {
    /// Au-delà, un commerce voisin n'est plus chez toi, à ton taf ou à ton école.
    static let nearMeters: Double = 80
    static let maxSuggestions: Int = 5

    private static let genericWords: Set<String> = ["taf", "travail", "boulot", "job", "cours", "ecole", "lycee", "fac", "college",
                                                    "courses", "magasin", "sport", "sortie", "autre", "lieu", "nouveau lieu"]
    private static let streetWords: [String] = ["rue", "avenue", "av.", "boulevard", "bd", "place", "chemin", "route", "allee", "impasse", "quai", "cours", "square"]

    /// « Taf », « Cours 2 », « Taf, 4 rue des Tilleuls », « 4 rue des Tilleuls » : un nom mis faute de mieux.
    /// « Domicile » reste un vrai nom : il n'y a rien de mieux à proposer.
    static func isGeneric(_ name: String, address: String = "") -> Bool {
        let key: String = PlaceRules.comparisonKey(name)
        if key.isEmpty { return true }
        let street: String = PlaceRules.comparisonKey(firstPart(address))
        if !street.isEmpty && key == street { return true }
        let parts: [String] = key.components(separatedBy: ",").map { PlaceRules.cleanedName($0) }
        if parts.count > 1 {
            let rest: String = parts.dropFirst().joined(separator: ", ")
            return genericWords.contains(parts[0]) && (rest == street || looksLikeStreet(rest))
        }
        let words: [String] = key.components(separatedBy: " ")
        let base: [String] = words.count > 1 && Int(words.last ?? "") != nil ? Array(words.dropLast()) : words
        return genericWords.contains(base.joined(separator: " "))
    }

    /// Les noms à proposer d'un toucher, du plus probable au moins probable. Jamais un nom déjà pris ni le nom actuel.
    static func suggestions(type: PlaceType?, current: String = "", address: String, venues: [PlaceVenue], employer: String?,
                            existing: [String]) -> [String] {
        var names: [String] = []
        switch type {
        case .domicile:
            names = ["Maison", "Chez moi"]
        case .taf:
            names = [employer ?? ""] + fitting(venues, type: .taf).map { $0.name }
        default:
            names = fitting(venues, type: type).map { $0.name }
        }
        if let type = type, let street = streetName(address) { names.append("\(type.title), \(street)") }
        var seen: Set<String> = [PlaceRules.comparisonKey(current)]
        var result: [String] = []
        for name in names.map({ PlaceRules.cleanedName($0) }) {
            guard PlaceRules.nameIssue(name, existingNames: existing) == nil, seen.insert(PlaceRules.comparisonKey(name)).inserted else { continue }
            result.append(name)
            if result.count == maxSuggestions { break }
        }
        return result
    }

    /// Nom d'un lieu ajouté sans rien écrire. Une école n'est jamais nommée d'après la boulangerie d'à côté.
    static func defaultName(type: PlaceType, found: String?, foundType: PlaceType?, venues: [PlaceVenue], employer: String?) -> String {
        if type == .domicile { return type.title }
        let same: [PlaceVenue] = near(venues).filter { $0.type == type }
        if same.count == 1 { return same[0].name }
        if let found = found, type == .taf || foundType == nil || foundType == type { return found }
        if type == .taf, let employer = employer, !PlaceRules.cleanedName(employer).isEmpty { return PlaceRules.cleanedName(employer) }
        return type.title
    }

    /// Le plus proche d'abord. On peut travailler partout ; une école, un commerce ou une salle doivent en être un, ou être inconnus.
    static func fitting(_ venues: [PlaceVenue], type: PlaceType?) -> [PlaceVenue] {
        let close: [PlaceVenue] = near(venues)
        switch type {
        case .domicile: return []
        case .taf, .autre, nil: return close
        default: return close.filter { $0.type == type } + close.filter { $0.type == nil }
        }
    }

    private static func near(_ venues: [PlaceVenue]) -> [PlaceVenue] {
        return venues.filter { $0.meters <= nearMeters && !PlaceRules.cleanedName($0.name).isEmpty }.sorted { $0.meters < $1.meters }
    }

    /// « rue des Tilleuls » pour « 4 rue des Tilleuls, 94190 Villeneuve ».
    static func streetName(_ address: String) -> String? {
        let words: [String] = PlaceRules.cleanedName(firstPart(address)).components(separatedBy: " ").filter { !$0.isEmpty }
        let named: [String] = Array(words.drop(while: { $0.first?.isNumber == true || ["bis", "ter"].contains($0.lowercased()) }))
        let street: String = named.joined(separator: " ")
        return looksLikeStreet(PlaceRules.comparisonKey(street)) ? street.prefix(1).lowercased() + street.dropFirst() : nil
    }

    private static func looksLikeStreet(_ key: String) -> Bool {
        let words: [String] = key.components(separatedBy: " ").filter { $0.first?.isNumber != true && !["bis", "ter"].contains($0) }
        return words.count > 1 && streetWords.contains(words[0])
    }

    private static func firstPart(_ address: String) -> String {
        return address.components(separatedBy: ",").first ?? ""
    }
}
