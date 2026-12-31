import SwiftUI

/// Le créneau prévu, et ce qui déborde après l'heure.
struct OverrunBar: View {
    @Environment(\.palette) private var palette
    let planned: Int
    let extra: Int

    /// Le dépassement garde au moins un sixième de la largeur, sinon dix minutes ne se voient pas.
    static func share(planned: Int, extra: Int) -> Double {
        return min(0.6, max(0.17, Double(extra) / Double(max(1, planned + extra))))
    }

    var body: some View {
        PLTGrow { (growth: Double) in
            GeometryReader { (proxy: GeometryProxy) in
                let spill: CGFloat = width(proxy.size.width)
                HStack(spacing: 3) {
                    UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6).fill(palette.workSoft)
                    UnevenRoundedRectangle(bottomTrailingRadius: 6, topTrailingRadius: 6)
                        .fill(palette.work)
                        .frame(width: spill)
                        .scaleEffect(x: CGFloat(growth), anchor: .leading)
                }
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    private func width(_ full: CGFloat) -> CGFloat {
        return full * CGFloat(OverrunBar.share(planned: planned, extra: extra))
    }
}
