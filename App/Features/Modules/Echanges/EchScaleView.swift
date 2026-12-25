import SwiftUI

/// Une balance : à gauche ce que tu dois, à droite ce qu'on te doit. Elle penche du côté le plus lourd, un bloc par tranche de deux heures.
struct EchScaleView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.palette) private var palette
    @State private var isSettled: Bool = false
    let balance: EchBalance

    var body: some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let tilt: Double = isStill || isSettled ? EchScaleView.tilt(balance) : 0
        VStack(spacing: Theme.Spacing.s) {
            ZStack {
                ScaleFrame(tilt: tilt).stroke(palette.heroOn, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                ScaleBlocks(tilt: tilt, count: EchScaleView.blocks(balance.iOwe), side: -1).fill(palette.warning)
                ScaleBlocks(tilt: tilt, count: EchScaleView.blocks(balance.owedToMe), side: 1).fill(palette.success)
            }
            .frame(height: 132)
            .frame(maxWidth: 300)
            .frame(maxWidth: .infinity)
            .animation(isStill ? nil : .spring(duration: 1.1, bounce: 0.5), value: tilt)
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                side("Tu dois", balance.iOwe)
                side("On te doit", balance.owedToMe)
            }
        }
        .onAppear { isSettled = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tu dois \(Formatting.duration(minutes: balance.iOwe)), on te doit \(Formatting.duration(minutes: balance.owedToMe))")
    }

    private func side(_ title: String, _ minutes: Int) -> some View {
        VStack(spacing: 2) {
            PLTHeroCaption(title)
            Text(Formatting.duration(minutes: minutes))
                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(palette.heroOn)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    /// En degrés, positif quand la droite descend. À 8 h d'écart, elle touche presque.
    static func tilt(_ balance: EchBalance) -> Double {
        return max(-1, min(1, Double(balance.owedToMe - balance.iOwe) / 480)) * 13
    }

    static func blocks(_ minutes: Int) -> Int {
        return minutes <= 0 ? 0 : min(6, (minutes + 119) / 120)
    }
}

/// Où pend chaque plateau pour un angle donné.
private struct ScaleLayout {
    let pivot: CGPoint
    let arm: CGFloat
    let drop: CGFloat = 46
    let pan: CGFloat = 40

    init(_ rect: CGRect) {
        pivot = CGPoint(x: rect.midX, y: rect.minY + 34)
        arm = max(40, rect.width / 2 - 46)
    }

    func tip(_ side: CGFloat, tilt: Double) -> CGPoint {
        let angle: CGFloat = CGFloat(tilt * .pi / 180)
        return CGPoint(x: pivot.x + side * arm * cos(angle), y: pivot.y + side * arm * sin(angle))
    }
}

private struct ScaleFrame: Shape {
    var tilt: Double
    var animatableData: Double {
        get { return tilt }
        set { tilt = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let layout: ScaleLayout = ScaleLayout(rect)
        return Path { (p: inout Path) in
            p.move(to: layout.pivot)
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 2))
            p.move(to: CGPoint(x: rect.midX - 30, y: rect.maxY - 2))
            p.addLine(to: CGPoint(x: rect.midX + 30, y: rect.maxY - 2))
            p.move(to: layout.tip(-1, tilt: tilt))
            p.addLine(to: layout.tip(1, tilt: tilt))
            for side in [CGFloat(-1), CGFloat(1)] {
                let tip: CGPoint = layout.tip(side, tilt: tilt)
                let floor: CGFloat = tip.y + layout.drop
                p.move(to: CGPoint(x: tip.x - layout.pan, y: floor))
                p.addLine(to: tip)
                p.addLine(to: CGPoint(x: tip.x + layout.pan, y: floor))
                p.move(to: CGPoint(x: tip.x - layout.pan, y: floor))
                p.addQuadCurve(to: CGPoint(x: tip.x + layout.pan, y: floor), control: CGPoint(x: tip.x, y: floor + 22))
                p.addLine(to: CGPoint(x: tip.x - layout.pan, y: floor))
            }
        }
    }
}

private struct ScaleBlocks: Shape {
    var tilt: Double
    let count: Int
    let side: CGFloat
    var animatableData: Double {
        get { return tilt }
        set { tilt = newValue }
    }

    /// Trois en bas, deux au-dessus, un au sommet.
    func path(in rect: CGRect) -> Path {
        let layout: ScaleLayout = ScaleLayout(rect)
        let tip: CGPoint = layout.tip(side, tilt: tilt)
        let floor: CGFloat = tip.y + layout.drop - 2
        let size: CGFloat = 11
        var left: Int = count
        var level: Int = 0
        return Path { (p: inout Path) in
            while left > 0 && level < 3 {
                let inRow: Int = min(left, 3 - level)
                let width: CGFloat = CGFloat(inRow) * (size + 2) - 2
                for index in 0..<inRow {
                    let origin: CGPoint = CGPoint(x: tip.x - width / 2 + CGFloat(index) * (size + 2), y: floor - CGFloat(level + 1) * (size + 2))
                    p.addRoundedRect(in: CGRect(origin: origin, size: CGSize(width: size, height: size)), cornerSize: CGSize(width: 3, height: 3))
                }
                left -= inRow
                level += 1
            }
        }
    }
}
