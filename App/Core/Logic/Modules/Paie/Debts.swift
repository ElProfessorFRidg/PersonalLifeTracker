import Foundation

/// De l'argent prêté ou emprunté. Positif : on te le doit. Négatif : tu le dois.
struct Debt: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var who: String
    var cents: Int
    var why: String = ""
    var date: Date
    var paidAt: Date? = nil
}

struct DebtsData: Codable, Equatable {
    var items: [Debt] = []

    private static let file: JSONFileStore<DebtsData> = JSONFileStore<DebtsData>(fileName: "module_debts.json")

    static func load() -> DebtsData { return file.load(defaultValue: DebtsData()) }
    func save() { DebtsData.file.save(self) }
}

/// Ce qu'une phrase veut faire.
enum DebtWish: Equatable {
    case add([Debt])
    /// Centimes nil : tout est réglé. Signe de `isMine` : c'est toi qui rembourses.
    case settle(name: String, cents: Int?, isMine: Bool)
}

/// « Paul me doit 15 € », « je dois 10 à Tom », « Paul m'a remboursé ». Pur.
enum Debts {
    static let moduleID: String = "debts"
    /// Au bout de deux semaines, l'app en reparle.
    static let patience: Int = 14

    struct Person: Equatable, Identifiable {
        let name: String
        let cents: Int
        /// Le plus vieux montant pas encore rendu.
        let since: Date
        let items: [Debt]
        var id: String { return DonneesText.fold(name) }
        var amount: Int { return abs(cents) }
        var isOwed: Bool { return cents > 0 }
    }

    /// Une ligne par personne, la plus grosse somme d'abord.
    static func people(_ data: DebtsData) -> [Person] {
        let open: [Debt] = data.items.filter { $0.paidAt == nil }
        return Dictionary(grouping: open, by: { DonneesText.fold($0.who) }).values.compactMap { (items: [Debt]) -> Person? in
            let cents: Int = items.reduce(0) { $0 + $1.cents }
            guard cents != 0, let last = items.max(by: { $0.date < $1.date }) else { return nil }
            let since: Date = items.filter { ($0.cents > 0) == (cents > 0) }.map { $0.date }.min() ?? last.date
            return Person(name: last.who, cents: cents, since: since, items: items.sorted { $0.date > $1.date })
        }.sorted { $0.amount == $1.amount ? $0.name < $1.name : $0.amount > $1.amount }
    }

    static func balance(_ people: [Person]) -> Int { return people.reduce(0) { $0 + $1.cents } }

    /// Déjà nommées, les plus récentes d'abord.
    static func names(_ data: DebtsData) -> [String] {
        var seen: Set<String> = []
        return data.items.sorted { $0.date > $1.date }.map { $0.who }.filter { seen.insert(DonneesText.fold($0)).inserted }
    }

    // MARK: Changer

    static func applied(_ wish: DebtWish, to data: DebtsData, now: Date) -> DebtsData {
        var next: DebtsData = data
        switch wish {
        case .add(let debts):
            next.items += debts
            for debt in debts { next = closed(debt.who, in: next, now: now) }
        case .settle(let name, let cents, let isMine):
            if let cents = cents {
                next.items.append(Debt(who: name, cents: isMine ? cents : -cents, why: "Remboursement", date: now))
                next = closed(name, in: next, now: now)
            } else {
                next = paid(name, in: next, now: now)
            }
        }
        return next
    }

    /// Tombé juste : vous êtes quittes, tout se range.
    private static func closed(_ name: String, in data: DebtsData, now: Date) -> DebtsData {
        let open: [Debt] = data.items.filter { $0.paidAt == nil && DonneesText.fold($0.who) == DonneesText.fold(name) }
        return open.reduce(0) { $0 + $1.cents } == 0 ? paid(name, in: data, now: now) : data
    }

    private static func paid(_ name: String, in data: DebtsData, now: Date) -> DebtsData {
        var next: DebtsData = data
        for index in next.items.indices where next.items[index].paidAt == nil && DonneesText.fold(next.items[index].who) == DonneesText.fold(name) {
            next.items[index].paidAt = now
        }
        return next
    }

    // MARK: Lire

    private struct Token {
        let raw: String
        let word: String
    }

    private static let filler: Set<String> = ["€", "euro", "euros", "eur", "e", "encore", "toujours", "deja", "environ", "coup"]
    private static let starters: Set<String> = ["note", "que", "alors", "bon", "ajoute", "donc", "euh", "et"]
    private static let whyWords: Set<String> = ["pour", "de", "du", "d", "des"]
    private static let gave: Set<String> = ["prete", "avance", "passe", "file", "depanne"]
    /// La phrase parle du jour : ni un nom, ni une raison.
    private static let dayWords: Set<String> = ["hier", "avant", "aujourd", "depuis", "ce", "cette", "ya", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
    private static let articles: Set<String> = ["mon", "ma", "mes", "la", "le", "les", "l"]
    private static let notNames: Set<String> = ["on", "il", "elle", "ils", "elles", "ca", "qui", "je", "j", "tu", "t", "nous", "vous", "lui", "leur", "moi", "toi", "que", "quoi", "combien", "tout", "tous", "personne",
                                                "faire", "a", "au", "aux", "avec", "sans", "sur", "dans", "en", "y", "me", "m", "se", "ne", "n", "pas", "plus", "si", "un", "une", "ai", "est", "taf", "travail", "banque",
                                                "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "demain", "hier", "minutes", "min", "heure", "heures", "jours", "semaines", "chacun"]

    /// `isHome` : dans l'écran lui-même, « Paul 15 resto » suffit.
    static func read(_ line: String, in data: DebtsData, isHome: Bool = false, now: Date) -> DebtWish? {
        if line.contains("?") || line.contains("=") || line.count > 160 { return nil }
        guard let (tokens, cents) = split(line), tokens.count >= 2 else { return nil }
        let words: [String] = tokens.map { $0.word }
        let known: [String] = names(data)

        // « Paul me doit plus rien ».
        if cents == nil, words.last == "rien", words.contains("plus"), let at = index(of: ["me"], then: ["doit"], in: words), let people = people(tokens[..<at].filter { $0.word != "ne" }[...], known: known) {
            return settle(people, verb: "rembourse", rest: [], cents: nil, isMine: false, data: data)
        }
        if let at = index(of: ["me"], then: ["doit", "doivent"], in: words), let people = people(tokens[..<at], known: known), let cents = cents {
            let rest: ArraySlice<Token> = tokens[(at + 2)...]
            guard rest.first?.word == "#" else { return nil }
            return add(people, cents, why: rest.dropFirst(), isEach: words.contains("chacun"), sign: 1, now: now)
        }
        if words[0] == "je", words[1] == "dois", let cents = cents, let (people, why) = target(tokens[(words.count > 2 && words[2] == "rendre" ? 3 : 2)...], known: known) {
            return add(people, cents, why: why, isEach: words.contains("chacun"), sign: -1, now: now)
        }
        if let at = index(of: ["m"], then: ["a", "ont"], in: words), at + 2 < tokens.count, let people = people(tokens[..<at], known: known) {
            // « Paul m'a tout remboursé ».
            let place: Int = words[at + 2] == "tout" && at + 3 < tokens.count ? at + 3 : at + 2
            let verb: String = words[place]
            let rest: ArraySlice<Token> = tokens[(place + 1)...]
            if gave.contains(verb) {
                guard let cents = cents, rest.first?.word == "#" else { return nil }
                return add(people, cents, why: rest.dropFirst(), isEach: words.contains("chacun"), sign: -1, now: now)
            }
            return settle(people, verb: verb, rest: rest.map { $0.word }, cents: cents, isMine: false, data: data)
        }
        let start: Int = words[0] == "j" && words[1] == "ai" ? 2 : 0
        if start < tokens.count {
            let verb: String = words[start]
            let rest: ArraySlice<Token> = tokens[(start + 1)...]
            if gave.contains(verb), start == 2 || verb == "prete", let cents = cents, let (people, why) = target(rest, known: known, takesPour: verb == "avance") {
                return add(people, cents, why: why, isEach: words.contains("chacun"), sign: 1, now: now)
            }
            if start == 2, verb == "rembourse" || verb == "rendu" {
                let who: ArraySlice<Token> = rest.lastIndex(where: { $0.word == "a" }).map { rest[($0 + 1)...] } ?? rest.filter { $0.word != "#" }[...]
                if let people = people(who, known: known) { return settle(people, verb: verb, rest: rest.map { $0.word }, cents: cents, isMine: true, data: data) }
            }
        }
        // « Avec Léa elle me doit la moitié » : le nom s'arrête là.
        let stop: Int = words.firstIndex(of: "moitie").map { (half: Int) -> Int in
            let link: Int = words.firstIndex { ["elle", "il", "qui", "je", "on"].contains($0) } ?? half
            return min(link, half > 0 && words[half - 1] == "la" ? half - 1 : half)
        } ?? tokens.count
        if let cents = cents, let with = words.lastIndex(of: "avec"), with + 1 < tokens.count,
           isHome || !Set(words).isDisjoint(with: ["partage", "partages", "partager", "divise", "diviser", "moitie"]),
           let people = people(tokens[(with + 1)..<max(with + 1, stop < with ? tokens.count : stop)], known: known) {
            // « Avec Léa, elle me doit la moitié » ; « je lui dois la moitié » : c'est toi qui dois.
            let owes: Int = words.contains("dois") ? -1 : 1
            // Toi aussi, t'as mangé.
            let share: Int = Int((Double(cents) / Double(people.count + 1)).rounded())
            let skipped: Set<String> = ["#", "a", "j", "ai", "on", "paye", "partage", "partages", "partager", "divise", "diviser", "moitie", "fait", "la"]
            let why: [Token] = tokens[..<with].filter { !skipped.contains($0.word) }
            return share == 0 ? nil : .add(people.map { Debt(who: $0, cents: owes * share, why: reason(why[...]), date: now) })
        }
        if isHome, let cents = cents, let at = words.firstIndex(of: "#"), let people = people(tokens[..<at], known: known) {
            return add(people, cents, why: tokens[(at + 1)...], isEach: words.contains("chacun"), sign: 1, now: now)
        }
        return nil
    }

    /// Des mots propres, et le seul montant de la phrase à la place d'un « # ». Nil : un autre nombre traîne.
    private static func split(_ line: String) -> ([Token], Int?)? {
        let clean: String = line.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "(\\d)[ \u{00A0}\u{202F}](\\d{3})(?!\\d)", with: "$1$2", options: .regularExpression)
            .replacingOccurrences(of: "\\bdoi(t|vent)\\s+me\\s+rendre\\b", with: "me doi$1", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "(\\d)\\s*(?:€|euros?)\\s*(\\d{2})(?!\\d)", with: "$1,$2€", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\bballes?\\b", with: "€", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: ",(?!\\d)|&", with: " et ", options: .regularExpression)
            .replacingOccurrences(of: "€", with: " € ")
        var tokens: [Token] = []
        var cents: Int? = nil
        for part in clean.split(whereSeparator: { $0 == " " || $0 == "'" || $0 == "\n" || $0 == "\u{00A0}" }) {
            let raw: String = String(part).trimmingCharacters(in: CharacterSet(charactersIn: ".!;:()\""))
            let word: String = DonneesText.fold(raw)
            if raw.isEmpty || filler.contains(word) || (tokens.isEmpty && starters.contains(word)) { continue }
            if raw.rangeOfCharacter(from: .decimalDigits) != nil {
                let number: String = raw.replacingOccurrences(of: "(?:e|eur|euros?)$", with: "", options: [.regularExpression, .caseInsensitive])
                guard cents == nil, let value = ArgentParse.cents(number), value > 0, value <= 1_000_000 else { return nil }
                cents = value
                tokens.append(Token(raw: "#", word: "#"))
            } else {
                tokens.append(Token(raw: raw, word: word))
            }
        }
        return (tokens, cents)
    }

    private static func index(of first: Set<String>, then second: Set<String>, in words: [String]) -> Int? {
        return words.indices.dropLast().first { first.contains(words[$0]) && second.contains(words[$0 + 1]) }
    }

    /// « Paul et Léa », « mon frère ». Nil si ce ne sont pas des gens.
    private static func people(_ tokens: ArraySlice<Token>, known: [String]) -> [String]? {
        let parts: [ArraySlice<Token>] = tokens.split { $0.word == "et" }
        guard (1...8).contains(parts.count) else { return nil }
        var names: [String] = []
        for part in parts {
            let isRelative: Bool = part.first.map { articles.contains($0.word) } ?? false
            let own: ArraySlice<Token> = isRelative ? part.dropFirst() : part
            guard (1...2).contains(own.count), own.allSatisfy({ (token: Token) -> Bool in
                token.word.count >= 2 && !notNames.contains(token.word) && !articles.contains(token.word) && !whyWords.contains(token.word) && token.word.allSatisfy { $0.isLetter || $0 == "-" }
            }) else { return nil }
            let raw: String = part.map { isRelative ? $0.raw.lowercased() : DonneesText.capitalized($0.raw) }.joined(separator: " ")
            let name: String = DonneesText.capitalized(raw)
            names.append(known.first { DonneesText.fold($0) == DonneesText.fold(name) } ?? name)
        }
        return Set(names).count == names.count ? names : nil
    }

    /// « 10 à Tom pour l'essence », « à Tom 10 ».
    private static func target(_ tokens: ArraySlice<Token>, known: [String], takesPour: Bool = false) -> ([String], ArraySlice<Token>)? {
        guard let first = tokens.first else { return nil }
        var rest: ArraySlice<Token> = tokens
        if first.word == "#" { rest = rest.dropFirst() }
        // « 60 € de loyer à Marie » : la raison d'abord.
        var early: ArraySlice<Token> = []
        if let word = rest.first?.word, whyWords.contains(word), let link = rest.lastIndex(where: { $0.word == "a" }) {
            early = rest[..<link]
            rest = rest[link...]
        }
        guard let link = rest.first else { return nil }
        if link.word == "au", let next = rest.dropFirst().first {
            return (["Le " + next.raw.lowercased()], rest.dropFirst(2))
        }
        guard link.word == "a" || (takesPour && link.word == "pour") else { return nil }
        rest = rest.dropFirst()
        let end: Int = rest.firstIndex { whyWords.contains($0.word) || dayWords.contains($0.word) || $0.word == "#" || $0.word == "chacun" } ?? rest.endIndex
        guard let names = people(rest[..<end], known: known) else { return nil }
        // « J'ai avancé 30 pour l'essence » : une chose, pas quelqu'un.
        if link.word == "pour", !names.allSatisfy({ known.contains($0) }), !rest[..<end].allSatisfy({ $0.word == "et" || $0.raw.first?.isUppercase == true }) { return nil }
        return (names, early.isEmpty ? rest[end...].filter { $0.word != "#" }[...] : early)
    }

    private static func add(_ people: [String], _ cents: Int, why: ArraySlice<Token>, isEach: Bool, sign: Int, now: Date) -> DebtWish? {
        if why.contains(where: { $0.word == "#" }) { return nil }
        let share: Int = isEach ? cents : Int((Double(cents) / Double(people.count)).rounded())
        return share == 0 ? nil : .add(people.map { Debt(who: $0, cents: sign * share, why: reason(why), date: now) })
    }

    /// « pour le resto d'hier » : « Resto d'hier ».
    private static func reason(_ tokens: ArraySlice<Token>) -> String {
        let small: Set<String> = whyWords.union(articles).union(["a", "au", "un", "une", "sur"])
        let kept: [Token] = Array(tokens.filter { $0.word != "chacun" }.drop { small.contains($0.word) }.prefix(6))
        if let first = kept.first, dayWords.contains(first.word) { return "" }
        let text: String = kept.reduce("") { (text: String, token: Token) -> String in
            let isGlued: Bool = text.hasSuffix(" d") || text.hasSuffix(" l")
            return text.isEmpty ? token.raw : text + (isGlued ? "'" : " ") + token.raw
        }
        return DonneesText.capitalized(text)
    }

    /// Seulement si cette personne a quelque chose à rendre, ou toi à elle.
    private static func settle(_ people: [String], verb: String, rest: [String], cents: Int?, isMine: Bool, data: DebtsData) -> DebtWish? {
        let isMoney: Bool = cents != nil || !Set(rest).isDisjoint(with: ["argent", "sous", "thune", "thunes", "fric"])
        guard verb == "rembourse" || (verb == "rendu" && isMoney), people.count == 1, let name = people.first,
              let person = Debts.people(data).first(where: { $0.id == DonneesText.fold(name) }), person.isOwed != isMine else { return nil }
        return .settle(name: person.name, cents: cents == person.amount ? nil : cents, isMine: isMine)
    }

    // MARK: Dire

    static func title(_ wish: DebtWish, money: (Int) -> String) -> String {
        switch wish {
        case .add(let debts):
            guard let first = debts.first else { return "" }
            let names: String = joined(debts.enumerated().map { $0.offset == 0 ? $0.element.who : inside($0.element.who) })
            let amount: String = money(abs(first.cents)) + (debts.count > 1 ? " chacun" : "")
            if first.cents < 0 { return "Tu dois \(amount) \(to(names))" }
            return "\(names) te \(debts.count > 1 || isPlural(names) ? "doivent" : "doit") \(amount)"
        case .settle(let name, _, let isMine):
            return isMine ? "T'as remboursé \(inside(name))" : "\(name) t'a remboursé"
        }
    }

    static func detail(_ wish: DebtWish, in data: DebtsData, money: (Int) -> String) -> String {
        switch wish {
        case .add(let debts): return debts.first.map { $0.why.isEmpty ? "Noter" : $0.why } ?? ""
        case .settle(let name, let cents, _):
            let person: Person? = people(data).first { $0.name == name }
            guard let owed = person?.amount else { return "Réglé" }
            guard let cents = cents else { return "\(money(owed)), tout est réglé" }
            return cents < owed ? "\(money(cents)), il reste \(money(owed - cents))" : money(cents)
        }
    }

    private static func joined(_ names: [String]) -> String {
        return names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " et " + names[names.count - 1]
    }

    /// « à Tom », « au patron », « à mon frère ».
    static func to(_ name: String) -> String {
        if name.hasPrefix("Le ") { return "au " + name.dropFirst(3) }
        if name.hasPrefix("Les ") { return "aux " + name.dropFirst(4) }
        return "à \(inside(name))"
    }

    /// Le nom au milieu d'une phrase : « mon frère ».
    static func inside(_ name: String) -> String { return isRelative(name) ? name.prefix(1).lowercased() + name.dropFirst() : name }
    private static func isRelative(_ name: String) -> Bool { return name.contains(" ") && articles.contains(DonneesText.words(name).first ?? "") }
    private static func isPlural(_ name: String) -> Bool { return name.hasPrefix("Mes ") || name.hasPrefix("Les ") }

    static func title(_ person: Person, money: (Int) -> String) -> String {
        return title(.add([Debt(who: person.name, cents: person.cents, date: person.since)]), money: money)
    }

    static func daysAgo(_ date: Date, now: Date, calendar: Calendar) -> Int {
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0)
    }

    /// « depuis 3 semaines ». Nil avant deux semaines.
    static func sinceText(_ person: Person, now: Date, calendar: Calendar) -> String? {
        let days: Int = daysAgo(person.since, now: now, calendar: calendar)
        if days < patience { return nil }
        return days < 61 ? "depuis \(days / 7) semaines" : "depuis \(days / 30) mois"
    }

    /// Les raisons, une fois chacune : « Resto, ciné ».
    static func reasons(_ person: Person) -> String {
        var seen: Set<String> = []
        let list: [String] = person.items.filter { ($0.cents > 0) == person.isOwed && !$0.why.isEmpty }.map { $0.why }.filter { seen.insert(DonneesText.fold($0)).inserted }
        return list.prefix(3).enumerated().map { (index: Int, text: String) -> String in index == 0 ? text : text.prefix(1).lowercased() + text.dropFirst() }.joined(separator: ", ")
    }

    /// Le message à envoyer, déjà écrit.
    static func message(_ person: Person, money: (Int) -> String) -> String {
        let hello: String = isRelative(person.name) ? "Salut" : "Salut \(person.name)"
        let why: String = reasons(person)
        return "\(hello), tu me dois encore \(money(person.amount))\(why.isEmpty ? "" : " (\(why.prefix(1).lowercased() + why.dropFirst()))"). Tu peux me les envoyer quand t'as un moment ?"
    }

    /// Sans montant : l'Accueil peut se lire par-dessus l'épaule.
    static func nudge(_ data: DebtsData, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let person = people(data).filter({ $0.amount >= 200 }).min(by: { $0.since < $1.since }), let since = sinceText(person, now: now, calendar: calendar) else { return nil }
        let round: Int = daysAgo(person.since, now: now, calendar: calendar) / patience
        return ModuleNudge(id: "debts-\(person.items.last?.id ?? person.id)-\(round)", moduleID: moduleID, priority: 44, symbol: "arrow.left.arrow.right",
                           title: person.isOwed ? "\(person.name) te doit encore des sous" : "T'as des sous à rendre \(to(person.name))",
                           message: DonneesText.capitalized(since) + ".")
    }

    /// « Combien Paul me doit ? », « qui me doit des sous ? », « je dois combien à Tom ? ».
    static func answer(_ words: [String], data: DebtsData, money: (Int) -> String) -> String? {
        let all: Set<String> = Set(words)
        let isOwed: Bool = all.contains("me") && !all.isDisjoint(with: ["doit", "doivent"])
        let isOwing: Bool = all.contains("je") && all.contains("dois")
        guard isOwed || isOwing || !all.isDisjoint(with: ["dette", "dettes"]) else { return nil }
        let list: [Person] = people(data)
        if let one = list.first(where: { (person: Person) -> Bool in !all.isDisjoint(with: DonneesText.words(person.name).filter { !articles.contains($0) }) }) { return title(one, money: money) + "." }
        let small: Set<String> = ["combien", "je", "dois", "me", "on", "doit", "doivent", "qui", "a", "de", "des", "du", "l", "d", "argent", "sous", "thune", "thunes", "encore", "en", "tout", "est", "ce", "que", "qu", "y", "t", "il", "les", "gens",
                                  "mes", "dette", "dettes", "au", "total", "quoi", "j", "ai", "as"]
        let others: Set<String> = all.subtracting(small)
        // « Combien me doit Paul ? » sans rien de noté : un seul nom inconnu, et pas le patron.
        if isOwed, all.contains("combien"), others.count == 1, let name = others.first, !name.contains(where: { $0.isNumber }),
           !["ils", "elles", "il", "elle", "patron", "boss", "chef", "cheffe", "employeur", "employeuse", "manager", "directeur", "directrice", "taf", "travail", "boulot", "job", "boite", "entreprise", "heures", "jours", "paie", "paye", "salaire", "etat", "caf", "bourse"].contains(name) {
            return "Rien de noté à ce nom."
        }
        // « Combien je dois à Paul ? » : le nom suit le « à ».
        if isOwing, all.contains("combien"), others.count == 1, let name = others.first, words.last == name, words.dropLast().last == "a", name.count > 1, !name.contains(where: { $0.isNumber }) {
            return "Rien de noté à ce nom."
        }
        guard others.isEmpty else { return nil }
        let side: [Person] = isOwed ? list.filter { $0.isOwed } : (isOwing ? list.filter { !$0.isOwed } : list)
        if side.isEmpty { return isOwed ? "Personne ne te doit rien." : (isOwing ? "Tu dois rien à personne." : "Aucune dette notée.") }
        let lines: String = side.prefix(4).map { title($0, money: money) }.joined(separator: ". ")
        return lines + "." + (side.count > 1 && (isOwed || isOwing) ? " \(money(side.reduce(0) { $0 + $1.amount })) en tout." : "")
    }
}
