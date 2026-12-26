import SwiftUI

/// Le tracé de la route, mesuré : la voiture avance à la même allure dans les virages et en ligne droite.
struct RoadCurve {
    let points: [CGPoint]
    private let lengths: [CGFloat]

    init(size: CGSize) {
        var points: [CGPoint] = []
        for step in 0...90 {
            let t: Double = Double(step) / 90
            let x: Double = 30 + (Double(size.width) - 60) * t
            let y: Double = Double(size.height) * (0.5 + 0.25 * sin(t * 2.5 * Double.pi + 0.5))
            points.append(CGPoint(x: x, y: y))
        }
        var lengths: [CGFloat] = [0]
        for index in 1..<points.count {
            let step: CGFloat = hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y)
            lengths.append(lengths[index - 1] + step)
        }
        self.points = points
        self.lengths = lengths
    }

    var path: Path {
        var path: Path = Path()
        path.addLines(points)
        return path
    }

    /// L'endroit et la direction, à cette part du chemin.
    func place(_ part: Double) -> (point: CGPoint, angle: Double) {
        let total: CGFloat = lengths.last ?? 1
        let wanted: CGFloat = total * CGFloat(min(1, max(0, part)))
        let after: Int = max(1, min(points.count - 1, lengths.firstIndex(where: { $0 >= wanted }) ?? points.count - 1))
        let a: CGPoint = points[after - 1]
        let b: CGPoint = points[after]
        let span: CGFloat = max(0.001, lengths[after] - lengths[after - 1])
        let inside: CGFloat = (wanted - lengths[after - 1]) / span
        let point: CGPoint = CGPoint(x: a.x + (b.x - a.x) * inside, y: a.y + (b.y - a.y) * inside)
        return (point, atan2(Double(b.y - a.y), Double(b.x - a.x)))
    }

    /// À côté de la route : `side` positif d'un bord, négatif de l'autre.
    func beside(_ part: Double, side: Double) -> CGPoint {
        let at: (point: CGPoint, angle: Double) = place(part)
        return CGPoint(x: Double(at.point.x) - sin(at.angle) * side, y: Double(at.point.y) + cos(at.angle) * side)
    }
}

/// La route du permis : les bornes disent les heures, la voiture s'arrête où t'en es. Un toucher et elle klaxonne.
/// Le chiffre au-dessus dit la même chose, ce dessin est donc muet pour VoiceOver.
struct DrivingRoad: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let doneMinutes: Int
    let plannedMinutes: Int
    let goalMinutes: Int
    let isNight: Bool
    @State private var honks: Int = 0

    private static let height: CGFloat = 196
    private static let trees: [Double] = [0.10, 0.27, 0.47, 0.66, 0.86]

    var body: some View {
        let goal: Double = Double(max(1, goalMinutes))
        let done: Double = min(1, Double(doneMinutes) / goal)
        let planned: Double = min(1, Double(doneMinutes + plannedMinutes) / goal)
        GeometryReader { (proxy: GeometryProxy) in
            let curve: RoadCurve = RoadCurve(size: proxy.size)
            ZStack {
                road(curve, done: done, planned: planned)
                scenery(curve)
                PLTGrow { (growth: Double) in
                    car(curve, at: done * growth)
                        .pltAnimation(.smooth(duration: 0.9), value: done)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { honks += 1 }
        }
        .frame(height: DrivingRoad.height)
        .sensoryFeedback(.impact(flexibility: .solid, intensity: 0.9), trigger: honks)
        .accessibilityHidden(true)
    }

    private func road(_ curve: RoadCurve, done: Double, planned: Double) -> some View {
        let wide: StrokeStyle = StrokeStyle(lineWidth: 34, lineCap: .round, lineJoin: .round)
        return ZStack {
            curve.path.stroke(palette.heroOn.opacity(0.14), style: wide)
            if planned > done { curve.path.trim(from: 0, to: planned).stroke(palette.heroOn.opacity(0.12), style: wide) }
            if done > 0 { curve.path.trim(from: 0, to: done).stroke(palette.heroOn.opacity(0.22), style: wide) }
            curve.path.stroke(palette.heroOn.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [9, 10]))
            RoadFinish(color: palette.heroOn)
                .rotationEffect(.radians(curve.place(1).angle))
                .position(curve.place(1).point)
        }
    }

    private func scenery(_ curve: RoadCurve) -> some View {
        let hours: Int = goalMinutes / 60
        let stones: [Int] = hours > 5 ? Array(stride(from: 5, to: hours, by: hours > 30 ? 10 : 5)) : []
        return ZStack {
            ForEach(DrivingRoad.trees, id: \.self) { (part: Double) in
                RoadTree(size: part > 0.4 && part < 0.7 ? 20 : 15)
                    .position(curve.beside(part, side: -31))
            }
            ForEach(stones, id: \.self) { (hour: Int) in
                RoadStone(hour: hour, isPassed: doneMinutes >= hour * 60)
                    .position(curve.beside(Double(hour) / Double(hours), side: 33))
            }
        }
    }

    private func car(_ curve: RoadCurve, at part: Double) -> some View {
        ZStack {
            RoadCar(isNight: isNight)
                .modifier(RoadRide(part: part, curve: curve, turns: true, lift: 0))
            Text("Tut !")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(palette.heroOn)
                .keyframeAnimator(initialValue: 0.0, trigger: honks) { (view, shown: Double) in
                    view.opacity(shown).scaleEffect(0.5 + 0.5 * shown)
                } keyframes: { _ in
                    KeyframeTrack {
                        SpringKeyframe(1.0, duration: 0.25, spring: Spring(duration: 0.25, bounce: 0.4))
                        LinearKeyframe(1.0, duration: 0.5)
                        LinearKeyframe(0.0, duration: 0.25)
                    }
                }
                .modifier(RoadRide(part: part, curve: curve, turns: false, lift: 30))
        }
    }
}

/// Suit la route image par image : sans lui, la voiture couperait à travers champs.
private struct RoadRide: ViewModifier, Animatable {
    var part: Double
    let curve: RoadCurve
    let turns: Bool
    let lift: CGFloat

    var animatableData: Double {
        get { return part }
        set { part = newValue }
    }

    func body(content: Content) -> some View {
        let at: (point: CGPoint, angle: Double) = curve.place(part)
        return content
            .rotationEffect(.radians(turns ? at.angle : 0))
            .position(x: at.point.x, y: at.point.y - lift)
    }
}

/// Vue de dessus. La nuit, les phares sont allumés.
private struct RoadCar: View {
    let isNight: Bool

    var body: some View {
        ZStack {
            if isNight {
                RoadBeam()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 46, height: 34)
                    .offset(x: 42)
            }
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(hex: 0xE5484D))
                .frame(width: 40, height: 22)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(hex: 0x1D2733))
                .frame(width: 8, height: 17)
                .offset(x: 6)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(hex: 0x1D2733))
                .frame(width: 5, height: 15)
                .offset(x: -13)
            Capsule().fill(Color.white).frame(width: 3, height: 5).offset(x: 18, y: -7)
            Capsule().fill(Color.white).frame(width: 3, height: 5).offset(x: 18, y: 7)
        }
        .frame(width: 40, height: 22)
    }
}

private struct RoadBeam: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY - 8))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY + 8))
        path.closeSubpath()
        return path
    }
}

/// Une borne kilométrique, avec des heures dessus.
private struct RoadStone: View {
    @Environment(\.palette) private var palette
    let hour: Int
    let isPassed: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(isPassed ? Color(hex: 0xE5484D) : palette.heroOn.opacity(0.45)).frame(height: 7)
            Text(verbatim: "\(hour)")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(hex: 0x1D2733))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white)
        }
        .frame(width: 22, height: 24)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 8, style: .continuous))
    }
}

private struct RoadTree: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x2F8F5B))
            Circle().fill(Color(hex: 0x4DB47C)).frame(width: size * 0.55, height: size * 0.55).offset(x: -size * 0.12, y: -size * 0.12)
        }
        .frame(width: size, height: size)
    }
}

/// Le damier d'arrivée, en travers de la route.
private struct RoadFinish: View {
    let color: Color

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { (row: Int) in
                HStack(spacing: 0) {
                    ForEach(0..<2, id: \.self) { (column: Int) in
                        Rectangle().fill((row + column) % 2 == 0 ? color : Color.white.opacity(0.9))
                    }
                }
            }
        }
        .frame(width: 11, height: 34)
    }
}
