import SwiftUI

/// Le créneau prévu en pointillés, ta vraie présence par-dessus, les pauses en creux.
struct SessionTraceView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let trace: SessionTrace
    let tone: PLTTone

    var body: some View {
        let colors: PLTHeroColors = PLTHeroColors(tone: tone, palette: palette)
        let ends: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            PLTGrow { (growth: Double) in
                ZStack {
                    SessionSpan(from: trace.done.lowerBound, to: trace.done.lowerBound + (trace.done.upperBound - trace.done.lowerBound) * growth)
                        .fill(colors.fill)
                    ForEach(Array(trace.pauses.enumerated()), id: \.offset) { (_: Int, pause: ClosedRange<Double>) in
                        SessionSpan(from: pause.lowerBound, to: pause.upperBound, minimum: 3, radius: 1).fill(colors.base).opacity(growth)
                    }
                    SessionSpan(from: trace.planned.lowerBound, to: trace.planned.upperBound, inset: 1)
                        .stroke(palette.heroOn, style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                }
            }
            .frame(height: 22)
            ends {
                PLTHeroCaption(trace.startText)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                PLTHeroCaption(trace.endText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Arrivée : \(trace.startText). Départ : \(trace.endText).")
    }
}

/// Un morceau de la largeur, entre deux fractions.
private struct SessionSpan: Shape {
    let from: Double
    var to: Double
    var minimum: CGFloat = 12
    var radius: CGFloat = 7
    var inset: CGFloat = 0

    var animatableData: Double {
        get { return to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let part: CGRect = CGRect(x: rect.minX + rect.width * CGFloat(from), y: rect.minY, width: max(minimum, rect.width * CGFloat(to - from)), height: rect.height)
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: part.insetBy(dx: inset, dy: inset))
    }
}
