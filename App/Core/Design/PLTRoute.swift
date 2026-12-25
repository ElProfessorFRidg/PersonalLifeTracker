import SwiftUI

/// Un trajet : la route entre deux heures. Le bout en pointillés est ta marge, le jeton est à l'heure qu'il est.
struct PLTRoute: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    /// « 17:30 » et « 18:00 »
    let start: String
    let end: String
    let travelMinutes: Int
    var marginMinutes: Int = 0
    /// 0 : pas encore parti. 1 : arrivé.
    var progress: Double = 0
    var isLate: Bool = false
    /// À pied, en voiture, en transports.
    let traveller: String
    let destination: String

    private static let height: CGFloat = 64

    var body: some View {
        let total: Int = max(1, travelMinutes + marginMinutes)
        let part: Double = Double(travelMinutes) / Double(total)
        VStack(spacing: Theme.Spacing.xs) {
            PLTGrow { (growth: Double) in
                ZStack {
                    PLTRoad(from: part, to: 1)
                        .stroke(palette.heroOn.opacity(0.4), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 9]))
                        .opacity(growth)
                    PLTRoad(from: 0, to: part).stroke(palette.heroOn.opacity(0.18), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    PLTRoad(from: 0, to: part * growth)
                        .stroke(isLate ? palette.heroOver : palette.heroOn, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    badge(destination, fill: palette.heroOn, ink: palette.background, size: 34)
                        .scaleEffect(0.6 + 0.4 * growth)
                        .modifier(PLTOnRoad(at: 1))
                    badge(traveller, fill: isLate ? palette.heroOver : palette.accent, ink: isLate ? palette.background : palette.accentOn, size: 34)
                        .modifier(PLTOnRoad(at: min(1, max(0, progress)) * growth))
                }
            }
            .frame(height: PLTRoute.height)
            .pltAnimation(.smooth(duration: 0.6), value: progress)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(start).font(.headline.monospacedDigit())
                    Spacer(minLength: Theme.Spacing.s)
                    durations
                    Spacer(minLength: Theme.Spacing.s)
                    Text(end).font(.headline.monospacedDigit())
                }
                .lineLimit(1)
                VStack(spacing: Theme.Spacing.xxs) {
                    HStack {
                        Text(start)
                        Spacer(minLength: Theme.Spacing.s)
                        Text(end)
                    }
                    .font(.headline.monospacedDigit())
                    durations.multilineTextAlignment(.center)
                }
            }
            .foregroundStyle(palette.heroOn)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Départ \(start), \(PLTRoute.durations(travelMinutes, marginMinutes)), arrivée \(end)")
    }

    private var durations: some View {
        Text(PLTRoute.durations(travelMinutes, marginMinutes))
            .font(.subheadline.monospacedDigit())
            .opacity(0.8)
    }

    /// « 20 min, 10 de marge »
    static func durations(_ travel: Int, _ margin: Int) -> String {
        let way: String = Formatting.duration(minutes: travel).replacingOccurrences(of: " ", with: "\u{00A0}")
        return margin > 0 ? "\(way), \(margin)\u{00A0}de\u{00A0}marge" : way
    }

    private func badge(_ symbol: String, fill: Color, ink: Color, size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(fill, in: Circle())
    }
}

/// La route ondule un peu, comme une vraie.
private struct PLTRoad: Shape {
    let from: Double
    var to: Double
    var animatableData: Double {
        get { return to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        return Path { (p: inout Path) in
            guard to > from else { return }
            let steps: Int = max(2, Int((to - from) * 60))
            for index in 0...steps {
                let point: CGPoint = PLTRoad.point(from + (to - from) * Double(index) / Double(steps), in: rect.size)
                if index == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        }
    }

    static func point(_ fraction: Double, in size: CGSize) -> CGPoint {
        let side: Double = 17
        let x: Double = side + (Double(size.width) - side * 2) * fraction
        // Plate aux deux bouts, une bosse et un creux au milieu.
        let y: Double = Double(size.height) / 2 - sin(fraction * 2 * .pi) * sin(fraction * .pi) * 13
        return CGPoint(x: x, y: y)
    }
}

/// Pose le jeton sur la route, et l'y fait glisser.
private struct PLTOnRoad: ViewModifier, Animatable {
    var at: Double
    var animatableData: Double {
        get { return at }
        set { at = newValue }
    }

    func body(content: Content) -> some View {
        GeometryReader { (proxy: GeometryProxy) in
            content.position(PLTRoad.point(at, in: proxy.size))
        }
    }
}
