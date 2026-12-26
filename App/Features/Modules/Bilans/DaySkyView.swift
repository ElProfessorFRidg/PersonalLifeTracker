import SwiftUI

/// Le ciel de tes jours : plus tu en vois, plus t'es libre. Les créneaux le cachent.
struct DaySkyView: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 44
    let days: [DaySky]

    private static let sky: [Gradient.Stop] = [
        Gradient.Stop(color: Color(hex: 0x35407F), location: 0),
        Gradient.Stop(color: Color(hex: 0xFFB48A), location: 0.11),
        Gradient.Stop(color: Color(hex: 0x9CD3F5), location: 0.24),
        Gradient.Stop(color: Color(hex: 0x9CD3F5), location: 0.64),
        Gradient.Stop(color: Color(hex: 0xFFA878), location: 0.78),
        Gradient.Stop(color: Color(hex: 0x4A3F86), location: 0.89),
        Gradient.Stop(color: Color(hex: 0x1C2456), location: 1)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(days) { (day: DaySky) in
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if days.count > 1 {
                        Text(day.name).font(.footnote.weight(.semibold)).foregroundStyle(palette.heroOn)
                    }
                    band(day)
                }
            }
        }
        // La liste juste dessous dit les mêmes heures.
        .accessibilityHidden(true)
    }

    private func band(_ day: DaySky) -> some View {
        PLTGrow { (growth: Double) in
            GeometryReader { (proxy: GeometryProxy) in
                let width: CGFloat = proxy.size.width
                ZStack(alignment: .topLeading) {
                    LinearGradient(stops: DaySkyView.sky, startPoint: .leading, endPoint: .trailing)
                    // Le soleil passe à midi, puis ton jour se remplit.
                    Circle().fill(Color(hex: 0xFFE58A))
                        .frame(width: proxy.size.height * 0.42)
                        .position(x: width * (0.1 + 0.34 * growth), y: proxy.size.height * (0.9 - 0.5 * growth))
                    ForEach(Array(day.blocks.enumerated()), id: \.offset) { (_: Int, block: DaySky.Block) in
                        cover(block, width: width, growth: growth)
                    }
                    if let now = day.now {
                        // Dans un créneau, le trait s'ouvre au milieu pour laisser lire l'heure.
                        let isInside: Bool = day.blocks.contains { $0.range.contains(now) }
                        VStack(spacing: 0) {
                            Capsule().fill(.white).frame(maxHeight: isInside ? 7 : .infinity)
                            if isInside {
                                Spacer(minLength: 0)
                                Capsule().fill(.white).frame(height: 7)
                            }
                        }
                            .frame(width: 3)
                            .padding(.vertical, 4)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .offset(x: width * now - 1.5)
                    }
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func cover(_ block: DaySky.Block, width: CGFloat, growth: Double) -> some View {
        let full: CGFloat = max(6, width * (block.range.upperBound - block.range.lowerBound))
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(palette.background)
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(block.activity.tone.chart(palette).opacity(0.35))
            ViewThatFits(in: .horizontal) {
                Label(block.start, systemImage: block.activity.symbolName)
                Image(systemName: block.activity.symbolName)
                Color.clear
            }
            .font(.footnote.weight(.bold).monospacedDigit())
            .foregroundStyle(palette.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .opacity(growth)
        }
        .frame(width: full * growth)
        .padding(.vertical, 3)
        .offset(x: width * block.range.lowerBound)
    }
}
