import Foundation

/// Une nouveauté : son nom, et où elle mène.
struct NewsItem: Identifiable, Equatable {
    /// Petit dessin animé d'un geste.
    enum Demo: Equatable { case back, row, shake, tab, type }

    let id: String
    let title: String
    var symbol: String = "sparkles"
    var demo: Demo? = nil
    /// Nil : rien à ouvrir, le geste se fait partout.
    var moduleID: String? = nil
}

/// « Quoi de neuf » : annoncé une fois sur l'Accueil, puis rangé dans Réglages.
enum News {
    static let key: String = "plt.news.seen"
    /// Change à chaque nouvelle liste.
    static let edition: String = "2026-12"

    static let items: [NewsItem] = [
        NewsItem(id: "back", title: "Glisse vers la droite pour revenir", demo: .back),
        NewsItem(id: "row", title: "Glisse une ligne pour la valider ou la supprimer", demo: .row),
        NewsItem(id: "shake", title: "Secoue pour annuler", demo: .shake),
        NewsItem(id: "tab", title: "Retouche l'onglet Outils pour chercher", demo: .tab),
        NewsItem(id: "type", title: "Tape « samedi 14h 18h » ou « frais 12 » : c'est noté", demo: .type),
        NewsItem(id: "recaps", title: "Un récap différent chaque mois", symbol: "gift.fill", moduleID: "recaps"),
        NewsItem(id: "ask", title: "Demande-moi connaît tes questions du moment", symbol: "text.bubble.fill", moduleID: "ask_assistant"),
        NewsItem(id: "widget", title: "Widget « Pour toi » et Siri", symbol: "square.grid.2x2.fill", moduleID: "live_activity_widgets")
    ]

    /// Annoncé à qui connaît déjà l'app, une seule fois par liste.
    static func isWaiting(seen: String, sessions: Int) -> Bool {
        return seen != edition && sessions > 0
    }
}
