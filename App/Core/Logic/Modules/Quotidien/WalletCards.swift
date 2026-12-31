import Foundation

/// Une carte de fidélité, d'étudiant ou de transport : un nom et le code à montrer.
struct WalletCard: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var code: String
    var kind: CardCodeKind
    /// Le magasin où elle a servi. L'app le retient toute seule.
    var placeID: UUID? = nil
    var color: Int = 0
    var uses: Int = 0
    var lastUsed: Date? = nil
}

struct WalletCardsData: Codable, Equatable {
    var cards: [WalletCard] = []

    private static let file: JSONFileStore<WalletCardsData> = JSONFileStore<WalletCardsData>(fileName: "module_wallet_cards.json")

    static func load() -> WalletCardsData { return file.load(defaultValue: WalletCardsData()) }
    func save() { WalletCardsData.file.save(self) }
}

/// Module wallet_cards : la bonne carte au bon magasin. Pur.
enum WalletCards {
    static let moduleID: String = "wallet_cards"
    /// Un fond par carte, assez foncé pour du blanc.
    static let colors: [UInt32] = [0x1F5E4B, 0x2B4C7E, 0x7A2E3A, 0x6B3FA0, 0xA1431A, 0x0F6A73, 0x8A5A00, 0x343A46]
    /// Trop courants pour reconnaître un magasin.
    private static let vague: Set<String> = ["carte", "cartes", "fidelite", "magasin", "supermarche", "centre", "commercial", "city", "market", "express", "drive", "rue", "avenue", "etudiant", "etudiante", "client", "ma", "mon", "le", "la", "les", "de", "du", "des"]

    private static func marks(_ name: String) -> Set<String> {
        return Set(DonneesText.words(name).filter { $0.count >= 2 && !vague.contains($0) })
    }

    /// Même nom, ou déjà servie ici.
    static func fits(_ card: WalletCard, place: PlaceFact) -> Bool {
        if card.placeID == place.id { return true }
        let mine: Set<String> = marks(card.name)
        return !mine.isEmpty && mine.isSubset(of: marks(place.name))
    }

    /// Le magasin où tu es, si l'app suit des courses.
    static func shop(_ facts: AppFacts) -> PlaceFact? {
        guard let running = facts.running, running.activity == .shopping else { return nil }
        return facts.place(running.placeID)
    }

    /// La carte du magasin où tu es. Celle qui y a déjà servi passe devant un nom qui ressemble.
    static func here(_ data: WalletCardsData, facts: AppFacts) -> WalletCard? { return shop(facts).flatMap { card(for: $0, in: data) } }

    static func card(for place: PlaceFact, in data: WalletCardsData) -> WalletCard? {
        let good: [WalletCard] = data.cards.filter { fits($0, place: place) }
        return good.max { (a: WalletCard, b: WalletCard) -> Bool in
            if (a.placeID == place.id) != (b.placeID == place.id) { return b.placeID == place.id }
            return a.uses < b.uses
        }
    }

    /// La carte d'ici, puis les plus utilisées.
    static func sorted(_ data: WalletCardsData, facts: AppFacts) -> [WalletCard] {
        let first: String? = here(data, facts: facts)?.id
        return data.cards.enumerated().sorted { (a, b) -> Bool in
            if (a.element.id == first) != (b.element.id == first) { return a.element.id == first }
            if a.element.uses != b.element.uses { return a.element.uses > b.element.uses }
            return a.offset < b.offset
        }.map { $0.element }
    }

    /// Montrée à la caisse : comptée, et liée au magasin si elle n'en avait pas.
    static func used(_ id: String, in data: WalletCardsData, facts: AppFacts, now: Date) -> WalletCardsData {
        guard let index = data.cards.firstIndex(where: { $0.id == id }) else { return data }
        var next: WalletCardsData = data
        // Rouverte dans la minute : c'est le même passage.
        if let last = next.cards[index].lastUsed, now.timeIntervalSince(last) < 60, now >= last { return data }
        next.cards[index].uses += 1
        next.cards[index].lastUsed = now
        if next.cards[index].placeID == nil, let place = shop(facts) { next.cards[index].placeID = place.id }
        return next
    }

    /// Ce que la notification d'arrivée ajoute. Vide : pas de carte pour ce magasin.
    static func arrival(_ data: WalletCardsData, place: PlaceFact) -> String {
        return card(for: place, in: data).map { "\nTa carte \($0.name) est prête." } ?? ""
    }

    // MARK: Ajouter

    /// Un numéro recopié d'une carte : les espaces partent s'il n'y a que des chiffres.
    static func cleaned(_ code: String) -> String {
        let text: String = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let tight: String = text.filter { !$0.isWhitespace && $0 != "-" && $0 != "." }
        return !tight.isEmpty && tight.allSatisfy({ $0.isASCII && $0.isNumber }) ? tight : text
    }

    /// Nil : ce code ne peut pas se dessiner.
    static func card(name: String, code: String, kind: CardCodeKind?, at place: PlaceFact?, count: Int) -> WalletCard? {
        let title: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Lu par la caméra, un code se garde au signe près.
        let value: String = kind == nil ? cleaned(code) : code
        let type: CardCodeKind = kind ?? Barcodes.guess(value)
        if title.isEmpty || value.isEmpty { return nil }
        if type.isStriped && Barcodes.widths(value, kind: type) == nil { return nil }
        var made: WalletCard = WalletCard(name: title, code: value, kind: type, color: count % colors.count)
        if let place = place, fits(made, place: place) { made.placeID = place.id }
        return made
    }

    /// Les magasins où tu passes et qui n'ont pas encore de carte.
    static func shops(_ data: WalletCardsData, facts: AppFacts) -> [PlaceFact] {
        let current: UUID? = shop(facts)?.id
        return facts.places.filter { (place: PlaceFact) -> Bool in place.type == .courses && !data.cards.contains { fits($0, place: place) } }
            .sorted { ($0.id == current ? 0 : 1, $0.name) < ($1.id == current ? 0 : 1, $1.name) }
    }

    /// « 3 250 390 000 013 » se lit mieux par groupes.
    static func spaced(_ code: String) -> String {
        guard code.count > 6, code.allSatisfy({ $0.isASCII && $0.isNumber }) else { return code }
        var text: String = ""
        for (index, one) in code.enumerated() {
            if index > 0 && (code.count - index) % 4 == 0 { text += "\u{00A0}" }
            text.append(one)
        }
        return text
    }

    // MARK: Demander

    /// « Ma carte Fnac », « montre ma carte étudiante ».
    static func asked(_ words: [String], data: WalletCardsData) -> WalletCard? {
        guard words.contains("carte") || words.contains("cartes") else { return nil }
        return data.cards.filter { (card: WalletCard) -> Bool in
            let mine: Set<String> = Set(DonneesText.words(card.name).filter { $0 != "carte" && $0.count >= 2 })
            return !mine.isEmpty && !mine.isDisjoint(with: words)
        }.max { $0.uses < $1.uses }
    }

    static func answer(_ words: [String], data: WalletCardsData) -> String? {
        if let card = asked(words, data: data) { return "Ta carte \(card.name) est prête." }
        // « Ma carte Sephora », pas encore rangée.
        let others: Set<String> = ["bancaire", "bleue", "vitale", "identite", "credit", "grise", "sejour", "sim", "cb"]
        if words.count <= 4, words.contains("carte"), words.contains("ma"), others.isDisjoint(with: words), words.last != "carte", !words.contains("fidelite") { return "Elle est pas encore rangée. Scanne-la une fois et je la garde." }
        let isMine: Bool = words.contains("carte") && ["fidelite", "magasin", "scanner", "ajouter", "ranger"].contains { words.contains($0) } || words == ["mes", "cartes"]
        if !isMine { return nil }
        return data.cards.isEmpty ? "Scanne-la une fois, elle reste dans l'app." : "T'as \(DonneesText.plural(data.cards.count, "carte rangée", "cartes rangées"))."
    }

    /// Seulement au magasin, et seulement si la carte n'a pas déjà servi pendant ce passage.
    static func nudge(_ data: WalletCardsData, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let running = facts.running, let card = here(data, facts: facts) else { return nil }
        if let last = card.lastUsed, last >= running.start { return nil }
        return ModuleNudge(id: "wallet_cards-\(SchoolCalendarRules.dayText(now, calendar: calendar))-\(card.id)", moduleID: moduleID, priority: 98, symbol: "creditcard.fill",
                           title: "Ta carte \(card.name)", message: "Prête à scanner")
    }
}
