import SwiftUI

/// Chaque ligne de la fiche posée sur l'estimation : plein ce qui est payé, en pointillés ce qui était attendu, l'écart en couleur.
struct SlipLinesView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let lines: [ArgentSlipLine]

    var body: some View {
        PLTCard {
            ForEach(lines, id: \.label) { (line: ArgentSlipLine) in
                row(line)
                if line.label != lines.last?.label { Rectangle().fill(palette.separator).frame(height: 1) }
            }
        }
    }

    private func row(_ line: ArgentSlipLine) -> some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.s))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            layout {
                Text(line.label).font(.headline).foregroundStyle(palette.textPrimary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Label(line.status.title, systemImage: line.status == .match ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tint(line.status))
            }
            if let ratio = line.ratio { SlipBar(ratio: ratio, gap: tint(line.status)) }
            layout {
                Text("Fiche \(line.paid)").foregroundStyle(palette.textPrimary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text("Estimé \(line.expected)").foregroundStyle(palette.textSecondary)
            }
            .font(.subheadline.monospacedDigit())
            if !line.detail.isEmpty {
                Text(line.detail).font(.footnote).foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func tint(_ status: ArgentSlipStatus) -> Color {
        switch status {
        case .match: return palette.success
        case .likely: return palette.danger
        case .possible, .check: return palette.warning
        }
    }
}

private struct SlipBar: View {
    @Environment(\.palette) private var palette
    /// Payé divisé par attendu.
    let ratio: Double
    let gap: Color

    var body: some View {
        // La plus longue des deux prend toute la largeur.
        let full: Double = max(1, ratio)
        let paid: Double = ratio / full
        let expected: Double = 1 / full
        let hasGap: Bool = abs(ratio - 1) > 0.01
        PLTGrow { (growth: Double) in
            ZStack {
                if hasGap { SlipSpan(from: min(paid, expected), to: min(paid, expected) + abs(paid - expected) * growth).fill(gap.opacity(0.35)) }
                SlipSpan(from: 0, to: min(paid, expected) * growth).fill(palette.textPrimary)
                SlipSpan(from: 0, to: expected, inset: 0.75).stroke(palette.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

private struct SlipSpan: Shape {
    let from: Double
    var to: Double
    var inset: CGFloat = 0
    var animatableData: Double {
        get { return to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let part: CGRect = CGRect(x: rect.minX + rect.width * CGFloat(from), y: rect.minY, width: max(3, rect.width * CGFloat(to - from)), height: rect.height)
        return RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: part.insetBy(dx: inset, dy: inset))
    }
}
