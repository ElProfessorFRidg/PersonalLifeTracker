import SwiftUI

/// Écran `glossary` : un mot, deux phrases.
struct GlossaryView: View {
    @Environment(\.palette) private var palette
    @State private var query: String = ""
    @State private var opened: GlossaryTerm.ID? = nil

    var body: some View {
        let found: [GlossaryTerm] = Glossary.search(query)
        return PLTHeroScreen(title: "Termes expliqués") {
            ToolSearchField(placeholder: "Chercher un mot", query: $query)
            if found.isEmpty { ToolHeadline("Aucun résultat") }
        } content: {
            if found.isEmpty {
                Button("Tout afficher") { query = "" }
                    .buttonStyle(.pltPrimary)
            } else {
                PLTListGroup {
                    ForEach(found) { (term: GlossaryTerm) in
                        row(term, isOpen: opened == term.id || (!query.isEmpty && found.count <= 2), isLast: term.id == found.last?.id)
                    }
                }
            }
            DOMention(text: "Règles générales : ta convention ou ton âge peuvent les changer.")
        }
    }

    /// Le mot seul : un toucher l'explique. Une recherche précise l'ouvre d'elle-même.
    private func row(_ term: GlossaryTerm, isOpen: Bool, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { opened = opened == term.id ? nil : term.id }
            } label: {
                HStack {
                    Text(term.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: Theme.Spacing.s)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltRow)
            .accessibilityValue(isOpen ? "Ouvert" : "Fermé")
            if isOpen {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(term.text)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let raw = term.sourceURL, let url = URL(string: raw) {
                        Link(term.isChecked ? "Source, \(Glossary.checkedOn)" : "Source, à vérifier", destination: url)
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: 44)
                            .accessibilityLabel("Source de \(term.title)")
                    }
                }
                .padding(.bottom, Theme.Spacing.s)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
    }
}

private struct GuideStep: Identifiable {
    let id: Int
    let text: String
}

/// Écran `backup_signals`, tag NFC compris : créer l'automatisation dans Raccourcis, pas à pas.
struct SignalsGuideView: View {
    private enum Signal: String, CaseIterable, Identifiable {
        case wifi
        case carplay
        case charger
        case bluetooth
        case tag

        var id: String { return rawValue }

        var title: String {
            switch self {
            case .wifi: return "Wi-Fi"
            case .carplay: return "CarPlay"
            case .charger: return "Chargeur"
            case .bluetooth: return "Bluetooth"
            case .tag: return "Tag NFC"
            }
        }

        /// Ce qu'il faut choisir dans Raccourcis pour l'arrivée.
        var arrival: String {
            switch self {
            case .wifi: return "Choisis « Wi-Fi », puis le réseau de ton taf, et coche la connexion."
            case .carplay: return "Choisis « CarPlay », et coche la déconnexion : tu viens de te garer."
            case .charger: return "Choisis « Chargeur », et coche le branchement. Utile seulement si tu ne charges ton téléphone qu'au taf."
            case .bluetooth: return "Choisis « Bluetooth », puis un appareil qui reste au taf."
            case .tag: return "Choisis « NFC », touche « Scanner », approche le tag et donne-lui un nom."
            }
        }

        var departure: String {
            switch self {
            case .wifi: return "Refais pareil en cochant la déconnexion du Wi-Fi, avec l'action « Signal de départ »."
            case .carplay: return "Refais pareil en cochant la connexion à CarPlay, avec l'action « Signal de départ »."
            case .charger: return "Refais pareil en cochant le débranchement, avec l'action « Signal de départ »."
            case .bluetooth: return "Refais pareil avec la déconnexion si iOS la propose, avec l'action « Signal de départ ». Sinon, laisse le GPS noter ton départ."
            case .tag: return "Colle le tag à l'entrée ou dans ton casier : un passage pour l'arrivée, le suivant pour le départ."
            }
        }
    }

    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @State private var signal: Signal

    init(isTag: Bool = false) {
        _signal = State(initialValue: isTag ? .tag : .wifi)
    }

    var body: some View {
        PLTHeroScreen(title: "Signaux de secours") {
            DOFlowLayout {
                ForEach(Signal.allCases) { (s: Signal) in
                    DOPill(title: s.title, isOn: s == signal) { withAnimation(.snappy) { signal = s } }
                }
            }
            PLTHeroFigure("\(steps.count)", suffix: "étapes dans Raccourcis")
        } content: {
            stepsCard
            notes
        } bar: {
            Button("Ouvrir Raccourcis") {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            }
            .buttonStyle(.pltPrimary)
        }
    }

    private var steps: [GuideStep] {
        let first: String = "Dans Raccourcis, ouvre « Automatisation » et touche +."
        let run: String = "Choisis « Exécuter immédiatement » pour ne rien avoir à confirmer."
        let action: String = signal == .tag ? "Cherche « Life Tracker » et prends l'action « Pointer (arrivée ou départ) »."
            : "Cherche « Life Tracker » et prends l'action « Signal d'arrivée ». Écris « \(signal.title) » dans le nom du signal."
        let texts: [String] = [first, signal.arrival, run, action, signal.departure]
        return texts.enumerated().map { GuideStep(id: $0.offset + 1, text: $0.element) }
    }

    private var stepsCard: some View {
        PLTCard {
            ForEach(steps) { (step: GuideStep) in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(step.id)")
                        .font(.system(.headline, design: .rounded).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(palette.surfaceRaised, in: Circle())
                    Text(step.text)
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                        .padding(.top, Theme.Spacing.xs)
                }
                .padding(.vertical, Theme.Spacing.xs)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var notes: some View {
        DOMention(text: "La session créée reste à confirmer.",
                  detail: "Si une session tourne déjà, le signal d'arrivée ne change rien. Un départ dans les 5 minutes après l'arrivée est ignoré. Je ne vois pas si l'automatisation est bien créée : teste-la une fois. Les noms peuvent changer un peu selon ta version d'iOS.")
    }
}
