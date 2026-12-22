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

    static func detectedMessage(_ session: WorkSession) -> String {
        guard session.source == .gps, let place = session.place else {
            return "Vérifie juste les heures, je m'occupe du reste."
        }
        let day: String = Calendar.current.isDateInToday(session.startDate)
            ? "" : QuoText.sentenceCase(Formatting.dayTitle(session.startDate, calendar: session.calendar)) + ". "
        return "\(day)Je l'ai noté tout seul quand t'es entré dans la zone de \(place.name)."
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

/// Feuilles ouvertes par la carte Maintenant.
struct AccueilNowSheets: ViewModifier {
    @Binding var showAddPlace: Bool
    @Binding var showWaiting: Bool
    @Binding var whySession: WorkSession?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showAddPlace) {
                LieuAjoutView()
            }
            .sheet(isPresented: $showWaiting) {
                NowWaitingSheet()
            }
            .sheet(item: $whySession) { (session: WorkSession) in
                NowWhySheet(session: session)
            }
    }
}

/// « Pourquoi cette carte ? »
private struct NowWhySheet: View {
    @Environment(\.dismiss) private var dismiss
    let session: WorkSession

    var body: some View {
        let isDoubt: Bool = session.endDate != nil && session.hasUnresolvedDoubt
        return NavigationStack {
            PLTScreen(title: "Pourquoi cette carte ?") {
                Text("Je te montre une seule chose à la fois : la plus utile maintenant.")
                    .font(.body)
                PLTListGroup {
                    PLTRow(symbol: "eye", title: "Ce que j'ai vu", subtitle: NowCardText.seen(session))
                    PLTRow(symbol: "clock", title: "Pourquoi maintenant",
                           subtitle: isDoubt
                               ? "Une heure tombe entre :15 et :45. Sans ton choix, je compte la durée exacte."
                               : "Tant que c'est pas confirmé, ta session reste marquée à vérifier.")
                    PLTRow(symbol: "zzz", title: "Si tu l'ignores",
                           subtitle: "Rien de grave. Je te la repropose plus tard, moins souvent.", showsSeparator: false)
                }
                Button("OK, compris") { dismiss() }
                    .buttonStyle(.pltPrimary)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct NowWaitingSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PLTScreen(title: "À confirmer") {
                NowWaitingList()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

/// Toutes les sessions qui attendent une réponse, chacune ouvre son détail.
struct NowWaitingList: View {
    @Query(sort: \WorkSession.startDate, order: .reverse) private var sessions: [WorkSession]
    static let visibleCount: Int = 30

    private var waiting: [WorkSession] {
        return sessions.filter { (s: WorkSession) -> Bool in
            DaySummary.asksConfirmation(isConfirmed: s.isConfirmed, start: s.startDate, now: Date()) || (s.endDate != nil && s.hasUnresolvedDoubt)
        }
    }

    var body: some View {
        let all: [WorkSession] = waiting
        let shown: [WorkSession] = Array(all.prefix(NowWaitingList.visibleCount))
        if all.isEmpty {
            PLTEmptyState(symbol: "checkmark.circle", title: "Rien à confirmer.",
                          message: "Quand je détecte une arrivée ou un départ, la question arrive ici et sur l'Accueil.")
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: all.count == 1 ? "1 truc à confirmer" : "\(all.count) trucs à confirmer")
                PLTListGroup {
                    ForEach(shown, id: \.uid) { session in
                        row(session, isLast: session.uid == shown.last?.uid)
                    }
                }
            }
        }
    }

    private func row(_ session: WorkSession, isLast: Bool) -> some View {
        let isDoubt: Bool = session.endDate != nil && session.hasUnresolvedDoubt
        let day: String = Formatting.dayTitle(session.startDate, calendar: session.calendar)
        let reason: String = isDoubt ? "Zone de doute, c'est toi qui choisis" : "À confirmer"
        return NavigationLink {
            SessionDetailView(session: session)
        } label: {
            PLTRow(symbol: session.activity.symbolName, tone: session.activity.tone,
                   title: NowCardText.detectedTitle(session), subtitle: "\(day). \(reason)",
                   showsChevron: true, showsSeparator: !isLast)
        }
        .buttonStyle(.plain)
    }
}

/// Écran du module now_card : la liste, et comment marche la carte.
struct NowCardModuleView: View {
    @Environment(\.palette) private var palette

    var body: some View {
        PLTScreen(title: "Carte Maintenant") {
            NowWaitingList()
            PLTCard {
                Text("Comment je choisis")
                    .font(.headline)
                Text("D'abord une arrivée à confirmer, ensuite ta session en cours, puis les heures à trancher, la plus récente en premier. « Pas maintenant » repousse la question d'1 h, puis 4 h, puis 24 h.")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}
