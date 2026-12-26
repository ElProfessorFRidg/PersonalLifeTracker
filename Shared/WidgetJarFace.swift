import SwiftUI

/// Le bocal de l'objectif en cours, son nom et où il en est.
struct WidgetJarFace: View {
    let jar: WidgetSnapshot.Jar

    private var palette: Palette { return Theme.dark }

    private var drawing: CoinJarDrawing {
        return CoinJarDrawing(count: CoinJar.count(savedCents: Int(jar.share * 10_000), targetCents: 10_000), isFull: jar.share >= 1, symbol: jar.symbol,
                              line: palette.textPrimary, lid: palette.work)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(jar.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .privacySensitive()
            HStack(alignment: .bottom, spacing: Theme.Spacing.xs) {
                Text("\(jar.percent)\u{00A0}%")
                    .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Canvas { (context: inout GraphicsContext, size: CGSize) in drawing.draw(in: context, size: size) }
                    .aspectRatio(CoinJarDrawing.box.width / CoinJarDrawing.box.height, contentMode: .fit)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
