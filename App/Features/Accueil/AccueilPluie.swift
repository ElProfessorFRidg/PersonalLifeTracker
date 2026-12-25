import SwiftUI

/// Une surprise, par-dessus toute l'app : les heures de ta semaine tombent, s'empilent en bas, puis filent sous l'écran.
/// Rien n'est lu ni dessiné tant qu'elle ne tombe pas.
struct AccueilPluie: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isFalling: Bool = false

    var body: some View {
        ZStack {
            if isFalling {
                FactsReader { (facts: AppFacts) in PluieView(facts: facts, onEnd: { isFalling = false }) }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: .pltRain)) { _ in
            if reducesMotion || reducesAnimations || isFalling { return }
            isFalling = true
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        }
    }
}

private struct PluieView: View {
    let facts: AppFacts
    let onEnd: () -> Void

    @Environment(\.palette) private var palette
    @State private var show: PluieShow?

    var body: some View {
        ZStack {
            if let show = show {
                TimelineView(.animation) { timeline in
                    Canvas { (context: inout GraphicsContext, size: CGSize) in
                        show.advance(to: timeline.date, size: size)
                        for (i, body) in show.bodies.enumerated() { draw(body, show.activities[i], context) }
                    }
                }
            }
        }
        .task {
            let calendar: Calendar = Calendar.current
            let now: Date = Date()
            let week: DateInterval = FactPeriods.week(now, calendar: calendar)
            let minutes: [(ActivityType, Int)] = [ActivityType.work, .education, .shopping].map { (a: ActivityType) -> (ActivityType, Int) in
                (a, facts.minutes(in: week, activity: a, now: now, calendar: calendar))
            }
            show = PluieShow(activities: PluieRules.pieces(minutes))
            try? await Task.sleep(for: .seconds(PluieShow.seconds))
            onEnd()
        }
    }

    private func draw(_ body: RetroBody, _ activity: ActivityType, _ context: GraphicsContext) {
        var piece: GraphicsContext = context
        piece.translateBy(x: body.position.x, y: body.position.y)
        piece.rotate(by: .radians(body.angle))
        let r: Double = body.size
        let shape: Path
        switch body.shape {
        case .disc: shape = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        case .square: shape = Path(roundedRect: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), cornerRadius: r * 0.3)
        case .triangle:
            shape = Path { (p: inout Path) in
                p.addLines(body.shape.corners.map { CGPoint(x: $0.x * r, y: $0.y * r) })
                p.closeSubpath()
            }
        }
        let color: Color = activity.tone.chart(palette)
        piece.fill(shape, with: .color(color))
        // Arrondit les pointes du triangle.
        piece.stroke(shape, with: .color(color), style: StrokeStyle(lineWidth: r * 0.2, lineJoin: .round))
        for side in [-1.0, 1.0] {
            piece.fill(Path(ellipseIn: CGRect(x: side * r * 0.3 - r * 0.13, y: -r * 0.12, width: r * 0.26, height: r * 0.34)), with: .color(palette.background))
        }
    }
}

/// Ce qui tombe. Pur.
enum PluieRules {
    static let limit: Int = 32

    /// Une pièce par heure, dans la proportion de ta semaine. Semaine vide : un peu de tout.
    static func pieces(_ minutes: [(ActivityType, Int)]) -> [ActivityType] {
        let total: Int = minutes.reduce(0) { $0 + max(0, $1.1) }
        if total < 60 { return (0..<12).map { [ActivityType.work, .education, .shopping][$0 % 3] } }
        let unit: Double = max(60, Double(total) / Double(limit))
        let list: [ActivityType] = minutes.flatMap { (item: (ActivityType, Int)) -> [ActivityType] in
            Array(repeating: item.0, count: item.1 <= 0 ? 0 : max(1, Int((Double(item.1) / unit).rounded(.down))))
        }
        // Mélangées toujours pareil : pas une couleur puis l'autre.
        return list.enumerated().sorted { ($0.offset * 7919) % 101 < ($1.offset * 7919) % 101 }.map { $0.element }
    }
}

/// La chute en cours, avancée image par image.
final class PluieShow {
    static let seconds: Double = 6.5
    private static let floorOpens: Double = 5

    let activities: [ActivityType]
    private var world: RetroWorld?
    private var start: Date?
    private var last: Date?

    init(activities: [ActivityType]) { self.activities = activities }

    var bodies: [RetroBody] { return world?.bodies ?? [] }

    func advance(to date: Date, size: CGSize) {
        guard size.width > 40 else { return }
        if world == nil { world = fill(size) }
        let from: Date = start ?? date
        start = from
        let dt: Double = min(1.0 / 30, date.timeIntervalSince(last ?? date))
        last = date
        guard let world = world, dt > 0 else { return }
        // Le sol s'ouvre : tout file sous l'écran.
        if date.timeIntervalSince(from) > PluieShow.floorOpens && world.planes.count > 2 { world.planes.removeFirst() }
        world.step(dt)
    }

    private func fill(_ size: CGSize) -> RetroWorld {
        let width: Double = Double(size.width)
        let bodies: [RetroBody] = activities.enumerated().map { (i: Int, activity: ActivityType) -> RetroBody in
            let seed: Double = Double(i) * 0.6180339
            let r: Double = 15 + 7 * (seed * 3.7).truncatingRemainder(dividingBy: 1)
            var body: RetroBody = RetroBody(shape: RetroShape.of(activity),
                                            position: SIMD2(r + (width - 2 * r) * seed.truncatingRemainder(dividingBy: 1), -40 - Double(i) * 34),
                                            angle: seed * 6, size: r)
            body.spin = (seed.truncatingRemainder(dividingBy: 1) - 0.5) * 8
            return body
        }
        return RetroWorld(bodies: bodies, planes: [RetroPlane(normal: SIMD2(0, -1), offset: -(Double(size.height) - 90)),
                                                   RetroPlane(normal: SIMD2(1, 0), offset: 0),
                                                   RetroPlane(normal: SIMD2(-1, 0), offset: -width)])
    }
}
