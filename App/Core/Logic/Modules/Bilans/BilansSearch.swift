import Foundation

// Recherche globale et mémos de lieu : logique pure.

struct BLSearchItem: Identifiable, Equatable {
    enum Kind: Equatable {
        case session(UUID)
        case place(UUID)
        case shift(Date)
        case employer
        case module(String)
        /// Quelque chose que tu as noté dans cette fonction.
        case noted(String)
    }

    let id: String
    let kind: Kind
    let title: String
    let subtitle: String
    /// Mots cherchables en plus du titre et du sous-titre.
    var extra: String = ""
}

/// Les mots de tes données, rangés une fois : deux ans d'heures n'ont que quelques centaines de mots différents.
/// Une lettre tapée compare ces mots-là, plus les textes un par un.
struct BLSearchIndex {
    let items: [BLSearchItem]
    private var words: [String] = []
    /// Pour chaque élément, les numéros de ses mots.
    private var wordsOfItem: [[Int]] = []

    init(_ items: [BLSearchItem] = []) {
        self.items = items
        // Un mot tel qu'il est écrit, puis sans accent : « Décembre » n'est replié qu'une fois.
        var written: [Substring: Int] = [:]
        var folded: [String: Int] = [:]
        wordsOfItem.reserveCapacity(items.count)
        for item in items {
            var numbers: [Int] = []
            for text in [item.title, item.subtitle, item.extra] {
                for word in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                    if let known = written[word] {
                        numbers.append(known)
                        continue
                    }
                    let plain: String = BilansSearch.fold(String(word))
                    let number: Int = folded[plain] ?? words.count
                    if number == words.count {
                        words.append(plain)
                        folded[plain] = number
                    }
                    written[word] = number
                    numbers.append(number)
                }
            }
            wordsOfItem.append(numbers)
        }
    }

    /// Même règle que `BilansSearch.matches`, dans l'ordre de la liste.
    func search(_ query: String, limit: Int = 60) -> [BLSearchItem] {
        let wanted: [String] = BilansSearch.words(query)
        if wanted.isEmpty { return [] }
        let hits: [[Bool]] = wanted.map { (q: String) -> [Bool] in words.map { BilansSearch.isHit(q, $0) } }
        var result: [BLSearchItem] = []
        for (index, numbers) in wordsOfItem.enumerated() where hits.allSatisfy({ (hit: [Bool]) -> Bool in numbers.contains(where: { hit[$0] }) }) {
            result.append(items[index])
            if result.count == limit { break }
        }
        return result
    }
}

enum BilansSearch {
    /// Un mot cherché dans un mot connu : début ou milieu, ou à une faute près dès 5 lettres.
    static func isHit(_ query: String, _ word: String) -> Bool {
        return word.contains(query) || (query.count >= 5 && isNear(query, word))
    }

    static func fold(_ text: String) -> String {
        return text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    static func words(_ text: String) -> [String] {
        return fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// Une faute au plus : une lettre changée, ajoutée ou oubliée.
    static func isNear(_ a: String, _ b: String) -> Bool {
        let x: [Character] = Array(a)
        let y: [Character] = Array(b)
        if abs(x.count - y.count) > 1 { return false }
        var i: Int = 0
        var j: Int = 0
        var edits: Int = 0
        while i < x.count && j < y.count {
            if x[i] == y[j] {
                i += 1
                j += 1
                continue
            }
            edits += 1
            if edits > 1 { return false }
            if x.count > y.count { i += 1 } else if y.count > x.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (x.count - i) + (y.count - j) <= 1
    }

    /// Chaque mot de la requête doit se retrouver : début ou milieu d'un mot, ou à une faute près dès 5 lettres.
    static func matches(query: String, text: String) -> Bool {
        let wanted: [String] = words(query)
        if wanted.isEmpty { return false }
        let found: [String] = words(text)
        return wanted.allSatisfy { (q: String) -> Bool in
            return found.contains { isHit(q, $0) }
        }
    }

    static func search(query: String, items: [BLSearchItem], limit: Int = 60) -> [BLSearchItem] {
        return BLSearchIndex(items).search(query, limit: limit)
    }

    /// Éléments tirés des données : sessions récentes d'abord, puis lieux, planning à venir en premier, employeurs.
    static func items(facts: AppFacts, now: Date, calendar: Calendar) -> [BLSearchItem] {
        var result: [BLSearchItem] = []
        for s in facts.sessions.reversed() {
            let year: Int = calendar.component(.year, from: s.start)
            let day: String = "\(Formatting.dayTitle(s.start, calendar: calendar)) \(year)"
            let place: String = s.placeName.map { " · \($0)" } ?? ""
            let note: String = s.note.isEmpty ? "" : " · \(s.note)"
            result.append(BLSearchItem(id: "s-\(s.id.uuidString)", kind: .session(s.id), title: "\(s.activity.title), \(day)",
                                       subtitle: "\(Formatting.clock(s.start, calendar: calendar))\(place)\(note)",
                                       extra: s.note.isEmpty ? "" : "note"))
        }
        for p in facts.places {
            result.append(BLSearchItem(id: "p-\(p.id.uuidString)", kind: .place(p.id), title: p.name, subtitle: p.address, extra: "lieu"))
        }
        let today: Date = calendar.startOfDay(for: now)
        let upcoming: [ShiftFact] = facts.shifts.filter { $0.start >= today }
        let past: [ShiftFact] = facts.shifts.filter { $0.start < today }.reversed()
        for s in upcoming + past {
            let place: String = facts.place(s.placeID)?.name ?? ""
            let employer: String = facts.employers.first(where: { $0.id == s.employerID })?.name ?? ""
            result.append(BLSearchItem(id: "h-\(s.id.uuidString)", kind: .shift(s.start),
                                       title: "Prévu : \(s.activity.title), \(Formatting.dayTitle(s.start, calendar: calendar))",
                                       subtitle: "\(Formatting.clock(s.start, calendar: calendar)) \(place) \(employer) \(s.note)",
                                       extra: "planning"))
        }
        for e in facts.employers {
            result.append(BLSearchItem(id: "e-\(e.id.uuidString)", kind: .employer, title: e.name, subtitle: "Employeur"))
        }
        return result
    }
}

struct BLMemo: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var placeID: UUID
    var text: String
    var once: Bool = false
    var expiry: Date? = nil
    var archived: Bool = false
}

enum BilansMemos {
    /// Ni vus, ni passés de date.
    static func open(_ memos: [BLMemo], now: Date, calendar: Calendar) -> [BLMemo] {
        let today: Date = calendar.startOfDay(for: now)
        return memos.filter { (m: BLMemo) -> Bool in !m.archived && (m.expiry.map { calendar.startOfDay(for: $0) >= today } ?? true) }
    }

    static func live(_ memos: [BLMemo], placeID: UUID?, now: Date, calendar: Calendar) -> [BLMemo] {
        return open(memos, now: now, calendar: calendar).filter { $0.placeID == placeID }
    }
}
