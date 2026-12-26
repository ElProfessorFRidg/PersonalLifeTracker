import SwiftUI

/// Ta paie dans un seau percé : un filet par abonnement, aussi large que son prix. Résilié, le trou est rebouché.
/// La liste dessous dit la même chose : le dessin est muet pour VoiceOver.
struct LeakyBucket: View {
    @Environment(\.palette) private var palette
    let items: [Subscription]
    /// Les trous rebouchés.
    let patches: Int
    /// Ce qui reste dans le seau, de 0 à 1.
    let level: Double
    /// Au premier affichage, rien ne coule encore.
    @State private var isPosed: Bool = false

    private static let size: CGSize = CGSize(width: 320, height: 196)
    static let gold: [Color] = [Color(hex: 0xFFE08A), Color(hex: 0xE5A62B)]
    private static let edge: Color = Color(hex: 0x9A6410)

    private static let seams: [(angle: Double, x: CGFloat, y: CGFloat)] = [(-12, 118, 88), (9, 200, 80), (-5, 160, 96)]

    private struct Leak: Identifiable {
        let id: String
        let name: String
        let width: CGFloat
        let hole: CGPoint
        let end: CGPoint
    }

    private var leaks: [Leak] {
        let shown: [Subscription] = Array(items.prefix(5))
        let largest: Int = max(1, shown.map { Subscriptions.monthly($0) }.max() ?? 1)
        return shown.enumerated().map { (index: Int, item: Subscription) -> Leak in
            let place: CGFloat = (CGFloat(index) + 0.5) / CGFloat(shown.count)
            let share: CGFloat = CGFloat(Subscriptions.monthly(item)) / CGFloat(largest)
            return Leak(id: item.id, name: item.name, width: 3 + 9 * share, hole: CGPoint(x: 104 + 112 * place, y: 116), end: CGPoint(x: 12 + 296 * place, y: 172))
        }
    }

    var body: some View {
        let ink: Color = palette.heroOn
        let shownLevel: Double = isPosed ? min(0.92, max(0.18, level)) : 1
        ZStack {
            ForEach(leaks) { (leak: Leak) in
                LeakStream(hole: leak.hole, end: leak.end)
                    .trim(from: 0, to: isPosed ? 1 : 0)
                    .stroke(LinearGradient(colors: LeakyBucket.gold, startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: leak.width, lineCap: .round))
                    .pltAnimation(.easeIn(duration: 0.55).delay(0.25), value: isPosed)
                    .transition(.opacity)
                Ellipse()
                    .fill(LeakyBucket.gold[1])
                    .overlay { Ellipse().strokeBorder(LeakyBucket.edge.opacity(0.6), lineWidth: 1) }
                    .frame(width: 26 + leak.width * 2, height: 9)
                    .scaleEffect(isPosed ? 1 : 0.2)
                    .opacity(isPosed ? 1 : 0)
                    .position(x: leak.end.x, y: leak.end.y + 3)
                    .pltAnimation(.spring(duration: 0.5, bounce: 0.4).delay(0.75), value: isPosed)
                    .transition(.scale.combined(with: .opacity))
                Text(leak.name)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(width: 296 / CGFloat(max(1, leaks.count)) - 4)
                    .position(x: leak.end.x, y: 189)
                    .transition(.opacity)
            }
            BucketGold(level: shownLevel)
                .fill(LinearGradient(colors: LeakyBucket.gold, startPoint: .top, endPoint: .bottom))
                .clipShape(BucketBody())
                .pltAnimation(.spring(duration: 1.1, bounce: 0.25).delay(0.3), value: shownLevel)
            BucketBody().stroke(ink.opacity(0.85), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            BucketHandle().stroke(ink.opacity(0.55), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            ForEach(0..<min(3, patches), id: \.self) { (index: Int) in
                BucketPatch(ink: ink)
                    .rotationEffect(.degrees(LeakyBucket.seams[index].angle))
                    .position(x: LeakyBucket.seams[index].x, y: LeakyBucket.seams[index].y)
                    .transition(.scale(scale: 1.8).combined(with: .opacity))
            }
        }
        .frame(width: LeakyBucket.size.width, height: LeakyBucket.size.height)
        .frame(maxWidth: .infinity)
        .pltAnimation(.spring(duration: 0.6, bounce: 0.35), value: patches)
        .pltAnimation(.spring(duration: 0.6, bounce: 0.35), value: items.map { $0.id })
        .onAppear { isPosed = true }
        .accessibilityHidden(true)
    }
}

/// Du trou vers sa flaque : ça part de côté, puis ça tombe.
private struct LeakStream: Shape {
    let hole: CGPoint
    let end: CGPoint

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: hole)
        path.addQuadCurve(to: end, control: CGPoint(x: end.x, y: hole.y + 14))
        return path
    }
}

private struct BucketBody: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: 78, y: 26))
        path.addLine(to: CGPoint(x: 96, y: 108))
        path.addQuadCurve(to: CGPoint(x: 106, y: 116), control: CGPoint(x: 98, y: 116))
        path.addLine(to: CGPoint(x: 214, y: 116))
        path.addQuadCurve(to: CGPoint(x: 224, y: 108), control: CGPoint(x: 222, y: 116))
        path.addLine(to: CGPoint(x: 242, y: 26))
        path.closeSubpath()
        return path
    }
}

private struct BucketHandle: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: 80, y: 24))
        path.addQuadCurve(to: CGPoint(x: 240, y: 24), control: CGPoint(x: 160, y: -18))
        return path
    }
}

/// Le niveau, avec une petite vague.
private struct BucketGold: Shape {
    var level: Double

    var animatableData: Double {
        get { return level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let top: CGFloat = 116 - 84 * CGFloat(level)
        var path: Path = Path()
        path.move(to: CGPoint(x: 70, y: top))
        path.addQuadCurve(to: CGPoint(x: 160, y: top), control: CGPoint(x: 115, y: top - 6))
        path.addQuadCurve(to: CGPoint(x: 250, y: top), control: CGPoint(x: 205, y: top + 6))
        path.addLine(to: CGPoint(x: 250, y: 120))
        path.addLine(to: CGPoint(x: 70, y: 120))
        path.closeSubpath()
        return path
    }
}

/// Une rustine cousue.
private struct BucketPatch: View {
    let ink: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color(hex: 0xF4EFE4))
            .overlay { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color(hex: 0x6B4A16), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])).padding(3) }
            .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(ink.opacity(0.6), lineWidth: 1) }
            .frame(width: 26, height: 22)
    }
}
