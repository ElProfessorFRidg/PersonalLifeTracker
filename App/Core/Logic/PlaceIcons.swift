import Foundation

/// Famille d'un pictogramme : elle donne sa couleur sur la carte. Un taf et des cours gardent la leur.
enum PlaceIconFamily: String, CaseIterable, Identifiable {
    case sport, manger, boire, fete, transport, achats, soins, service, nature, maison, etudes, taf, autre

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .sport: return "Sport"
        case .manger: return "Manger"
        case .boire: return "Boire un verre"
        case .fete: return "Sortir"
        case .transport: return "Transports"
        case .achats: return "Achats"
        case .soins: return "Soins"
        case .service: return "Services"
        case .nature: return "Dehors"
        case .maison: return "Chez toi"
        case .etudes: return "Études"
        case .taf: return "Taf"
        case .autre: return "Autre"
        }
    }

    /// Fond du repère, le même en clair et en sombre : le dessin blanc s'y lit toujours.
    var hex: UInt32 {
        switch self {
        case .sport: return 0xD9520A
        case .manger: return 0xC8352E
        case .boire: return 0xA06600
        case .fete: return 0x8A3FD6
        case .transport: return 0x4B45D6
        case .achats: return 0x2D74C8
        case .soins: return 0x0A828D
        case .service: return 0x5C6679
        case .nature: return 0x4A8320
        case .maison: return 0x8A5A3C
        case .etudes: return 0xC5308F
        case .taf: return 0x0B7A4D
        case .autre: return 0x5C6679
        }
    }
}

/// Le pictogramme d'un lieu. `id` est aussi le nom du dessin (« lieu-<id> »). Pur.
struct PlaceIcon: Identifiable, Hashable {
    let id: String
    let title: String
    let family: PlaceIconFamily
    /// Mots et enseignes du nom qui le désignent.
    let words: [String]

    var asset: String { return "lieu-" + id }

    init(_ id: String, _ title: String, _ family: PlaceIconFamily, _ words: String = "") {
        self.id = id
        self.title = title
        self.family = family
        self.words = words.split(separator: ",").map { (w: Substring) -> String in return PlaceIcons.key(String(w)) }
    }
}

enum PlaceIcons {
    private struct Match {
        let icon: PlaceIcon
        /// Mot large (« stade », « parc ») : un mot plus précis ailleurs dans le nom passe devant.
        let isWeak: Bool
    }

    private static let byID: [String: PlaceIcon] = Dictionary(all.map { (i: PlaceIcon) -> (String, PlaceIcon) in return (i.id, i) }) { (a: PlaceIcon, _: PlaceIcon) -> PlaceIcon in return a }
    private static let weakWords: Set<String> = ["stade", "gymnase", "complexe sportif", "parc", "port", "aire", "boutique", "magasin", "salle", "lac", "chez", "studio", "club",
                                                 "bois", "mont", "fort", "mer", "col", "ile", "jardin", "square", "atelier"]
    /// À partir de là, c'est une adresse : « rue de la Gare » n'est pas une gare.
    private static let streetWords: Set<String> = ["rue", "avenue", "av", "boulevard", "bd", "place", "chemin", "route", "allee", "impasse", "quai", "faubourg"]
    private static let longest: Int = 4
    private static let byWord: [String: [Match]] = {
        var table: [String: [Match]] = [:]
        for icon in all {
            for word in icon.words { table[word, default: []].append(Match(icon: icon, isWeak: weakWords.contains(word))) }
        }
        return table
    }()

    static func icon(id: String?) -> PlaceIcon? { return id.flatMap { (k: String) -> PlaceIcon? in return byID[k] } }

    /// Minuscules, sans accent ni ponctuation, un seul espace entre les mots.
    static func key(_ text: String) -> String {
        let flat: String = text.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "oe")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
        return flat.split(whereSeparator: { (c: Character) -> Bool in return !c.isLetter && !c.isNumber }).joined(separator: " ")
    }

    /// Le dessin de base d'un type, quand le nom ne dit rien.
    static func base(_ type: PlaceType) -> PlaceIcon {
        let id: String
        switch type {
        case .taf: id = "taf"
        case .cours: id = "cours"
        case .courses: id = "supermarche"
        case .domicile: id = "domicile"
        case .sport: id = "muscu"
        case .sortie: id = "fete"
        case .autre: id = "lieu"
        }
        return byID[id] ?? all[0]
    }

    /// Familles attendues pour un type : elles départagent « Casino », le supermarché ou la salle de jeux.
    private static func suits(_ family: PlaceIconFamily, _ type: PlaceType) -> Bool {
        switch type {
        case .taf: return family == .taf
        case .cours: return family == .etudes
        case .domicile: return family == .maison
        case .courses: return family == .achats || family == .soins || family == .service
        case .sport: return family == .sport
        case .sortie: return family == .fete || family == .manger || family == .boire || family == .nature
        case .autre: return true
        }
    }

    /// Le premier mot parlant du nom, le plus long s'ils commencent au même endroit.
    static func named(_ name: String, type: PlaceType) -> PlaceIcon? {
        let words: [String] = key(name).split(separator: " ").map { (w: Substring) -> String in return String(w) }
            .prefix(while: { (w: String) -> Bool in return !streetWords.contains(w) }).map { (w: String) -> String in return w }
        // Chez toi reste une maison. Un taf ou des cours ne changent que pour un lieu de leur famille.
        if type == .domicile { return nil }
        let isStrict: Bool = type == .taf || type == .cours
        var weak: PlaceIcon?
        for start in words.indices {
            for length in stride(from: min(longest, words.count - start), to: 0, by: -1) {
                let found: [Match] = (byWord[words[start..<(start + length)].joined(separator: " ")] ?? []).filter { (m: Match) -> Bool in
                    return !isStrict || suits(m.icon.family, type)
                }
                guard let best = found.first(where: { (m: Match) -> Bool in return suits(m.icon.family, type) }) ?? found.first else { continue }
                if !best.isWeak { return best.icon }
                if weak == nil { weak = best.icon }
            }
        }
        return weak
    }

    /// Catégorie de Plans (`MKPointOfInterestCategory.rawValue`).
    static func plans(_ raw: String?) -> PlaceIcon? {
        guard let raw = raw else { return nil }
        let name: String = raw.lowercased().replacingOccurrences(of: "mkpoicategory", with: "")
        return icon(id: plansTable[name])
    }

    /// Ton choix d'abord, puis le nom du lieu, puis ce que Plans en disait, puis son type.
    static func icon(chosen: String?, name: String, type: PlaceType, seen: String?) -> PlaceIcon {
        if let mine = icon(id: chosen) { return mine }
        if let named = named(name, type: type) { return named }
        if type != .taf, type != .cours, type != .domicile, let known = icon(id: seen) { return known }
        return base(type)
    }

    /// Un arrêt pas encore enregistré : son nom et sa catégorie dans Plans, sinon le type supposé.
    static func icon(stop: DiscoveredPlace?, guess: PlaceType?) -> PlaceIcon {
        return icon(chosen: nil, name: stop?.context?.name ?? "", type: guess ?? .autre, seen: plans(stop?.context?.poi)?.id)
    }

    /// Couleur du repère : un taf et des cours gardent la leur, quel que soit le dessin choisi.
    static func family(_ icon: PlaceIcon, type: PlaceType) -> PlaceIconFamily {
        switch type {
        case .taf: return .taf
        case .cours: return .etudes
        default: return icon.family
        }
    }

    /// Dessins rangés par famille, filtrés par la recherche. Celles qui vont avec le type du lieu viennent d'abord.
    static func groups(search: String, type: PlaceType) -> [(family: PlaceIconFamily, icons: [PlaceIcon])] {
        let wanted: String = key(search)
        let families: [PlaceIconFamily] = PlaceIconFamily.allCases.filter { (f: PlaceIconFamily) -> Bool in return suits(f, type) }
            + PlaceIconFamily.allCases.filter { (f: PlaceIconFamily) -> Bool in return !suits(f, type) }
        return families.compactMap { (family: PlaceIconFamily) -> (family: PlaceIconFamily, icons: [PlaceIcon])? in
            let icons: [PlaceIcon] = all.filter { (i: PlaceIcon) -> Bool in
                guard i.family == family else { return false }
                return wanted.isEmpty || key(i.title).contains(wanted) || i.words.contains { (w: String) -> Bool in return w.hasPrefix(wanted) }
            }
            return icons.isEmpty ? nil : (family: family, icons: icons)
        }
    }

    private static let plansTable: [String: String] = [
        "airport": "aeroport", "amusementpark": "parc_attractions", "aquarium": "zoo", "atm": "banque", "bakery": "boulangerie", "bank": "banque",
        "beach": "plage", "brewery": "bar", "cafe": "cafe", "campground": "camping", "carrental": "voiture", "evcharger": "recharge",
        "firestation": "pompiers", "fitnesscenter": "muscu", "foodmarket": "supermarche", "gasstation": "essence", "hospital": "hopital",
        "hotel": "hotel", "laundry": "laverie", "library": "bibliotheque", "marina": "voile", "movietheater": "cinema", "museum": "musee",
        "nationalpark": "foret", "nightlife": "boite", "park": "parc", "parking": "parking", "pharmacy": "pharmacie", "police": "police",
        "postoffice": "poste", "publictransport": "bus", "restaurant": "restaurant", "school": "cours", "stadium": "athletisme",
        "store": "magasin", "theater": "theatre", "university": "cours", "winery": "cave", "zoo": "zoo",
        // iOS 18.
        "animalservice": "veterinaire", "automotiverepair": "garage", "basketball": "basket", "beauty": "beaute", "bowling": "bowling",
        "castle": "chateau", "distillery": "cocktail", "fairground": "parc_attractions", "fishing": "peche", "fortress": "chateau",
        "golf": "golf", "gokart": "karting", "hiking": "rando", "kayaking": "voile", "landmark": "chateau", "mailbox": "poste",
        "musicvenue": "concert", "nationalmonument": "chateau", "rockclimbing": "escalade", "rvpark": "camping", "skatepark": "skate",
        "skating": "patinoire", "skiing": "ski", "soccer": "foot", "spa": "beaute", "surfing": "surf", "swimming": "piscine",
        "tennis": "tennis", "volleyball": "volley"
    ]
}
