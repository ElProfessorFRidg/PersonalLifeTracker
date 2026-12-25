import SwiftUI

/// Une plante en pot, de la graine à la fleur. La toucher la fait balancer.
struct PLTPlant: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let species: FocusSpecies
    let seed: Int
    let growth: Double
    var isTouchable: Bool = true

    @State private var sway: Double = 0
    @State private var touches: Int = 0

    /// Largeur et hauteur du dessin, et ce que prend le pot sous la terre.
    static let box: CGSize = CGSize(width: 1.24, height: 1.68)
    private static let ground: CGFloat = 0.38

    var body: some View {
        ZStack {
            PlantCanvas(species: species, seed: seed, growth: growth)
                .rotationEffect(.degrees(sway), anchor: UnitPoint(x: 0.5, y: 1 - PLTPlant.ground / PLTPlant.box.height))
            Canvas { (context: inout GraphicsContext, size: CGSize) in PLTPlant.pot(in: context, size: size, species: species) }
        }
        .aspectRatio(PLTPlant.box.width / PLTPlant.box.height, contentMode: .fit)
        .contentShape(Rectangle())
        .allowsHitTesting(isTouchable)
        .onTapGesture { swing() }
        .sensoryFeedback(.impact(weight: .light), trigger: touches)
        .accessibilityHidden(true)
    }

    private func swing() {
        touches += 1
        if reducesMotion || reducesAnimations { return }
        withAnimation(.easeOut(duration: 0.12)) { sway = touches % 2 == 0 ? 8 : -8 } completion: {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.28)) { sway = 0 }
        }
    }

    static func frame(_ size: CGSize) -> (origin: CGPoint, unit: CGFloat) {
        let unit: CGFloat = min(size.width / box.width, size.height / box.height)
        return (CGPoint(x: size.width / 2, y: size.height / 2 + unit * (box.height / 2 - ground)), unit)
    }

    static func pot(in context: GraphicsContext, size: CGSize, species: FocusSpecies) {
        let place = frame(size)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { return CGPoint(x: place.origin.x + x * place.unit, y: place.origin.y - y * place.unit) }
        let color: Color = clay(species)
        var body: Path = Path()
        body.move(to: point(-0.2, -0.02))
        body.addLine(to: point(0.2, -0.02))
        body.addLine(to: point(0.15, -0.32))
        body.addQuadCurve(to: point(0.11, -0.35), control: point(0.145, -0.35))
        body.addLine(to: point(-0.11, -0.35))
        body.addQuadCurve(to: point(-0.15, -0.32), control: point(-0.145, -0.35))
        body.closeSubpath()
        context.fill(body, with: .color(color))
        var shade: GraphicsContext = context
        shade.clip(to: body)
        shade.fill(Path(CGRect(origin: point(-0.2, -0.06), size: CGSize(width: 0.4 * place.unit, height: 0.03 * place.unit))), with: .color(Color.black.opacity(0.18)))
        let rim: CGRect = CGRect(origin: point(-0.235, 0.03), size: CGSize(width: 0.47 * place.unit, height: 0.09 * place.unit))
        context.fill(Path(roundedRect: rim, cornerRadius: 0.03 * place.unit), with: .color(color))
    }

    private static func clay(_ species: FocusSpecies) -> Color {
        switch species {
        case .sunflower: return Color(red: 0.88, green: 0.48, blue: 0.37)
        case .tulips: return Color(red: 0.43, green: 0.51, blue: 0.95)
        case .cactus: return Color(red: 0.95, green: 0.8, blue: 0.56)
        case .lavender: return Color(red: 0.51, green: 0.7, blue: 0.6)
        case .monstera: return Color(red: 0.85, green: 0.42, blue: 0.61)
        case .cherry: return Color(red: 0.5, green: 0.72, blue: 0.75)
        }
    }
}

/// La plante seule : sa pousse s'anime.
struct PlantCanvas: View, Animatable {
    let species: FocusSpecies
    let seed: Int
    var growth: Double

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let place = PLTPlant.frame(size)
            for part in PlantArt.parts(species, seed: seed, growth: growth) { PlantCanvas.draw(part, in: context, origin: place.origin, unit: place.unit) }
        }
    }

    static func draw(_ part: PlantPart, in context: GraphicsContext, origin: CGPoint, unit: CGFloat) {
        let color: Color = tint(part.ink)
        func point(_ p: CGPoint) -> CGPoint { return CGPoint(x: origin.x + p.x * unit, y: origin.y - p.y * unit) }
        switch part.shape {
        case .line(let points, let width):
            var path: Path = Path()
            path.addLines(points.map(point))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: CGFloat(width) * unit, lineCap: .round, lineJoin: .round))
        case .disc(let radius):
            let center: CGPoint = point(part.at)
            let side: CGFloat = CGFloat(radius) * unit
            context.fill(Path(ellipseIn: CGRect(x: center.x - side, y: center.y - side, width: side * 2, height: side * 2)), with: .color(color))
        case .leaf(let angle, let length, let width, let hasVein):
            let layer: GraphicsContext = turned(context, to: point(part.at), angle: angle)
            let long: CGFloat = CGFloat(length) * unit
            layer.fill(blade(long, CGFloat(width) * unit), with: .color(color))
            if hasVein {
                var vein: Path = Path()
                vein.move(to: CGPoint(x: 0, y: -long * 0.08))
                vein.addLine(to: CGPoint(x: 0, y: -long * 0.82))
                layer.stroke(vein, with: .color(Color.white.opacity(0.25)), lineWidth: long * 0.03)
            }
        case .shine(let angle, let length, let width):
            let layer: GraphicsContext = turned(context, to: point(part.at), angle: angle)
            layer.fill(blade(CGFloat(length) * unit, CGFloat(width) * unit), with: .color(Color.white.opacity(0.28)))
        case .heart(let angle, let size):
            let layer: GraphicsContext = turned(context, to: point(part.at), angle: angle)
            let s: CGFloat = CGFloat(size) * unit
            var leaf: Path = Path()
            leaf.move(to: CGPoint(x: 0, y: s * 0.02))
            leaf.addCurve(to: CGPoint(x: 0, y: -s), control1: CGPoint(x: -s * 0.55, y: s * 0.28), control2: CGPoint(x: -s * 0.75, y: -s * 0.45))
            leaf.addCurve(to: CGPoint(x: 0, y: s * 0.02), control1: CGPoint(x: s * 0.75, y: -s * 0.45), control2: CGPoint(x: s * 0.55, y: s * 0.28))
            layer.fill(leaf, with: .color(color))
            var veins: Path = Path()
            veins.move(to: .zero)
            veins.addLine(to: CGPoint(x: 0, y: -s * 0.86))
            for t in [CGFloat(0.25), 0.48, 0.68] {
                for side in [CGFloat(-1), 1] {
                    veins.move(to: CGPoint(x: 0, y: -s * t))
                    veins.addLine(to: CGPoint(x: side * s * 0.26 * (1.2 - t), y: -s * (t + 0.17)))
                }
            }
            layer.stroke(veins, with: .color(Color.white.opacity(0.28)), lineWidth: s * 0.03)
        }
    }

    private static func turned(_ context: GraphicsContext, to center: CGPoint, angle: Double) -> GraphicsContext {
        var layer: GraphicsContext = context
        layer.translateBy(x: center.x, y: center.y)
        layer.rotate(by: .radians(angle))
        return layer
    }

    /// Une lame pointue aux deux bouts.
    private static func blade(_ length: CGFloat, _ width: CGFloat) -> Path {
        var path: Path = Path()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: 0, y: -length), control: CGPoint(x: -width * 2, y: -length * 0.5))
        path.addQuadCurve(to: .zero, control: CGPoint(x: width * 2, y: -length * 0.5))
        return path
    }

    private static func tint(_ ink: PlantPart.Ink) -> Color {
        switch ink {
        case .green: return Color(red: 0.25, green: 0.68, blue: 0.42)
        case .darkGreen: return Color(red: 0.17, green: 0.54, blue: 0.32)
        case .lightGreen: return Color(red: 0.5, green: 0.85, blue: 0.6)
        case .stem: return Color(red: 0.29, green: 0.6, blue: 0.36)
        case .sun: return Color(red: 1, green: 0.77, blue: 0.24)
        case .orange: return Color(red: 1, green: 0.62, blue: 0.11)
        case .brown: return Color(red: 0.36, green: 0.23, blue: 0.12)
        case .pink: return Color(red: 1, green: 0.48, blue: 0.66)
        case .palePink: return Color(red: 1, green: 0.7, blue: 0.8)
        case .blush: return Color(red: 1, green: 0.84, blue: 0.89)
        case .red: return Color(red: 1, green: 0.42, blue: 0.37)
        case .violet: return Color(red: 0.65, green: 0.55, blue: 0.98)
        case .paleViolet: return Color(red: 0.79, green: 0.71, blue: 1)
        case .cactus: return Color(red: 0.21, green: 0.64, blue: 0.48)
        case .darkCactus: return Color(red: 0.17, green: 0.54, blue: 0.4)
        case .bark: return Color(red: 0.54, green: 0.35, blue: 0.23)
        case .cream: return Color(red: 1, green: 0.96, blue: 0.88)
        }
    }
}
