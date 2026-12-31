import Foundation

/// Ce que tu demandes souvent, pour le reposer d'un toucher. Rien que la phrase, jamais la réponse. Pur.
struct AskHistory: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var text: String
        var count: Int
        var last: Date
    }

    var entries: [Entry] = []

    static let limit: Int = 40

    static func key(_ text: String) -> String { return DonneesText.words(text).joined(separator: " ") }

    /// La même question écrite autrement (majuscule, « ? ») compte pour la même. La dernière écriture reste.
    func adding(_ text: String, now: Date) -> AskHistory {
        let key: String = AskHistory.key(text)
        if key.isEmpty || text.count > 60 { return self }
        var copy: AskHistory = self
        let count: Int = copy.entries.first { AskHistory.key($0.text) == key }?.count ?? 0
        copy.entries.removeAll { AskHistory.key($0.text) == key }
        copy.entries.insert(Entry(text: DonneesText.capitalized(text), count: count + 1, last: now), at: 0)
        copy.entries = Array(copy.entries.prefix(AskHistory.limit))
        return copy
    }

    /// Posées au moins deux fois, il y a moins de deux mois : la plus fréquente d'abord.
    func usual(now: Date, count: Int = 3) -> [String] {
        let fresh: [Entry] = entries.filter { $0.count >= 2 && now.timeIntervalSince($0.last) < 60 * 86_400 }
        return Array(fresh.sorted { $0.count == $1.count ? $0.last > $1.last : $0.count > $1.count }.prefix(count).map { $0.text })
    }
}
