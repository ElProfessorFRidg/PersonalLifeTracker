import Foundation

/// Une nouveauté : son nom, et où elle mène.
struct NewsItem: Identifiable, Equatable {
    /// Petit dessin animé d'un geste ou d'une nouveauté.
    enum Demo: CaseIterable { case back, row, shake, tab, type, phrase, weekend, picks, fill, pin, speed, poster, dial, ticket, jar, sand, carry, plant, cards, path, tag }

    let id: String
    let title: String
    var symbol: String = "sparkles"
    var demo: Demo? = nil
    /// Nil : rien à ouvrir, ça se passe partout.
    var moduleID: String? = nil
}

/// Les nouveautés d'une même date. Le titre est aussi celui de la section du CHANGELOG.
struct NewsEdition: Identifiable, Equatable {
    var id: String { return title }
    let title: String
    let items: [NewsItem]
}

/// « Quoi de neuf » : annoncé sur l'Accueil tant qu'une nouveauté n'a pas été lue, puis rangé dans Réglages.
enum News {
    static let key: String = "plt.news.seen"
    /// Ce que l'ancienne app notait une fois la liste ouverte.
    private static let oldMark: String = "2026-12"
    private static let oldItems: Set<String> = ["back", "row", "shake", "tab", "type", "recaps", "ask", "widget"]

    /// La plus récente d'abord. À compléter à chaque bêta : `scripts/check_progress.py` compare avec le CHANGELOG.
    static let editions: [NewsEdition] = [
        NewsEdition(title: "25 décembre", items: [
            NewsItem(id: "trophees", title: "Tes trophées : des pin's à gagner avec tes vraies heures", demo: .pin, moduleID: "trophees"),
            NewsItem(id: "jar", title: "Épargne : chaque objectif a son bocal, touche un montant et les pièces tombent", demo: .jar, moduleID: "savings"),
            NewsItem(id: "sand", title: "Fin de journée : un sablier coule jusqu'à la fin de ton taf. Retourne-le", demo: .sand, moduleID: "end_of_day_countdown"),
            NewsItem(id: "carry", title: "Planning du mois : garde le doigt sur un jour, pose-le ailleurs", demo: .carry),
            NewsItem(id: "garden", title: "Concentration : une plante pousse pendant que tu bosses, puis rejoint ton jardin", demo: .plant, moduleID: "focus"),
            NewsItem(id: "simulator", title: "Simulateur : touche un horaire, sa paie s'ajoute à ta semaine", symbol: "slider.horizontal.3", moduleID: "simulator"),
            NewsItem(id: "carcost", title: "Coût du trajet : la puissance de ta voiture suffit", symbol: "fuelpump.fill", moduleID: "travel_cost"),
            NewsItem(id: "jarwidget", title: "Ton bocal d'épargne sur l'écran d'accueil", symbol: "square.grid.2x2.fill", moduleID: "live_activity_widgets"),
            NewsItem(id: "price", title: "Le prix en heures : tape un prix, l'étiquette se retourne et ton planning le paie", demo: .tag, moduleID: "price_tag"),
            NewsItem(id: "exams", title: "Bac, brevet, CAP : touche ton examen, les dates officielles se posent et chaque jour restant se voit, même en widget", demo: .path, moduleID: "exam_mode"),
            NewsItem(id: "deck", title: "Avant de signer : trie les points de ton contrat, une carte à la fois", demo: .cards, moduleID: "contract_check"),
            NewsItem(id: "poster", title: "Envoie ta semaine en affiche : gare, frigo ou grille", demo: .poster),
            NewsItem(id: "ticket", title: "Taf fini ? Ton ticket s'imprime : heures, net, semaine et prochain créneau", demo: .ticket),
            NewsItem(id: "dial", title: "Accueil : garde le doigt sur l'anneau et tourne, ta journée se lit heure par heure", demo: .dial),
            NewsItem(id: "months", title: "Sessions : un mois à la fois, avec ses heures en grand", demo: .weekend),
            NewsItem(id: "premiums", title: "Primes à venir : tes dimanches et fériés comptés tout seuls", symbol: "star.circle.fill", moduleID: "premium_planner"),
            NewsItem(id: "lexicon", title: "L'Accueil parle de tes vrais horaires. Touche la phrase, une autre arrive", demo: .phrase),
            NewsItem(id: "weekend", title: "Tes samedis et tes dimanches, dans le récap", demo: .weekend, moduleID: "recaps"),
            NewsItem(id: "picks", title: "« Pour toi » : la bonne fonction au bon moment", demo: .picks),
            NewsItem(id: "fill", title: "Les champs se remplissent d'un toucher", demo: .fill),
            NewsItem(id: "speed", title: "Tout s'ouvre plus vite, même avec deux ans d'heures", demo: .speed)
        ]),
        NewsEdition(title: "24 décembre", items: [
            NewsItem(id: "back", title: "Glisse vers la droite pour revenir", demo: .back),
            NewsItem(id: "row", title: "Glisse une ligne pour la valider ou la supprimer", demo: .row),
            NewsItem(id: "shake", title: "Secoue pour annuler", demo: .shake),
            NewsItem(id: "tab", title: "Retouche l'onglet Outils pour chercher", demo: .tab),
            NewsItem(id: "type", title: "Tape « samedi 14h 18h » ou « frais 12 » : c'est prêt", demo: .type),
            NewsItem(id: "recaps", title: "Un récap différent chaque mois", symbol: "gift.fill", moduleID: "recaps"),
            NewsItem(id: "ask", title: "Demande-moi connaît tes questions du moment", symbol: "text.bubble.fill", moduleID: "ask_assistant"),
            NewsItem(id: "widget", title: "Widget « Pour toi » et Siri", symbol: "square.grid.2x2.fill", moduleID: "live_activity_widgets")
        ])
    ]

    static var items: [NewsItem] { return editions.flatMap { $0.items } }

    static func seen(_ stored: String) -> Set<String> {
        return stored == oldMark ? oldItems : Set(stored.split(separator: ",").map(String.init))
    }

    /// Ce qui n'a jamais été lu, la nouveauté la plus récente en tête.
    static func fresh(stored: String) -> [NewsItem] {
        let known: Set<String> = seen(stored)
        return items.filter { !known.contains($0.id) }
    }

    /// Annoncé à qui connaît déjà l'app : le premier jour, tout est nouveau.
    static func waiting(stored: String, sessions: Int) -> [NewsItem] {
        return sessions > 0 ? fresh(stored: stored) : []
    }

    static func stored(in defaults: UserDefaults = .standard) -> String {
        return defaults.string(forKey: key) ?? ""
    }

    static func markRead(in defaults: UserDefaults = .standard) {
        defaults.set(items.map { $0.id }.joined(separator: ","), forKey: key)
    }
}
