import SwiftUI

/// La tasse de la pause : pleine au début, elle se vide pendant que tu souffles. Toucher la tasse démarre ou finit la pause,
/// comme la ligne écrite dessous : le dessin est donc muet pour VoiceOver.
struct BreakCup: View {
    @Environment(\.palette) private var palette
    /// Début de la pause en cours, nil sinon.
    let start: Date?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TimelineView(.periodic(from: Date(), by: 5)) { (timeline: TimelineViewDefaultContext) in
                PLTGrow { (growth: Double) in cup(level: BreaksRules.cupLevel(start: start, now: timeline.date) * growth) }
            }
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: start)
        .accessibilityHidden(true)
    }

    private func cup(level: Double) -> some View {
        ZStack {
            Ellipse().fill(palette.surfaceRaised)
                .overlay { Ellipse().strokeBorder(palette.edge, lineWidth: 1) }
                .frame(width: 176, height: 26)
                .offset(y: 64)
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(palette.heroOn.opacity(0.45), lineWidth: 9)
                .frame(width: 44, height: 50)
                .offset(x: 62, y: 8)
            mug(level: level)
            steam.opacity(level > 0.25 ? 1 : 0)
                .offset(y: -74)
        }
        .frame(width: 190, height: 176)
        .contentShape(Rectangle())
        .pltAnimation(.easeInOut(duration: 0.8), value: level)
    }

    private func mug(level: Double) -> some View {
        let shape: UnevenRoundedRectangle = UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 38, bottomTrailingRadius: 38, topTrailingRadius: 8, style: .continuous)
        return ZStack(alignment: .bottom) {
            shape.fill(palette.background.opacity(0.7))
            VStack(spacing: 0) {
                Color(hex: 0xD9A871).frame(height: level > 0.02 ? 9 : 0)
                LinearGradient(colors: [Color(hex: 0x7A4A2B), Color(hex: 0x4A2A17)], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: 92 * level)
            shape.strokeBorder(palette.heroOn.opacity(0.45), lineWidth: 5)
            // Le reflet du verre.
            Capsule().fill(Color.white.opacity(0.28))
                .frame(width: 6, height: 44)
                .offset(x: -40, y: -34)
        }
        .frame(width: 112, height: 104)
        .clipShape(shape)
        .offset(y: 10)
    }

    private var steam: some View {
        HStack(spacing: 14) {
            ForEach(0..<3, id: \.self) { (index: Int) in
                SteamCurl()
                    .stroke(palette.heroOn.opacity(0.35), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 10, height: index == 1 ? 34 : 24)
            }
        }
        .frame(height: 34, alignment: .bottom)
    }
}

private struct SteamCurl: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.midY), control1: CGPoint(x: rect.minX, y: rect.maxY - rect.height * 0.15),
                      control2: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.15))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.minY), control1: CGPoint(x: rect.maxX, y: rect.midY - rect.height * 0.15),
                      control2: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.15))
        return path
    }
}
