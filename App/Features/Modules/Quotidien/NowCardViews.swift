import SwiftUI
import SwiftData

/// Textes de la carte Maintenant pour une session détectée.
enum NowCardText {
    /// "au taf", "en cours", "à Carrefour", ou nil sans lieu.
    private static func placePhrase(_ session: WorkSession) -> String? {
        guard let place = session.place else { return nil }
        let generic: Bool = place.type == .taf || place.type == .cours
        return DetectionNotificationRules.placePhraseAt(name: generic ? "" : place.name, type: place.type)
    }

    static func detectedTitle(_ session: WorkSession) -> String {
        let cal: Calendar = session.calendar
        let start: String = Formatting.clock(session.startDate, calendar: cal)
        if let end = session.endDate {
            return "\(session.activity.title) de \(start) à \(Formatting.clock(end, calendar: cal)), c'est bon ?"
        }
        guard let phrase = placePhrase(session) else {
            return "\(session.activity.title) depuis \(start), c'est bon ?"
        }
        return "T'es arrivé \(phrase) à \(start), c'est bon ?"
    }

    static func seen(_ session: WorkSession) -> String {
        let start: String = Formatting.clock(session.startDate, calendar: session.calendar)
        switch session.source {
        case .gps:
            return "T'es entré dans la zone de \(session.place?.name ?? "ce lieu") à \(start)."
        case .manual:
            return "Une session que t'as notée à \(start)."
        case .planning:
            return "Un créneau de ton planning à \(start)."
        }
    }
}

/// Feuille « Pourquoi cette carte ? » de la carte Maintenant.
struct AccueilNowSheets: ViewModifier {
    @Binding var whySession: WorkSession?

    func body(content: Content) -> some View {
        content
            .sheet(item: $whySession) { (session: WorkSession) in
                NowWhySheet(session: session)
            }
    }
}

/// « Pourquoi cette carte ? »
private struct NowWhySheet: View {
    let session: WorkSession

    var body: some View {
        let isDoubt: Bool = session.endDate != nil && session.hasUnresolvedDoubt
        return ToolSheet("Pourquoi cette carte ?", close: "Fermer") {
            PLTListGroup {
                PLTRow(title: "Ce que j'ai vu", subtitle: NowCardText.seen(session))
                PLTRow(title: "Pourquoi maintenant",
                       subtitle: isDoubt
                           ? "Une heure tombe entre :15 et :45. Sans ton choix, je compte la durée exacte."
                           : "Tant que c'est pas confirmé, ta session reste marquée à vérifier.")
                PLTRow(title: "Si tu l'ignores",
                       subtitle: "Je te la repropose plus tard, moins souvent.", showsSeparator: false)
            }
        }
    }
}

/// « 3 à confirmer » : mène à Sessions, le seul endroit où répondre à toutes.
struct SessionsWaitingRow: View {
    let facts: AppFacts

    var body: some View {
        let count: Int = facts.sessions.filter { SessionRules.needsConfirmation($0.listItem) }.count
        if count > 0 {
            PLTListGroup {
                NavigationLink {
                    SessionsView(filter: .toConfirm)
                } label: {
                    PLTRow(symbol: "checklist", title: "Sessions", value: "\(count) à confirmer", showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.pltRow)
            }
        }
    }
}
