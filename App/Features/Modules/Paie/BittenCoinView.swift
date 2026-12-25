import SwiftUI

/// Une heure payée, en pièce : ce que mangent les frais et le trajet s'écarte, ce qui te reste tient au milieu.
struct BittenCoinView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let rate: ArgentTrueRate
    let money: (Int) -> String

    var body: some View {
        let total: Double = Double(max(1, rate.contractRateCents))
        let costs: Double = Double(rate.costsPerHourCents) / total
        let trip: Double = Double(rate.tripPerHourCents) / total
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.m))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.l))
        PLTCard {
            layout {
                PLTGrow { (growth: Double) in
                    ZStack {
                        CoinSlice(from: 0, to: 1 - costs - trip, away: 0).fill(palette.warning)
                        CoinSlice(from: 0, to: 1 - costs - trip, away: 0, scale: 0.8).stroke(palette.background.opacity(0.35), lineWidth: 2)
                        CoinSlice(from: 1 - costs - trip, to: 1 - costs, away: growth).fill(palette.chartErrand)
                        CoinSlice(from: 1 - costs, to: 1, away: growth).fill(palette.danger)
                    }
                }
                .frame(width: 124, height: 124)
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    line("Ce qui te reste", rate.trueRateCents, palette.warning)
                    if rate.tripPerHourCents > 0 { line("Trajet", rate.tripPerHourCents, palette.chartErrand) }
                    if rate.costsPerHourCents > 0 { line("Frais", rate.costsPerHourCents, palette.danger) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .animation(.spring(duration: 0.45), value: rate)
    }

    private func line(_ title: String, _ cents: Int, _ color: Color) -> some View {
        return HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Circle().fill(color).frame(width: 10, height: 10).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.footnote).foregroundStyle(palette.textSecondary)
                Text(money(cents)).font(.headline.monospacedDigit()).foregroundStyle(palette.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Une part de la pièce, en tours depuis le haut. `away` l'écarte du centre.
private struct CoinSlice: Shape {
    let from: Double
    let to: Double
    var away: Double
    var scale: Double = 1
    var animatableData: Double {
        get { return away }
        set { away = newValue }
    }

    func path(in rect: CGRect) -> Path {
        if to - from <= 0.001 { return Path() }
        // La place pour les parts écartées.
        let radius: Double = (Double(min(rect.width, rect.height)) / 2 - 10) * scale
        let middle: Double = (from + to) / 2 * 2 * .pi - .pi / 2
        let center: CGPoint = CGPoint(x: Double(rect.midX) + cos(middle) * 9 * away, y: Double(rect.midY) + sin(middle) * 9 * away)
        if to - from >= 0.999 { return Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)) }
        return Path { (p: inout Path) in
            p.move(to: center)
            p.addArc(center: center, radius: radius, startAngle: .degrees(from * 360 - 90), endAngle: .degrees(to * 360 - 90), clockwise: false)
            p.closeSubpath()
        }
    }
}
