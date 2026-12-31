import Foundation

/// Petit message utile qu'un module veut montrer sur l'Accueil. L'Accueil n'en montre que quelques-uns, les plus prioritaires.
struct ModuleNudge: Identifiable, Equatable {
    /// Stable tant que le message parle de la même chose (ex. "short_night-2026-11-16") : sert à mémoriser « Masquer ».
    let id: String
    /// Module qui parle, et écran ouvert au tap.
    let moduleID: String
    /// 100 : à traiter maintenant. 70 : utile aujourd'hui. 40 : bon à savoir. 10 : anecdotique.
    let priority: Int
    let symbol: String
    let tone: PLTTone
    let title: String
    let message: String

    /// Lu une fois, il a tout dit. Un message à traiter reste tant que la chose n'est pas faite.
    var isInformative: Bool { return priority < 60 }

    init(id: String, moduleID: String, priority: Int, symbol: String, tone: PLTTone = .accent, title: String, message: String) {
        self.id = id
        self.moduleID = moduleID
        self.priority = priority
        self.symbol = symbol
        self.tone = tone
        self.title = title
        self.message = message
    }
}

enum NudgeRanking {
    /// Retire les messages masqués et les doublons d'identifiant, trie par priorité puis par identifiant (ordre stable).
    static func ranked(_ nudges: [ModuleNudge], dismissed: Set<String>) -> [ModuleNudge] {
        var seen: Set<String> = []
        var kept: [ModuleNudge] = []
        for n in nudges where !dismissed.contains(n.id) && !seen.contains(n.id) {
            seen.insert(n.id)
            kept.append(n)
        }
        return kept.sorted { (a: ModuleNudge, b: ModuleNudge) -> Bool in
            if a.priority != b.priority { return a.priority > b.priority }
            return a.id < b.id
        }
    }
}
