import SwiftUI

/// Le chiffre du jour : un seul, en grand, avec l'écran qui va avec.
struct ChiffreDuJourCard: View {
    let chiffre: ChiffreDuJour
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationLink {
            if let day = chiffre.day {
                PlanningJourView(day: day)
            } else {
                ModuleScreenHost(moduleID: "recaps")
            }
        } label: {
            PLTCard {
                HStack {
                    Text("Chiffre du jour")
                        .font(.system(.headline, design: .rounded))
                    Spacer(minLength: Theme.Spacing.s)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityHidden(true)
                }
                Text(chiffre.value)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(chiffre.label)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }
}

/// « Ta semaine en chiffres » : la rétro du moment, à regarder ou à laisser.
struct RetroInviteCard: View {
    let retro: Retro
    let onOpen: () -> Void
    let onHide: () -> Void

    var body: some View {
        PLTCard {
            Text(retro.headline)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            SessionButtonPair {
                Button("Regarder", action: onOpen).buttonStyle(.pltPrimary)
                Button("Masquer", action: onHide).buttonStyle(.pltSecondary)
            }
        }
    }
}
