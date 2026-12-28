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

/// Toutes les sessions qui attendent une réponse. On répond sur place, toucher le titre ouvre le détail.
struct NowWaitingList: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var errorMessage: String? = nil
    @Environment(\.modelContext) private var context
    static let visibleCount: Int = 30

    /// La plus récente d'abord.
    static func waiting(_ facts: AppFacts, now: Date) -> [SessionFact] {
        return facts.sessions.reversed().filter { (s: SessionFact) -> Bool in
            DaySummary.asksConfirmation(isConfirmed: s.isConfirmed, start: s.start, now: now) || (s.end != nil && s.hasDoubt)
        }
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in list(NowWaitingList.waiting(facts, now: Date())) }
    }

    @ViewBuilder
    private func list(_ all: [SessionFact]) -> some View {
        let shown: [WorkSession] = all.prefix(NowWaitingList.visibleCount).compactMap { SessionControls.find($0.id, in: context) }
        if all.isEmpty {
            CTEmpty(symbol: "checkmark.circle", title: "Rien à confirmer")
        } else {
            VStack(spacing: Theme.Spacing.m) {
                if let errorMessage = errorMessage { PLTBanner(kind: .error, title: errorMessage) }
                // La liste s'arrête à trente : le reste se confirme d'un coup dans Sessions.
                if all.count > 2 {
                    NavigationLink { SessionsView(filter: .toConfirm) } label: { Text("Tout confirmer") }
                        .buttonStyle(.pltSecondary)
                }
                ForEach(shown, id: \.uid) { session in
                    SessionConfirmCard(session: session, base: settings.calculationBase, now: Date(), report: { errorMessage = $0 })
                        .transition(.asymmetric(insertion: .opacity, removal: .scale(scale: 0.92).combined(with: .opacity)))
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: shown.map { $0.uid })
        }
    }
}

/// Écran du module now_card : la liste des questions en attente.
struct NowCardModuleView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in page(NowWaitingList.waiting(facts, now: Date()).count) }
    }

    private func page(_ count: Int) -> some View {
        PLTHeroScreen(title: "Carte Maintenant") {
            if count == 0 {
                ToolHeadline("Rien à confirmer")
            } else {
                PLTHeroFigure("\(count)", suffix: "à confirmer")
            }
        } content: {
            if count > 0 { NowWaitingList() }
        }
    }
}
