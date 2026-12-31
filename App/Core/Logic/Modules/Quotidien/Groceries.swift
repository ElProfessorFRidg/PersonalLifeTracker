import Foundation

/// Un article à acheter.
struct GroceryItem: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    /// « 2 », « 500 g ». Vide : pas précisé.
    var amount: String = ""
    /// Dans le caddie.
    var isTaken: Bool = false
}

struct GroceryData: Codable, Equatable {
    var items: [GroceryItem] = []
    /// Nom simplifié, puis les derniers achats : de quoi deviner ce qui va manquer.
    var bought: [String: [Date]] = [:]
    /// Le nom comme tu l'écris.
    var names: [String: String] = [:]

    private static let file: JSONFileStore<GroceryData> = JSONFileStore<GroceryData>(fileName: "module_shopping_list.json")

    static func load() -> GroceryData { return file.load(defaultValue: GroceryData()) }
    func save() { GroceryData.file.save(self) }
}

/// Les rayons, dans l'ordre où on les traverse. Les surgelés en dernier, pour qu'ils restent froids.
enum GroceryAisle: Int, CaseIterable {
    case produce, bakery, fish, dairy, pantry, drinks, hygiene, home, other, frozen

    var title: String {
        switch self {
        case .produce: return "Fruits et légumes"
        case .bakery: return "Boulangerie"
        case .fish: return "Viande et poisson"
        case .dairy: return "Frais"
        case .pantry: return "Épicerie"
        case .drinks: return "Boissons"
        case .hygiene: return "Hygiène"
        case .home: return "Maison"
        case .other: return "Le reste"
        case .frozen: return "Surgelés"
        }
    }

    var symbol: String {
        switch self {
        case .produce: return "carrot.fill"
        case .bakery: return "birthday.cake.fill"
        case .fish: return "fish.fill"
        case .dairy: return "refrigerator.fill"
        case .pantry: return "frying.pan.fill"
        case .drinks: return "waterbottle.fill"
        case .hygiene: return "shower.fill"
        case .home: return "bubbles.and.sparkles.fill"
        case .other: return "basket.fill"
        case .frozen: return "snowflake"
        }
    }
}

/// Lit une ligne, range par rayon, devine ce qui va manquer. Pur.
enum Groceries {
    static let starters: [String] = ["Pain", "Lait", "Œufs", "Pâtes", "Fruits", "Yaourts"]
    /// Achats gardés par article.
    static let memory: Int = 8

    // MARK: Lire

    /// « lait, 2 baguettes et 500 g de farine » : trois articles.
    static func read(_ text: String) -> [GroceryItem] {
        // « 1,5 L » garde sa virgule.
        let kept: String = text.replacingOccurrences(of: "(\\d),(\\d)", with: "$1\u{1}$2", options: .regularExpression)
        let split: String = kept.replacingOccurrences(of: "(?i)\\s+et\\s+(?!demi)", with: ",", options: .regularExpression)
        return split.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline }).compactMap { (part: Substring) -> GroceryItem? in
            item(String(part).replacingOccurrences(of: "\u{1}", with: ","))
        }
    }

    private static let units: String = "kg|g|mg|l|cl|ml|litres?|paquets?|boites?|boîtes?|bouteilles?|packs?|sachets?|tranches?|pots?"

    private static func item(_ part: String) -> GroceryItem? {
        // Une liste collée arrive avec ses tirets.
        let raw: String = part.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-•*–.")))
        let article: String = "(?i)^(?:du\\s+|de la\\s+|des\\s+|de l['’]\\s*|l['’]\\s*|le\\s+|la\\s+|les\\s+|une?\\s+)(?=\\S)"
        let line: String = raw.replacingOccurrences(of: article, with: "", options: .regularExpression)
        if line.isEmpty { return nil }
        let number: String = "(\\d+(?:[.,]\\d+)?)"
        if let m = DonneesText.matches("(?i)^\(number)\\s*(\(units))\\s+(?:de\\s+|d['’]\\s*)?(\\S.*)$", in: line).first {
            return GroceryItem(name: DonneesText.capitalized(m[3]), amount: "\(m[1])\u{00A0}\(m[2])")
        }
        if let m = DonneesText.matches("(?i)^\(number)\\s*x?\\s+(\\S.*)$", in: line).first { return GroceryItem(name: DonneesText.capitalized(m[2]), amount: m[1]) }
        if let m = DonneesText.matches("(?i)^(.*\\S)\\s+x\\s*(\\d+)$", in: line).first { return GroceryItem(name: DonneesText.capitalized(m[1]), amount: m[2]) }
        return GroceryItem(name: DonneesText.capitalized(line))
    }

    /// « Tomates » et « tomate » sont le même article.
    static func key(_ name: String) -> String {
        return DonneesText.words(name).map { (word: String) -> String in
            word.count > 3 && (word.hasSuffix("s") || word.hasSuffix("x")) ? String(word.dropLast()) : word
        }.joined(separator: " ")
    }

    /// Déjà dans la liste : la quantité s'ajoute, l'article ne se répète pas.
    static func added(_ new: [GroceryItem], to items: [GroceryItem]) -> [GroceryItem] {
        var result: [GroceryItem] = items
        for item in new {
            guard let index = result.firstIndex(where: { key($0.name) == key(item.name) }) else {
                result.append(item)
                continue
            }
            if result[index].isTaken {
                result[index].isTaken = false
                result[index].amount = item.amount
            } else if !item.amount.isEmpty {
                let sum: Int? = Int(item.amount).flatMap { (more: Int) -> Int? in (result[index].amount.isEmpty ? 1 : Int(result[index].amount)).map { $0 + more } }
                result[index].amount = sum.map { "\($0)" } ?? item.amount
            }
        }
        return result
    }

    // MARK: Ranger

    /// Les mots les plus précis d'abord : « glace » passe avant « crème », « pomme de terre » avant « terre ».
    private static let stems: [(aisle: GroceryAisle, words: [String])] = [
        (.frozen, ["surgele", "glace", "glacon", "frite", "nugget", "pizza"]),
        (.home, ["lessive", "liquide vaisselle", "eponge", "sopalin", "essuie", "papier alu", "sac poubelle", "javel", "ampoule", "pile", "litiere", "croquette", "assouplissant", "film alimentaire"]),
        (.hygiene, ["shampo", "gel douche", "savon", "dentifrice", "brosse", "deodorant", "deo", "coton", "rasoir", "papier toilette", "pq", "mouchoir", "serviette", "tampon", "creme solaire", "pansement", "doliprane", "preservatif", "maquillage"]),
        (.drinks, ["eau", "jus", "coca", "soda", "biere", "vin", "sirop", "limonade", "the glace", "ice tea", "boisson", "orangina", "champagne"]),
        (.fish, ["viande", "steak", "poulet", "dinde", "boeuf", "porc", "jambon", "saucisse", "saucisson", "lardon", "bacon", "poisson", "saumon", "thon frais", "crevette", "merguez", "escalope", "hache", "chorizo", "colin", "cabillaud"]),
        (.pantry, ["pate a tartiner", "sauce", "conserve", "thon", "beurre de cacahuete", "lait de coco", "pomme de terre en boite"]),
        (.dairy, ["lait", "yaourt", "fromage", "beurre", "creme", "oeuf", "emmental", "gruyere", "mozzarella", "parmesan", "camembert", "comte", "feta", "raclette", "skyr", "dessert", "compote", "tofu", "margarine"]),
        (.bakery, ["pain", "baguette", "brioche", "croissant", "viennoiserie", "tortilla", "wrap", "gateau"]),
        (.produce, ["fruit", "legume", "pomme", "banane", "orange", "citron", "fraise", "raisin", "poire", "peche", "kiwi", "mangue", "ananas", "clementine", "mandarine", "avocat", "tomate", "salade", "carotte", "courgette",
                    "oignon", "ail", "echalote", "patate", "poivron", "concombre", "champignon", "brocoli", "chou", "haricot vert", "epinard", "aubergine", "poireau", "radis", "persil", "basilic", "menthe", "gingembre", "melon", "pasteque", "cerise", "framboise", "myrtille"]),
        (.pantry, ["pate", "riz", "farine", "sucre", "sel", "poivre", "huile", "vinaigre", "cereale", "cafe", "the", "chocolat", "biscuit", "chips", "bonbon", "miel", "confiture", "nutella", "semoule", "quinoa", "lentille",
                   "pois chiche", "haricot", "mais", "soupe", "epice", "moutarde", "ketchup", "mayo", "levure", "nouille", "ramen", "coquillette", "spaghetti", "amande", "noix", "bouillon", "gaufre", "granola", "avoine"])
    ]

    static func aisle(_ name: String) -> GroceryAisle {
        let text: String = " " + key(name) + " "
        for group in stems where group.words.contains(where: { fits($0, in: text) }) { return group.aisle }
        return .other
    }

    /// Un mot court doit être entier : « sel » n'est pas « selle », « ail » n'est pas « ailes ».
    private static func fits(_ word: String, in text: String) -> Bool {
        return text.contains(word.count <= 4 ? " \(word) " : " \(word)")
    }

    struct Section: Equatable, Identifiable {
        let aisle: GroceryAisle
        let items: [GroceryItem]
        var id: Int { return aisle.rawValue }
    }

    static func sections(_ items: [GroceryItem]) -> [Section] {
        let groups: [GroceryAisle: [GroceryItem]] = Dictionary(grouping: items, by: { aisle($0.name) })
        return GroceryAisle.allCases.compactMap { (aisle: GroceryAisle) -> Section? in groups[aisle].map { Section(aisle: aisle, items: $0) } }
    }

    // MARK: Payer, et deviner la suite

    static func left(_ data: GroceryData) -> [GroceryItem] { return data.items.filter { !$0.isTaken } }

    /// Le caddie se vide, et chaque achat est retenu.
    static func paid(_ data: GroceryData, now: Date) -> GroceryData {
        var next: GroceryData = data
        for item in data.items where item.isTaken {
            let name: String = key(item.name)
            next.bought[name] = Array(((next.bought[name] ?? []) + [now]).suffix(memory))
            next.names[name] = item.name
        }
        next.items.removeAll { $0.isTaken }
        return next
    }

    /// Le rythme d'un article, en jours : l'écart du milieu, un achat double le même jour ne compte pas.
    static func rhythm(_ dates: [Date], calendar: Calendar) -> Int? {
        let days: [Date] = Array(Set(dates.map { calendar.startOfDay(for: $0) })).sorted()
        let gaps: [Int] = zip(days, days.dropFirst()).compactMap { calendar.dateComponents([.day], from: $0, to: $1).day }.sorted()
        return gaps.isEmpty ? nil : gaps[gaps.count / 2]
    }

    /// Ce qui manque sans doute : acheté au moins deux fois, et bientôt à son rythme. Sinon les basiques, la première fois.
    static func ideas(_ data: GroceryData, now: Date, calendar: Calendar, limit: Int = 6) -> [String] {
        let listed: Set<String> = Set(data.items.map { key($0.name) })
        if data.bought.isEmpty { return starters.filter { !listed.contains(key($0)) } }
        let due: [(name: String, share: Double)] = data.bought.compactMap { (name: String, dates: [Date]) -> (name: String, share: Double)? in
            guard !listed.contains(name), let last = dates.max(), let every = rhythm(dates, calendar: calendar), every > 0 else { return nil }
            let share: Double = now.timeIntervalSince(last) / Double(every * 86_400)
            // Trois fois plus long que d'habitude : tu n'en achètes plus.
            return share >= 0.8 && share < 3 ? (data.names[name] ?? DonneesText.capitalized(name), share) : nil
        }
        return Array(due.sorted { $0.share != $1.share ? $0.share > $1.share : $0.name < $1.name }.map { $0.name }.prefix(limit))
    }

    // MARK: Dire

    static func count(_ count: Int) -> String { return count == 1 ? "1 article" : "\(count) articles" }

    /// « Lait, Baguettes, Pâtes et 2 autres ».
    static func summary(_ items: [GroceryItem], limit: Int = 4) -> String {
        let names: [String] = items.map { $0.name }
        if names.count <= limit + 1 { return names.joined(separator: ", ") }
        return names.prefix(limit).joined(separator: ", ") + " et \(names.count - limit) autres"
    }

    /// Ce que la notification d'arrivée ajoute. Vide : rien à prendre.
    static func arrival(_ data: GroceryData) -> String {
        let items: [GroceryItem] = left(data)
        return items.isEmpty ? "" : "\nÀ prendre : \(summary(items, limit: 6))."
    }

    /// « acheter du lait et du pain », « courses : riz » : ce qui suit va dans la liste. Un prix ou un horaire parle d'autre chose.
    static func typed(_ query: String) -> [GroceryItem]? {
        let opening: String = "(?i)^\\s*(?:(?:r?acheter|r?achète|il faut|il manque|plus de|liste de courses)\\s*:?\\s+|courses?\\s*:\\s*)(\\S.*)$"
        if query.contains("€") || query.contains("?") { return nil }
        guard let rest = DonneesText.matches(opening, in: query).first?[1] else { return told(query) }
        // « Il faut appeler la banque », « il faut que… » : une chose à faire.
        if let first = DonneesText.words(rest).first, first == "que" || first == "qu" || Todos.isOrder(first) { return nil }
        // « Il manque des heures sur ma paie » : rien à acheter.
        if DonneesText.hasStem(DonneesText.words(rest), ["heure", "paie", "salaire", "contrat", "planning", "fiche", "euro", "caisse"]) { return nil }
        let items: [GroceryItem] = read(rest)
        let isFood: Bool = items.allSatisfy { (item: GroceryItem) -> Bool in item.name.contains(where: { $0.isLetter }) && item.name.count <= 40 }
        return items.isEmpty || !isFood || DonneesText.matches("(?i)\\b\\d{1,2}\\s*h\\b", in: rest).first != nil ? nil : items
    }

    /// « ajoute du pain à ma liste », « ajoute du lait », « j'ai plus de shampoing », « lait, œufs, pain ». Sans le mot liste, chaque article doit être connu : « j'ai plus de temps » n'en est pas un.
    private static func told(_ said: String) -> [GroceryItem]? {
        let query: String = said.replacingOccurrences(of: "(?i)\\s+à\\s+(?:r?acheter|prendre)\\s*$", with: "", options: .regularExpression)
        let listed: String = "(?i)^\\s*(?:r?ajouter?|rajoute|mets|mettre|note)\\s+(\\S.*?)\\s+(?:(?:à|a|dans|sur)\\s+(?:ma|la)\\s+liste(?:\\s+de\\s+courses?)?|aux\\s+courses)\\s*$"
        if let rest = DonneesText.matches(listed, in: query).first?[1] {
            var items: [GroceryItem] = read(rest)
            // « Ajoute lait pain œufs aux courses » : trois articles, si chaque mot en est un.
            let words: [Substring] = rest.split(separator: " ")
            if items.count == 1, words.count > 1, words.allSatisfy({ $0.count >= 3 && aisle(String($0)) != .other }) { items = words.map { GroceryItem(name: DonneesText.capitalized(String($0))) } }
            return items.isEmpty ? nil : items
        }
        let missing: String = "(?i)^\\s*(?:(?:j['’]ai|je n['’]ai|on a|on n['’]a|y a|il y a|il n['’]y a)\\s+plus\\s+(?:de\\s+|d['’]\\s*)|(?:r?ajoute|note|prends|pense à acheter)\\s+)(\\S.*)$"
        let rest: String? = DonneesText.matches(missing, in: query).first?[1]
        // « Pain lait œufs » : sans virgule, chaque mot doit être un article.
        let bare: [Substring] = rest == nil && !query.contains(",") ? query.split(separator: " ") : []
        if (3...12).contains(bare.count), bare.allSatisfy({ $0.count >= 3 && aisle(String($0)) != .other }) { return bare.map { GroceryItem(name: DonneesText.capitalized(String($0))) } }
        let items: [GroceryItem] = read(rest ?? query)
        // Une énumération sans verbe : deux articles au moins.
        if items.isEmpty || (rest == nil && items.count < 2) { return nil }
        return items.allSatisfy { $0.name.count <= 25 && aisle($0.name) != .other } ? items : nil
    }

    /// Le texte à envoyer : une ligne par article, dans l'ordre des rayons.
    static func share(_ items: [GroceryItem]) -> String {
        return sections(items).flatMap { $0.items }.map { $0.amount.isEmpty ? $0.name : "\($0.name), \($0.amount)" }.joined(separator: "\n")
    }

    /// Au magasin, tout de suite. À moins d'une heure de la fin du taf, pour y passer en rentrant.
    static func nudge(_ data: GroceryData, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let items: [GroceryItem] = left(data)
        if items.isEmpty { return nil }
        let day: String = SchoolCalendarRules.dayText(now, calendar: calendar)
        if facts.running?.activity == .shopping {
            return ModuleNudge(id: "shopping_list-\(day)-ici", moduleID: "shopping_list", priority: 100, symbol: "cart.fill", title: "\(count(items.count)) à prendre", message: summary(items))
        }
        guard facts.running?.activity == .work,
              let end = facts.shifts.first(where: { $0.activity == .work && $0.start <= now && $0.end > now })?.end, end.timeIntervalSince(now) <= 3600,
              calendar.component(.hour, from: end) < 20 else { return nil }
        return ModuleNudge(id: "shopping_list-\(day)-sortie", moduleID: "shopping_list", priority: 66, symbol: "cart.fill", title: "Des courses en rentrant ?", message: summary(items))
    }
}
