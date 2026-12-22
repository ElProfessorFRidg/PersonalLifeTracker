import SwiftUI

/// Écran `glossary` : un mot, deux phrases.
struct GlossaryView: View {
    @Environment(\.palette) private var palette
    @State private var query: String = ""

    var body: some View {
        let found: [GlossaryTerm] = Glossary.search(query)
        return PLTScreen(title: "Termes expliqués") {
            TextField("Chercher un mot", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: 44)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            if found.isEmpty {
                PLTEmptyState(symbol: "character.book.closed", title: "Pas ce mot-là", message: "Essaie un mot plus court, comme « heures » ou « congé ».",
                              actionTitle: "Tout afficher", action: { query = "" })
            }
            LazyVStack(spacing: Theme.Spacing.s) {
                ForEach(found) { (term: GlossaryTerm) in
                    card(term)
                }
            }
            Text("Ce sont les règles générales du privé. Ta convention, ton contrat ou ton âge peuvent changer la réponse.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func card(_ term: GlossaryTerm) -> some View {
        PLTCard {
            Text(term.title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(term.text)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            if let raw = term.sourceURL, let url = URL(string: raw) {
                Link(term.isChecked ? "Service-Public, vérifié le \(Glossary.checkedOn)" : "Service-Public, à vérifier", destination: url)
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
    }
}

private struct GuideStep: Identifiable {
    let id: Int
    let text: String
}

/// Écrans `nfc` et `backup_signals` : créer l'automatisation dans Raccourcis, pas à pas.
struct SignalsGuideView: View {
    private enum Signal: String, CaseIterable, Identifiable {
        case wifi
        case carplay
        case charger
        case bluetooth

        var id: String { return rawValue }

        var title: String {
            switch self {
            case .wifi: return "Wi-Fi"
            case .carplay: return "CarPlay"
            case .charger: return "Chargeur"
            case .bluetooth: return "Bluetooth"
            }
        }

        /// Ce qu'il faut choisir dans Raccourcis pour l'arrivée.
        var arrival: String {
            switch self {
            case .wifi: return "Choisis « Wi-Fi », puis le réseau de ton taf, et coche la connexion."
            case .carplay: return "Choisis « CarPlay », et coche la déconnexion : tu viens de te garer."
            case .charger: return "Choisis « Chargeur », et coche le branchement. Utile seulement si tu ne charges ton téléphone qu'au taf."
            case .bluetooth: return "Choisis « Bluetooth », puis un appareil qui reste au taf."
            }
        }

        var departure: String {
            switch self {
            case .wifi: return "Refais pareil en cochant la déconnexion du Wi-Fi, avec l'action « Signal de départ »."
            case .carplay: return "Refais pareil en cochant la connexion à CarPlay, avec l'action « Signal de départ »."
            case .charger: return "Refais pareil en cochant le débranchement, avec l'action « Signal de départ »."
            case .bluetooth: return "Refais pareil avec la déconnexion si iOS la propose, avec l'action « Signal de départ ». Sinon, laisse le GPS noter ton départ."
            }
        }
    }

    let isNFC: Bool
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @State private var signal: Signal = .wifi

    init(isNFC: Bool) {
        self.isNFC = isNFC
    }

    var body: some View {
        PLTScreen(title: isNFC ? "Tag NFC" : "Signaux de secours") {
            intro
            if !isNFC {
                Picker("Signal", selection: $signal) {
                    ForEach(Signal.allCases) { (s: Signal) in Text(s.title).tag(s) }
                }
                .pickerStyle(.segmented)
            }
            stepsCard
            Button("Ouvrir Raccourcis") {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            }
            .buttonStyle(.pltPrimary)
            notes
        }
    }

    private var intro: some View {
        PLTCard {
            Text(isNFC ? "Pointe en posant ton téléphone" : "Un plan B quand le GPS rate")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            Text(isNFC ? "Colle un tag NFC (quelques centimes) à l'entrée ou dans ton casier. Le premier passage note ton arrivée, le suivant ton départ."
                       : "En sous-sol ou dans un centre commercial, le GPS se trompe. Raccourcis peut me prévenir à sa place.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var steps: [GuideStep] {
        let first: String = "Ouvre Raccourcis, onglet « Automatisation », puis touche +."
        let run: String = "Choisis « Exécuter immédiatement » pour ne rien avoir à confirmer."
        let texts: [String]
        if isNFC {
            texts = [first, "Choisis « NFC », touche « Scanner », approche le tag et donne-lui un nom.", run,
                     "Cherche « Life Tracker » et prends l'action « Pointer (arrivée ou départ) ».",
                     "Teste : pose le téléphone, puis regarde l'Accueil."]
        } else {
            texts = [first, signal.arrival, run, "Cherche « Life Tracker » et prends l'action « Signal d'arrivée ». Écris « \(signal.title) » dans le nom du signal.", signal.departure]
        }
        return texts.enumerated().map { GuideStep(id: $0.offset + 1, text: $0.element) }
    }

    private var stepsCard: some View {
        PLTCard {
            ForEach(steps) { (step: GuideStep) in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                    Text("\(step.id)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(palette.accent)
                    Text(step.text)
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                }
                .padding(.vertical, Theme.Spacing.xs)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("La session créée reste à confirmer. Si une session tourne déjà, le signal d'arrivée ne change rien. Un départ dans les 5 minutes après l'arrivée est ignoré, au cas où la connexion saute.")
            Text(isNFC ? "Je ne peux pas lire le tag moi-même : Apple réserve cet accès aux comptes développeur payants. C'est Raccourcis qui le lit."
                       : "Je ne vois jamais le nom de ton Wi-Fi ni tes appareils. Je ne sais pas non plus si l'automatisation est bien créée : teste-la une fois.")
            Text("Les noms exacts peuvent changer un peu selon ta version d'iOS.")
        }
        .font(.footnote)
        .foregroundStyle(palette.textSecondary)
    }
}
