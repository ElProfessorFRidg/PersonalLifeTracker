import Foundation

/// Un produit et le code que tu tapes en caisse.
struct TillCode: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var code: String
    /// Bonnes réponses d'affilée. Trois : il est su.
    var streak: Int = 0
    var misses: Int = 0
}

struct TillCodesData: Codable, Equatable {
    var codes: [TillCode] = []

    private static let file: JSONFileStore<TillCodesData> = JSONFileStore<TillCodesData>(fileName: "module_till_codes.json")

    static func load() -> TillCodesData { return file.load(defaultValue: TillCodesData()) }
    func save() { TillCodesData.file.save(self) }
}

/// Module till_codes : « banane 4011 », retrouvé d'un mot, puis appris au pavé. Pur.
enum TillCodes {
    static let moduleID: String = "till_codes"
    static let knownStreak: Int = 3
    static let roundCount: Int = 10

    static func isKnown(_ code: TillCode) -> Bool { return code.streak >= knownStreak }
    static func unknown(_ codes: [TillCode]) -> [TillCode] { return codes.filter { !isKnown($0) } }
    static func count(_ count: Int) -> String { return DonneesText.plural(count, "code", "codes") }

    // MARK: Lire

    struct Reading: Equatable {
        var codes: [TillCode] = []
        /// Ce qui n'a pas de code : ça reste dans le champ.
        var left: [String] = []
        /// Les doublons d'une même liste comptent pour un, le dernier gagne.
        static func == (a: Reading, b: Reading) -> Bool {
            return a.left == b.left && a.codes.map { [$0.name, $0.code] } == b.codes.map { [$0.name, $0.code] }
        }
    }

    /// Un produit par ligne ou entre virgules, le code devant ou derrière.
    static func read(_ text: String) -> Reading {
        var result: Reading = Reading()
        for raw in text.split(whereSeparator: { $0.isNewline || $0 == "," || $0 == ";" }) {
            let line: String = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            guard let found = one(line) else { result.left.append(line); continue }
            result.codes.removeAll { key($0.name) == key(found.name) }
            result.codes.append(found)
        }
        return result
    }

    private static let joints: CharacterSet = CharacterSet(charactersIn: ":=-–—→>.•*|\t ").union(.whitespaces)

    private static func isCode(_ token: String) -> Bool {
        return (2...13).contains(token.count) && token.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// « Banane 4011 », « 4011 : banane », « Coca 33 cl 5012 » : le code est à un bout.
    static func one(_ line: String) -> TillCode? {
        let parts: [String] = line.split(whereSeparator: { $0.isWhitespace || $0 == ":" || $0 == "=" || $0 == "→" || $0 == "|" }).map { String($0) }
            .filter { !$0.trimmingCharacters(in: joints).isEmpty }
        guard parts.count >= 2, let first = parts.first, let last = parts.last else { return nil }
        let isLast: Bool = isCode(last) && (!isCode(first) || last.count >= first.count)
        if !isLast && !isCode(first) { return nil }
        let words: ArraySlice<String> = isLast ? parts.dropLast() : parts.dropFirst()
        return made(words.joined(separator: " "), code: isLast ? last : first)
    }

    private static func made(_ words: String, code: String) -> TillCode? {
        let name: String = words.trimmingCharacters(in: joints)
        guard name.count >= 2, name.count <= 40, name.contains(where: { $0.isLetter }) else { return nil }
        return TillCode(name: DonneesText.capitalized(name), code: code)
    }

    /// Une photo de la feuille : les morceaux d'une même ligne se rejoignent, deux colonnes de produits se séparent.
    static func read(photo lines: [OCRTextLine]) -> [TillCode] {
        var rows: [[OCRTextLine]] = []
        for line in lines.sorted(by: { $0.minY + $0.height / 2 < $1.minY + $1.height / 2 }) {
            let middle: Double = line.minY + line.height / 2
            if let near = rows.last?.first, abs(near.minY + near.height / 2 - middle) < max(near.height, line.height) * 0.5 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        let texts: [String] = rows.flatMap { (row: [OCRTextLine]) -> [String] in split(row.sorted { $0.minX < $1.minX }.map { $0.text }.joined(separator: " ")) }
        return read(texts.joined(separator: "\n")).codes
    }

    /// « Banane 4011 Kiwi 4030 » : deux produits. Les petits nombres restent dans le nom, « Coca 33 cl ».
    static func split(_ row: String) -> [String] {
        let words: [String] = row.split(whereSeparator: { $0.isWhitespace }).map { String($0) }
        let spots: [Int] = words.indices.filter { isCode(words[$0]) && words[$0].count >= 3 }
        guard spots.count > 1, let first = spots.first, let last = spots.last else { return [row] }
        if first == 0 {
            let ends: [Int] = Array(spots.dropFirst()) + [words.count]
            return zip(spots, ends).map { (from: Int, to: Int) -> String in words[from..<to].joined(separator: " ") }
        }
        var from: Int = 0
        var parts: [String] = []
        for spot in spots {
            parts.append(words[from...spot].joined(separator: " "))
            from = spot + 1
        }
        if last + 1 < words.count { parts.append(words[(last + 1)...].joined(separator: " ")) }
        return parts
    }

    // MARK: Une phrase

    /// Un code qui n'a rien à faire dans une liste de produits.
    private static let others: Set<String> = ["bancaire", "banque", "cb", "pin", "carte", "porte", "portail", "alarme", "casier", "vestiaire", "wifi", "coffre", "immeuble", "digicode", "postal", "route",
                                              "sim", "promo", "reduction", "permis", "examen", "faute", "fautes", "eu", "sur", "badge", "telephone", "tel", "h", "heure", "heures", "min", "matin", "soir", "midi",
                                              "dans", "jour", "jours", "passe", "passer", "obtenu", "rate", "reussi", "lecon", "conduite", "question", "questions", "serie", "source", "travail", "penal", "civil", "vestimentaire", "barre", "barres", "qr"]
    private static let small: Set<String> = ["code", "codes", "plu", "le", "la", "les", "l", "de", "du", "des", "d", "un", "une", "c", "est", "pour", "note", "ajoute", "caisse", "en", "a", "au", "change",
                                             "nouveau", "maintenant", "mon", "ma", "mes", "son", "sa", "ses", "produit", "taper", "faut", "il", "tape", "je"]

    /// « Il a plu » parle du temps.
    private static func isAbout(_ words: [String]) -> Bool { return words.contains("code") || words.contains("codes") || words.first == "plu" }

    /// « Code banane 4011 », « le code des bananes c'est 4011 ». Un jour ou une heure : c'est l'examen du code.
    static func typed(_ line: String) -> TillCode? {
        if line.contains("?") || line.contains("€") || line.count > 80 { return nil }
        let words: [String] = DonneesText.words(line)
        guard isAbout(words) else { return nil }
        let days: Set<String> = Set(DonneesText.weekdays.map { DonneesText.fold($0) } + DonneesText.months.map { DonneesText.fold($0) } + ["demain", "aujourd", "hui", "prochain", "semaine", "mois"])
        guard others.isDisjoint(with: words), days.isDisjoint(with: words) else { return nil }
        let numbers: [String] = words.filter { isCode($0) }
        guard numbers.count == 1, let code = numbers.first else { return nil }
        // Les mots tels que tu les écris, accents compris.
        let kept: [String] = line.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }.filter { $0 != code && !small.contains(DonneesText.fold($0)) }
        guard !kept.isEmpty, kept.count <= 4 else { return nil }
        return made(kept.joined(separator: " "), code: code)
    }

    // MARK: Ranger, retrouver

    /// « Bananes » et « banane » : le même produit.
    static func key(_ name: String) -> String {
        return DonneesText.words(name).filter { !["de", "du", "des", "d", "la", "le", "les", "l"].contains($0) }.map { stem($0) }.joined(separator: " ")
    }

    private static func stem(_ word: String) -> String { return word.count > 3 && (word.hasSuffix("s") || word.hasSuffix("x")) ? String(word.dropLast()) : word }

    /// Un produit déjà là prend le nouveau code, et se réapprend.
    static func added(_ new: [TillCode], to data: TillCodesData) -> TillCodesData {
        var next: TillCodesData = data
        for one in new {
            if let index = next.codes.firstIndex(where: { key($0.name) == key(one.name) }) {
                if next.codes[index].code == one.code { continue }
                next.codes[index].code = one.code
                next.codes[index].streak = 0
            } else {
                next.codes.append(one)
            }
        }
        return next
    }

    /// Un début de mot ou de code. Rien de tapé : tout, par ordre alphabétique.
    static func found(_ query: String, in codes: [TillCode]) -> [TillCode] {
        let said: [String] = DonneesText.words(query).map { stem($0) }
        let sorted: [TillCode] = codes.sorted { DonneesText.fold($0.name) < DonneesText.fold($1.name) }
        if said.isEmpty { return sorted }
        let good: [TillCode] = sorted.filter { (one: TillCode) -> Bool in
            let own: [String] = DonneesText.words(one.name) + [one.code]
            return said.allSatisfy { (word: String) -> Bool in own.contains { $0.hasPrefix(word) } }
        }
        // Le premier mot du nom d'abord : « pom » donne la pomme avant le jus de pomme.
        let isFirst: (TillCode) -> Bool = { (one: TillCode) -> Bool in DonneesText.fold(one.name).hasPrefix(said[0]) || one.code.hasPrefix(said[0]) }
        return good.filter(isFirst) + good.filter { !isFirst($0) }
    }

    /// Tapé dans la recherche d'Outils : trois signes au moins, et le nom ou le code commence comme ça.
    static func quick(_ query: String, in codes: [TillCode]) -> TillCode? {
        let words: [String] = DonneesText.words(query)
        guard let word = words.first.map({ stem($0) }), word.count >= 3, let best = found(query, in: codes).first else { return nil }
        return DonneesText.fold(best.name).hasPrefix(word) || best.code.hasPrefix(word) ? best : nil
    }

    /// « C'est quoi le code des bananes », « 4011 c'est quoi ».
    static func answer(_ words: [String], data: TillCodesData) -> String? {
        if let number = words.first(where: { isCode($0) && $0.count >= 3 }), words.contains("quoi") || words.contains("code"), let one = data.codes.first(where: { $0.code == number }) {
            return "\(one.code), c'est \(one.name)."
        }
        guard isAbout(words), others.isDisjoint(with: words) else { return nil }
        let said: Set<String> = Set(words.map { stem($0) })
        let match: TillCode? = data.codes.filter { (one: TillCode) -> Bool in
            let own: [String] = key(one.name).split(separator: " ").map { String($0) }
            return !own.isEmpty && own.allSatisfy { said.contains($0) }
        }.max { key($0.name).count < key($1.name).count }
        if let match = match { return "\(match.name), \(match.code)." }
        let isTill: Bool = words.contains("caisse") || words.first == "plu" || words.contains("produit") || words.contains("produits")
        if !isTill {
            // « Le code des kakis » : un produit, pas encore là.
            guard let spot = words.firstIndex(of: "code"), words.count > spot + 2, ["de", "des", "du", "d"].contains(words[spot + 1]), Set(words).intersection(["quoi", "quel", "connais", "donne", "sais"]).count > 0 else { return nil }
            let name: String = words[(spot + 2)...].filter { !["la", "le", "les", "l"].contains($0) }.joined(separator: " ")
            return name.isEmpty || name.count > 24 ? nil : "Pas encore noté. Dis-moi « code \(name) » et ses chiffres."
        }
        return data.codes.isEmpty ? "Note-les une fois, « code banane 4011 », et demande-les-moi." : "T'as \(count(data.codes.count)), \(count(unknown(data.codes).count)) à apprendre."
    }

    // MARK: S'entraîner

    /// Une partie : les ratés et les nouveaux d'abord, dans un ordre mélangé.
    static func round<R: RandomNumberGenerator>(_ codes: [TillCode], using generator: inout R) -> [TillCode] {
        let mixed: [TillCode] = codes.shuffled(using: &generator)
        let hard: [TillCode] = mixed.enumerated().sorted { (a, b) -> Bool in
            if a.element.streak != b.element.streak { return a.element.streak < b.element.streak }
            return a.element.misses != b.element.misses ? a.element.misses > b.element.misses : a.offset < b.offset
        }.map { $0.element }
        return Array(hard.prefix(roundCount)).shuffled(using: &generator)
    }

    static func answered(_ id: String, isRight: Bool, in data: TillCodesData) -> TillCodesData {
        guard let index = data.codes.firstIndex(where: { $0.id == id }) else { return data }
        var next: TillCodesData = data
        next.codes[index].streak = isRight ? next.codes[index].streak + 1 : 0
        if !isRight { next.codes[index].misses += 1 }
        return next
    }

    /// Juste avant d'y aller, tant qu'il en reste à apprendre.
    static func nudge(_ data: TillCodesData, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let left: Int = unknown(data.codes).count
        guard left >= 2, facts.running == nil else { return nil }
        guard let next = facts.withoutLeaveShifts(calendar: calendar).shifts.filter({ $0.activity == .work && $0.start > now }).min(by: { $0.start < $1.start }), next.start.timeIntervalSince(now) <= 3 * 3600 else { return nil }
        return ModuleNudge(id: "till_codes-\(SchoolCalendarRules.dayText(FactPeriods.week(now, calendar: calendar).start, calendar: calendar))", moduleID: moduleID, priority: 58, symbol: "circle.grid.3x3.fill", tone: .work,
                           title: "\(count(left)) à revoir", message: "Avant ton taf de \(Formatting.clock(next.start, calendar: calendar))")
    }

    /// Un nom de magasin. Sert à proposer la fonction au début d'un contrat.
    static func isShop(_ name: String) -> Bool {
        let stems: [String] = ["superette", "supermarch", "hypermarch", "carrefour", "intermarch", "boulanger", "epicerie"]
        let brands: Set<String> = ["leclerc", "lidl", "aldi", "auchan", "monoprix", "franprix", "casino", "netto", "biocoop", "primeur", "cora", "spar", "picard"]
        let words: [String] = DonneesText.words(name)
        if DonneesText.hasStem(words, stems) || !brands.isDisjoint(with: words) { return true }
        return zip(words, words.dropFirst()).contains { ["super u", "hyper u", "u express", "grand frais"].contains("\($0) \($1)") }
    }
}
