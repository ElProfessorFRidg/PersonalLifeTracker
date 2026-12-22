import SwiftUI

/// Ligne de liste : icône optionnelle, titre, sous-titre, valeur (chiffres mono) et chevron.
/// Avec `action`, la ligne est un bouton de 44 pt minimum. À placer dans un PLTListGroup.
struct PLTRow: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltDensity) private var density

    let symbol: String?
    let tone: PLTTone
    let title: String
    let subtitle: String?
    let value: String?
    let showsChevron: Bool
    let showsSeparator: Bool
    /// Valeur connue mais pas encore choisie, ou à renseigner : en grisé.
    let isValuePlaceholder: Bool
    let action: (() -> Void)?

    init(symbol: String? = nil,
         tone: PLTTone = .accent,
         title: String,
         subtitle: String? = nil,
         value: String? = nil,
         showsChevron: Bool = false,
         showsSeparator: Bool = true,
         isValuePlaceholder: Bool = false,
         action: (() -> Void)? = nil) {
        self.symbol = symbol
        self.tone = tone
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.showsChevron = showsChevron
        self.showsSeparator = showsSeparator
        self.isValuePlaceholder = isValuePlaceholder
        self.action = action
    }

    var body: some View {
        if let action = action {
            Button(action: action) {
                rowContent
            }
            .buttonStyle(.plain)
        } else {
            rowContent
        }
    }

    private var isActivity: Bool {
        guard symbol != nil else { return false }
        switch tone {
        case .work, .study, .errand: return true
        case .accent, .danger, .neutral: return false
        }
    }

    private var rowContent: some View {
        let vertical: CGFloat = density == .compact ? Theme.Spacing.xs : Theme.Spacing.s
        return HStack(spacing: Theme.Spacing.m) {
            if isActivity {
                // Barre de couleur : taf, cours ou courses d'un coup d'oeil, le texte le dit aussi.
                Capsule()
                    .fill(tone.chart(palette))
                    .frame(width: 5)
                    .padding(.vertical, Theme.Spacing.xs)
                    .accessibilityHidden(true)
            } else if let symbol = symbol {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(tone.color(palette))
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(palette.textPrimary)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            if let value = value {
                Text(value)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isValuePlaceholder ? palette.textSecondary : palette.textPrimary)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, vertical)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
