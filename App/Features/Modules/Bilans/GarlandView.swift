import SwiftUI

/// Douze ampoules sur un fil, une par mois. Tenue, elle brille. Un doigt dessus dit le mois.
struct GarlandView: View {
    let bulbs: [ResolutionBulb]
    @Binding var picked: Int?
    @Environment(\.palette) private var palette
    @Environment(\.pltReduceAnimations) private var isCalm
    @State private var isDim: Bool = false

    private static let colors: [Color] = [Color(hex: 0xFFC53D), Color(hex: 0xFF7A59), Color(hex: 0x4FC3A1), Color(hex: 0x5B9BFF), Color(hex: 0xC58BFF)]
    private static let letters: [String] = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        GeometryReader { (geo: GeometryProxy) in
            let step: CGFloat = geo.size.width / 12
            ZStack(alignment: .topLeading) {
                GarlandWire(count: 12).stroke(palette.textTertiary, style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(height: 20)
                ForEach(bulbs) { (one: ResolutionBulb) in
                    bulb(one)
                        .frame(width: step, height: 62, alignment: .top)
                        .offset(x: step * CGFloat(one.id - 1), y: 9)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { (value: SpatialTapGesture.Value) in
                let month: Int = min(12, max(1, Int(value.location.x / max(1, step)) + 1))
                picked = picked == month ? nil : month
            })
        }
        .frame(height: 74)
        .sensoryFeedback(.selection, trigger: picked)
        // L'ampoule du moment clignote trois fois, puis reste allumée : rien ne tourne en fond.
        .task {
            if isCalm { return }
            for _ in 0..<3 {
                try? await Task.sleep(for: .seconds(0.45))
                if Task.isCancelled { return }
                isDim = true
                try? await Task.sleep(for: .seconds(0.45))
                isDim = false
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cette année")
        .accessibilityValue(DonneesText.plural(bulbs.filter { $0.light == .lit }.count, "mois tenu", "mois tenus"))
    }

    private func bulb(_ one: ResolutionBulb) -> some View {
        let color: Color = GarlandView.colors[(one.id - 1) % GarlandView.colors.count]
        let isPicked: Bool = picked == one.id
        return VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(palette.textTertiary).frame(width: 8, height: 7)
            glass(one.light, color: color)
                .frame(width: 15, height: 22)
                .scaleEffect(isPicked ? 1.3 : 1, anchor: .top)
                .pltAnimation(.spring(duration: 0.35, bounce: 0.4), value: isPicked)
            Text(GarlandView.letters[one.id - 1])
                .font(.system(size: 11, weight: isPicked ? .bold : .medium))
                .foregroundStyle(isPicked ? palette.textPrimary : palette.textSecondary)
                .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func glass(_ light: ResolutionBulb.Light, color: Color) -> some View {
        switch light {
        case .lit:
            BulbGlass().fill(color).shadow(color: color.opacity(0.85), radius: 7)
        case .running:
            BulbGlass().fill(color).shadow(color: color.opacity(isDim ? 0 : 0.85), radius: 7)
                .opacity(isDim ? 0.35 : 1)
                .pltAnimation(.easeInOut(duration: 0.4), value: isDim)
        case .half:
            BulbGlass().fill(color.opacity(0.45)).overlay { BulbGlass().stroke(color, lineWidth: 1.5) }
        case .dark:
            BulbGlass().fill(palette.fill).overlay { BulbGlass().stroke(palette.textTertiary, lineWidth: 1.5) }
        case .ahead, .off:
            BulbGlass().stroke(palette.textTertiary.opacity(light == .off ? 0.35 : 0.8), style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2.5]))
        }
    }
}

/// Étroite à la douille, ronde en bas.
private struct BulbGlass: Shape {
    func path(in rect: CGRect) -> Path {
        let neck: CGFloat = rect.width * 0.24
        let belly: CGFloat = rect.height * 0.66
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.midX - neck, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control1: CGPoint(x: rect.minX - rect.width * 0.14, y: rect.minY + belly * 0.55),
                      control2: CGPoint(x: rect.minX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.midX + neck, y: rect.minY), control1: CGPoint(x: rect.maxX, y: rect.maxY),
                      control2: CGPoint(x: rect.maxX + rect.width * 0.14, y: rect.minY + belly * 0.55))
        path.closeSubpath()
        return path
    }
}

/// Le fil passe par chaque douille et pend un peu entre deux.
private struct GarlandWire: Shape {
    let count: Int

    func path(in rect: CGRect) -> Path {
        let step: CGFloat = rect.width / CGFloat(count)
        let top: CGFloat = rect.minY + 10
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + 3))
        path.addLine(to: CGPoint(x: rect.minX + step / 2, y: top))
        for index in 1..<count {
            let end: CGFloat = rect.minX + step * (CGFloat(index) + 0.5)
            path.addQuadCurve(to: CGPoint(x: end, y: top), control: CGPoint(x: end - step / 2, y: top + 7))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 3))
        return path
    }
}
