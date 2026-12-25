import SwiftUI

/// En-tête des onglets racine, comme la maquette : petite ligne au-dessus (date, semaine...), grand titre, boutons ronds à droite.
/// À mettre en premier dans le contenu d'un `PLTScreen(title:hidesNavigationBar: true)`.
struct PLTRootHeader<Trailing: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    private let eyebrow: String?
    private let title: String
    private let trailing: Trailing

    init(eyebrow: String? = nil, title: String, @ViewBuilder trailing: () -> Trailing) {
        self.eyebrow = eyebrow
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: eyebrow == nil ? .center : .bottom, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow = eyebrow {
                    Text(eyebrow)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: Theme.Spacing.s)
            HStack(spacing: Theme.Spacing.s) {
                trailing
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension PLTRootHeader where Trailing == EmptyView {
    init(eyebrow: String? = nil, title: String) {
        self.init(eyebrow: eyebrow, title: title, trailing: { EmptyView() })
    }
}

/// Bouton rond de 44 pt (fond de carte, glyphe d'accent), comme `iconbtn` de la maquette.
struct PLTIconButton: View {
    @Environment(\.palette) private var palette
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(palette.surfaceRaised))
                .overlay { Circle().strokeBorder(palette.edge, lineWidth: 1) }
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(label)
    }
}
