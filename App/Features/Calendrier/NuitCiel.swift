import SwiftUI

/// La nuit en un arc : la lune part de la fin du taf, le sommeil s'éclaire, le soleil attend au réveil.
struct NuitCiel: View {
    @Environment(\.palette) private var palette
    let start: Date
    let end: Date
    /// Nil : la nuit est libre, la lune va jusqu'au bout.
    let plan: NightPlan?

    private static let moon: Color = Color(red: 0.98, green: 0.87, blue: 0.58)
    /// Étoiles fixes, en part de la largeur et de la hauteur.
    private static let stars: [(x: Double, y: Double, size: CGFloat)] = [
        (0.08, 0.30, 3), (0.19, 0.08, 2), (0.31, 0.34, 2), (0.42, 0.10, 3), (0.50, 0.62, 2), (0.60, 0.22, 2), (0.37, 0.72, 2), (0.71, 0.55, 3), (0.82, 0.12, 2), (0.93, 0.34, 2)
    ]

    var body: some View {
        PLTGrow { (growth: Double) in
            GeometryReader { (proxy: GeometryProxy) in
                let arc: NuitArc = NuitArc(size: proxy.size)
                let bed: Double = plan.map { share($0.bed) } ?? 0
                let wake: Double = plan.map { share($0.wake) } ?? 1
                ZStack {
                    ForEach(0..<NuitCiel.stars.count, id: \.self) { (index: Int) in
                        Circle().fill(palette.textSecondary)
                            .frame(width: NuitCiel.stars[index].size, height: NuitCiel.stars[index].size)
                            .position(x: proxy.size.width * NuitCiel.stars[index].x, y: proxy.size.height * NuitCiel.stars[index].y)
                            .opacity(growth * 0.8)
                    }
                    arc.path(0, 1).stroke(palette.fill, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    arc.path(bed, bed + (wake - bed) * growth).stroke(NuitCiel.moon.opacity(0.85), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(palette.warning)
                        .rotationEffect(.degrees(growth * 90))
                        .position(arc.point(wake))
                        .offset(x: 16, y: -20)
                        .opacity(growth)
                    NuitLune(progress: bed * growth, arc: arc, color: NuitCiel.moon)
                }
            }
        }
        .frame(height: 132)
        .accessibilityHidden(true)
    }

    private func share(_ date: Date) -> Double {
        return min(1, max(0, date.timeIntervalSince(start) / max(1, end.timeIntervalSince(start))))
    }
}

private struct NuitLune: View, Animatable {
    var progress: Double
    let arc: NuitArc
    let color: Color

    var animatableData: Double {
        get { return progress }
        set { progress = newValue }
    }

    var body: some View {
        Image(systemName: "moon.fill")
            .font(.system(size: 30))
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.6), radius: 10)
            .position(arc.point(progress))
            .offset(y: -24)
    }
}

/// Un morceau de cercle posé sur toute la largeur.
private struct NuitArc {
    private let center: CGPoint
    private let radius: CGFloat
    private let half: Double

    init(size: CGSize) {
        let chord: CGFloat = max(40, size.width - 56)
        let rise: CGFloat = 78
        radius = (chord * chord / 4 + rise * rise) / (2 * rise)
        center = CGPoint(x: size.width / 2, y: size.height - 10 - rise + radius)
        half = asin(Double(min(1, chord / 2 / radius)))
    }

    func point(_ t: Double) -> CGPoint {
        let angle: Double = -.pi / 2 - half + 2 * half * t
        return CGPoint(x: center.x + radius * CGFloat(cos(angle)), y: center.y + radius * CGFloat(sin(angle)))
    }

    func path(_ from: Double, _ to: Double) -> NuitTrait {
        return NuitTrait(center: center, radius: radius, half: half, from: from, to: to)
    }
}

private struct NuitTrait: Shape {
    let center: CGPoint
    let radius: CGFloat
    let half: Double
    var from: Double
    var to: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { return AnimatablePair(from, to) }
        set {
            from = newValue.first
            to = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let base: Double = -.pi / 2 - half
        let first: Double = base + 2 * half * from
        let last: Double = base + 2 * half * max(from + 0.0001, to)
        return Path { (path: inout Path) in
            path.addArc(center: center, radius: radius, startAngle: .radians(first), endAngle: .radians(last), clockwise: false)
        }
    }
}
