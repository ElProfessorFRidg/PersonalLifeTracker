import SwiftUI

/// Ce que montre la barre d'une semaine, avec les mêmes pastilles que les lignes du planning : « Fait 4 h  Prévu 5 h  Contrat 13 h ».
struct HoursSplit: View {
    @Environment(\.palette) private var palette
    let done: Int
    let waiting: Int
    let planned: Int
    /// Nil quand l'écran l'affiche déjà.
    var contract: Int? = nil

    var body: some View {
        DOFlowLayout {
            if done > 0 { item("checkmark.circle.fill", palette.chartWork, "Fait", done) }
            if waiting > 0 { item("circle.dashed", palette.warning, "À confirmer", waiting) }
            if planned > 0 { item("circle", palette.chartWork, "Prévu", planned) }
            if let contract = contract { text("Contrat", contract) }
        }
    }

    private func item(_ symbol: String, _ tint: Color, _ label: String, _ minutes: Int) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            text(label, minutes)
        }
    }

    private func text(_ label: String, _ minutes: Int) -> some View {
        Text("\(label) \(ContractHoursText.hours(minutes))".replacingOccurrences(of: " ", with: "\u{00A0}"))
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(palette.textSecondary)
            .lineLimit(1)
    }
}
