import SwiftUI

/// Ligne de liste : icône optionnelle, titre, sous-titre, valeur (chiffres mono) et chevron.
/// Avec `action`, la ligne est un bouton de 44 pt minimum. À placer dans un PLTListGroup.
struct PLTRow: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltDensity) private var density
    @Environment(\.dynamicTypeSize) private var typeSize

    let symbol: String?
    /// Aperçu d'icône d'app (nom d'image) à la place du pictogramme.
    let appIcon: String?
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
         appIcon: String? = nil,
         tone: PLTTone = .accent,
         title: String,
         subtitle: String? = nil,
         value: String? = nil,
         showsChevron: Bool = false,
         showsSeparator: Bool = true,
         isValuePlaceholder: Bool = false,
         action: (() -> Void)? = nil) {
        self.symbol = symbol
        self.appIcon = appIcon
        self.tone = tone
        self.title = title
        self.subtitle = subtitle.map { DonneesText.label($0) }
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
            .buttonStyle(.pltRow)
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

    /// Pictogramme dans une pastille ronde : la couleur dit l'activité, le texte aussi.
    private func rowSymbol(_ name: String, ink: Color, fill: Color) -> some View {
        Image(systemName: name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ink)
            .frame(width: 36, height: 36)
            .background(fill, in: Circle())
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var valueText: some View {
        if let value = value {
            // « 15 h 57 » ou « 12,00 € » ne se coupe pas en deux lignes.
            Text(value.count <= 12 ? DonneesText.glued(value) : value)
                .font(.body.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
                .pltAnimation(value: value)
                .foregroundStyle(isValuePlaceholder ? palette.textSecondary : palette.textPrimary)
        }
    }

    private var rowContent: some View {
        let vertical: CGFloat = density == .compact ? Theme.Spacing.xs : Theme.Spacing.s
        return HStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            if let appIcon = appIcon {
                AppIconThumbnail(name: appIcon, side: 36)
            } else if isActivity {
                rowSymbol(symbol ?? "circle.fill", ink: tone.color(palette), fill: tone.soft(palette))
            } else if let symbol = symbol {
                rowSymbol(symbol, ink: tone.color(palette), fill: tone == .danger ? palette.dangerSoft : palette.fill)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(palette.textPrimary)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
                // En très grand texte, côte à côte, les deux se couperaient au milieu des mots.
                if typeSize.isAccessibilitySize { valueText }
            }
            Spacer(minLength: Theme.Spacing.s)
            if !typeSize.isAccessibilitySize { valueText }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, vertical)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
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
