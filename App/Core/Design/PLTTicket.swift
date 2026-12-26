import SwiftUI

/// Calcul présenté comme un ticket : des lignes (`PLTTicketLine` ou une vue modifiable), un trait pointillé, puis le résultat sur fond coloré.
struct PLTTicket<Lines: View>: View {
    @Environment(\.palette) private var palette
    private let resultLabel: String
    private let result: String
    private let tone: PLTTone
    private let lines: Lines

    init(resultLabel: String, result: String, tone: PLTTone = .work, @ViewBuilder lines: () -> Lines) {
        self.resultLabel = resultLabel
        self.result = result
        self.tone = tone
        self.lines = lines()
    }

    var body: some View {
        VStack(spacing: 0) {
            lines
            PLTDashedLine()
                .stroke(palette.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .frame(height: 1)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(resultLabel).font(.headline)
                    Spacer(minLength: Theme.Spacing.s)
                    resultText
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(resultLabel).font(.headline)
                    resultText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(palette.heroOn)
            .padding(Theme.Spacing.m)
            .background(PLTHeroColors(tone: tone, palette: palette).base)
            .accessibilityElement(children: .combine)
        }
        .modifier(PLTGroupBackground(color: palette.surfaceRaised))
    }

    private var resultText: some View {
        Text(result.replacingOccurrences(of: " ", with: "\u{00A0}"))
            .font(.title2.weight(.bold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// Ligne d'un ticket : libellé, valeur, et une alerte courte sous le libellé si besoin.
struct PLTTicketLine: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let label: String
    let value: String
    var warning: String? = nil
    var isStrong: Bool = false

    var body: some View {
        let isStacked: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.s))
        return layout {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(label)
                    .font(isStrong ? .headline : .body)
                if let warning = warning {
                    Text(warning)
                        .font(.subheadline)
                        .foregroundStyle(palette.warning)
                }
            }
            if !isStacked { Spacer(minLength: Theme.Spacing.s) }
            Text(value.replacingOccurrences(of: " ", with: "\u{00A0}"))
                .font((isStrong ? Font.title3 : Font.body).weight(.semibold).monospacedDigit())
        }
        .foregroundStyle(palette.textPrimary)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Trait horizontal, à tracer en pointillé.
struct PLTDashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
