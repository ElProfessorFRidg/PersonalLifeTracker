import SwiftUI

/// Les barres d'une réponse : couchées pour deux ou trois valeurs, debout au-delà. Elles poussent une par une.
struct AskBarsView: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize
    let bars: [AskBar]

    private var top: Double { return max(bars.map { $0.value }.max() ?? 1, 1) }
    private var ink: Color { return tone == nil ? palette.textPrimary : palette.heroOn }
    /// En très grand texte, une ligne par valeur se lit mieux que douze colonnes.
    private var isLying: Bool { return bars.count <= 3 || typeSize.isAccessibilitySize }

    var body: some View {
        PLTGrow { (growth: Double) in
            if isLying { lying(growth) } else { standing(growth) }
        }
        .padding(.top, Theme.Spacing.s)
    }

    private func lying(_ growth: Double) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(bars.indices, id: \.self) { (index: Int) in
                if !bars[index].text.isEmpty { line(bars[index], growth: growth) }
            }
        }
    }

    private func line(_ bar: AskBar, growth: Double) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(DonneesText.capitalized(bar.spoken))
                Spacer(minLength: Theme.Spacing.s)
                Text(bar.text).monospacedDigit().fontWeight(bar.isMain ? .bold : .regular)
            }
            .font(.subheadline)
            Capsule()
                .fill(ink.opacity(bar.isMain ? 0.85 : 0.3))
                .frame(height: 10)
                .scaleEffect(x: (bar.value <= 0 ? 0.0001 : max(0.03, bar.value / top)) * growth, anchor: .leading)
        }
        .foregroundStyle(ink)
        .accessibilityElement(children: .combine)
    }

    private func standing(_ growth: Double) -> some View {
        HStack(alignment: .bottom, spacing: bars.count > 8 ? Theme.Spacing.xs : Theme.Spacing.s) {
            ForEach(bars.indices, id: \.self) { (index: Int) in
                column(bars[index], growth: growth)
            }
        }
    }

    private func column(_ bar: AskBar, growth: Double) -> some View {
        let full: CGFloat = CGFloat(bar.value / top) * 84
        return VStack(spacing: Theme.Spacing.xs) {
            Text(bar.isMain || bars.count <= 8 ? bar.text : " ")
                .font(.caption.weight(bar.isMain ? .bold : .regular).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: bars.count > 8, vertical: false)
                .frame(maxWidth: .infinity)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(ink.opacity(bar.isMain ? 0.85 : 0.3))
                .frame(height: max(4, full * CGFloat(growth)))
            Text(bar.label)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity)
        .frame(height: 130, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bar.spoken)
        .accessibilityValue(bar.text.isEmpty ? "rien" : bar.text)
    }
}
