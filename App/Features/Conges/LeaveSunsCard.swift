import SwiftUI

/// Tes jours acquis, un soleil chacun : couché s'il est pris, en pointillés s'il est prévu, plein s'il reste.
struct LeaveSunsCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var taps: Int = 0
    let balance: LeaveBalance

    private var suns: [LeaveSun] {
        return LeaveSuns.all(acquired: balance.carried + balance.acquired, taken: balance.taken, planned: balance.planned)
    }

    var body: some View {
        PLTCard {
            if !suns.isEmpty { sky }
            let layout: AnyLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.s))
            layout {
                if balance.carried > 0 { figure("Reste d'avant", balance.carried) }
                figure("Acquis", balance.acquired)
                figure("Pris", balance.taken, state: .taken)
                figure("Prévus", balance.planned, state: .planned)
            }
        }
    }

    private var sky: some View {
        Button { taps += 1 } label: {
            VStack(spacing: Theme.Spacing.xs) {
                ForEach(0..<LeaveSuns.rows(suns.count), id: \.self) { (row: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<LeaveSuns.perRow, id: \.self) { (column: Int) in cell(row * LeaveSuns.perRow + column) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHidden(true)
    }

    /// Les places vides de la dernière ligne gardent l'alignement.
    @ViewBuilder
    private func cell(_ index: Int) -> some View {
        if index < suns.count {
            let sun: LeaveSun = suns[index]
            PLTGrow { (growth: Double) in
                LeaveSunShape(state: sun.state)
                    .scaleEffect(growth * (0.5 + 0.5 * sun.size))
                    .rotationEffect(.degrees(-90 * (1 - growth)))
            }
            .modifier(ObjectSway(trigger: taps, angle: sun.state == .left ? 30 : 0, anchor: .center))
            .frame(minWidth: 0, maxWidth: .infinity)
        } else {
            Color.clear.frame(minWidth: 0, maxWidth: .infinity).frame(height: 28)
        }
    }

    private func figure(_ label: String, _ value: Double, state: LeaveSun.State? = nil) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                if let state = state {
                    LeaveSunShape(state: state)
                        .scaleEffect(0.55)
                        .frame(width: 16, height: 16)
                        .accessibilityHidden(true)
                }
                PLTHeroCaption(label)
            }
            Text(CongesFormat.number(value))
                .font(.title2.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct LeaveSunShape: View {
    @Environment(\.palette) private var palette
    let state: LeaveSun.State
    private let gold: Color = Color(hex: 0xFFB92E)

    var body: some View {
        ZStack {
            switch state {
            case .left:
                rays(gold)
                Circle().fill(gold).frame(width: 15, height: 15)
            case .planned:
                Circle().fill(gold.opacity(0.18)).frame(width: 22, height: 22)
                Circle().strokeBorder(palette.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])).frame(width: 22, height: 22)
            case .taken:
                // Derrière l'horizon.
                Circle().fill(palette.textTertiary).frame(width: 17, height: 17)
                    .mask(alignment: .top) { Rectangle().frame(width: 17, height: 8.5) }
                    .offset(y: 1)
                Capsule().fill(palette.textTertiary).frame(width: 24, height: 2).offset(y: 3)
            }
        }
        .frame(width: 28, height: 28)
    }

    private func rays(_ color: Color) -> some View {
        ForEach(0..<8, id: \.self) { (index: Int) in
            Capsule().fill(color)
                .frame(width: 2.5, height: 4)
                .offset(y: -11.5)
                .rotationEffect(.degrees(Double(index) * 45))
        }
    }
}
