import SwiftUI

/// Un lieu à ajouter : où c'est, quand tu y passes, et la réponse en un toucher. La carte ouvre le détail.
struct PlaceProposalCard: View {
    @Environment(\.palette) private var palette
    let proposal: PlaceProposal
    /// Première carte : elle porte l'action principale de l'écran.
    let isFirst: Bool
    let onAnswer: (PlaceSuggestionAnswer) -> Void
    let onOpen: () -> Void
    let onIgnore: () -> Void

    var body: some View {
        PLTCard(raised: isFirst) {
            Button(action: onOpen) {
                PlaceSpotMap(latitude: proposal.latitude, longitude: proposal.longitude, type: proposal.guess?.type)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Vérifier sur la carte")
            .accessibilityValue(proposal.address ?? "")
            if let presence = proposal.presence {
                Label(presence, systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.accent)
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text(proposal.question)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Ignorer", action: onIgnore)
                    .accessibilityLabel("Ignorer ce lieu")
            }
            details
            answers
        }
    }

    @ViewBuilder
    private var details: some View {
        if proposal.address != nil || !proposal.facts.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if let address = proposal.address {
                    Text(address)
                        .font(.subheadline.weight(.semibold))
                }
                ForEach(proposal.facts, id: \.self) { (fact: String) in
                    Text(fact)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var answers: some View {
        if let guess = proposal.guess {
            if isFirst {
                Button("Oui, l'ajouter") { onAnswer(guess) }
                    .buttonStyle(.pltPrimary)
                    .accessibilityLabel("Oui, l'ajouter : \(guess.title)")
            } else {
                Button("Oui, l'ajouter") { onAnswer(guess) }
                    .buttonStyle(.pltSecondary)
                    .accessibilityLabel("Oui, l'ajouter : \(guess.title)")
            }
        }
        DOFlowLayout {
            ForEach(proposal.answers.filter { (a: PlaceSuggestionAnswer) -> Bool in return !a.isGuess }) { (answer: PlaceSuggestionAnswer) in
                DOPill(title: answer.title) { onAnswer(answer) }
            }
            DOPill(title: "Autre", action: onOpen)
        }
    }
}
