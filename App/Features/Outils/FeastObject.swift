import SwiftUI

/// Un objet par fête : sapin, œuf, muguet, feu d'artifice… Il se déploie à l'ouverture, et recommence quand on le touche.
struct FeastObject: View {
    let kind: FeastKind
    var side: CGFloat = 132
    @State private var taps: Int = 0

    var body: some View {
        Button { taps += 1 } label: {
            PLTGrow { (growth: Double) in FeastDrawing(kind: kind, growth: growth) }
                // Une identité neuve : le dessin repart de zéro.
                .id(taps)
                .frame(width: side, height: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHidden(true)
    }
}

/// Dessiné sur un carré de 120. `growth` va de 0 (replié) à 1 (déployé).
private struct FeastDrawing: View, Animatable {
    let kind: FeastKind
    var growth: Double

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let scale: CGFloat = min(size.width, size.height) / 120
            context.scaleBy(x: scale, y: scale)
            let pen: FeastPen = FeastPen(context: context)
            let g: Double = min(1.1, max(0, growth))
            switch kind {
            case .newYear: FeastDrawing.newYear(pen, g)
            case .easter: FeastDrawing.easter(pen, g)
            case .mayDay: FeastDrawing.mayDay(pen, g)
            case .cornflower: FeastDrawing.cornflower(pen, g)
            case .bridge: FeastDrawing.bridge(pen, g)
            case .kite: FeastDrawing.kite(pen, g)
            case .fireworks: FeastDrawing.fireworks(pen, g)
            case .parasol: FeastDrawing.parasol(pen, g)
            case .chrysanthemum: FeastDrawing.chrysanthemum(pen, g)
            case .tree: FeastDrawing.tree(pen, g)
            case .heart: FeastDrawing.heart(pen, g)
            case .pumpkin: FeastDrawing.pumpkin(pen, g)
            case .bouquet: FeastDrawing.bouquet(pen, g)
            }
        }
    }

    /// La part de `growth` entre deux moments, de 0 à 1.
    private static func late(_ g: Double, _ from: Double, _ to: Double) -> Double {
        return min(1, max(0, (g - from) / (to - from)))
    }

    // MARK: Jour de l'an

    private static let confetti: [(angle: Double, far: Double, color: UInt32)] = [
        (-86, 58, 0xFF6B8A), (-74, 40, 0x4CC9F0), (-70, 64, 0xFFC93C), (-60, 50, 0x7BE495), (-55, 30, 0xB388FF), (-50, 68, 0x4CC9F0), (-44, 44, 0xFF6B8A),
        (-37, 60, 0xB388FF), (-30, 34, 0xFFC93C), (-25, 54, 0x7BE495), (-16, 42, 0xFF6B8A), (-10, 62, 0xFFC93C), (-2, 50, 0x4CC9F0), (-80, 26, 0x7BE495), (-6, 28, 0xB388FF)
    ]

    private static func newYear(_ pen: FeastPen, _ g: Double) {
        for (index, one) in confetti.enumerated() {
            let radians: Double = one.angle * Double.pi / 180
            let x: Double = 50 + cos(radians) * one.far * g
            let y: Double = 68 + sin(radians) * one.far * g
            pen.at(x, y, turn: Double(index * 47) * g, scale: min(1, g * 1.6)) { (small: FeastPen) in
                if index % 3 == 0 { small.dot(0, 0, 3.6, one.color) } else { small.bar(-5, -2.2, 10, 4.4, 1.5, one.color) }
            }
        }
        pen.at(38, 80, turn: 45) { (cone: FeastPen) in
            cone.fill("M -17 -22 L 17 -22 L 2 32 Q 0 35 -2 32 Z", 0xFFB92E)
            cone.fill("M -13.2 -8.5 L 13.2 -8.5 L 9.7 4 L -9.7 4 Z", 0xFF6B8A)
            cone.fill("M -6.7 14.5 L 6.7 14.5 L 4 24.5 L -4 24.5 Z", 0xFF6B8A)
            cone.oval(0, -22, 17, 5.5, 0xC97F14)
        }
    }

    // MARK: Pâques

    private static func easter(_ pen: FeastPen, _ g: Double) {
        let shell: String = "M 0 -46 C 22 -46 35 -14 35 8 C 35 29 20 42 0 42 C -20 42 -35 29 -35 8 C -35 -14 -22 -46 0 -46 Z"
        pen.at(60, 64, turn: -14 * (1 - g)) { (egg: FeastPen) in
            egg.fill(shell, 0xF7D9A8)
            let paint: FeastPen = egg.clipped(shell)
            paint.fill("M -40 -2 L -30 -12 L -20 -2 L -10 -12 L 0 -2 L 10 -12 L 20 -2 L 30 -12 L 40 -2 L 40 12 L 30 2 L 20 12 L 10 2 L 0 12 L -10 2 L -20 12 L -30 2 L -40 12 Z", 0xFF7A90)
            paint.bar(-40, 20, 80, 8, 0, 0x5BB8E8)
            for x in [-14.0, 0, 14] { paint.dot(x, -26, 3.6, 0x5BB8E8) }
            paint.oval(-14, -20, 6, 15, 0xFFFFFF, 0.35)
        }
        for tuft in 0..<6 {
            let x: Double = 14 + Double(tuft) * 18.4
            for lean in [-9.0, 0, 9] {
                let height: Double = lean == 0 ? 25 : 18
                let bend: Double = x + lean * 0.3
                let middle: Double = 114 - 12 * g
                let top: Double = 114 - height * g
                pen.line("M \(x) 114 Q \(bend) \(middle) \(x + lean) \(top)", lean == 0 ? 0x66C274 : 0x49A95B, 4)
            }
        }
    }

    // MARK: 1er mai

    private static let bells: [(x: Double, y: Double, side: Double)] = [(62, 72, -1), (63, 58, 1), (66, 45, -1), (70, 33, 1), (77, 22, -1)]

    private static func mayDay(_ pen: FeastPen, _ g: Double) {
        let bell: String = "M -8 8 C -9 -2 -6 -7 0 -7 C 6 -7 9 -2 8 8 Q 6 11 4 8 Q 2 11 0 8 Q -2 11 -4 8 Q -6 11 -8 8 Z"
        pen.fill("M 58 114 C 18 96 14 50 30 18 C 50 46 62 82 58 114 Z", 0x3E9B52)
        pen.fill("M 62 114 C 104 100 112 62 100 30 C 76 54 60 82 62 114 Z", 0x58B868)
        pen.line("M 30 24 Q 46 66 57 110", 0x2F7E41, 1.6, 0.6)
        pen.line("M 99 36 Q 78 70 63 110", 0x3F9850, 1.6, 0.6)
        pen.line("M 60 112 C 58 74 62 40 82 16", 0x7FCB86, 3)
        for (index, one) in bells.enumerated() {
            let from: Double = Double(index) * 0.12
            let open: Double = late(g, from, 0.5 + from)
            pen.at(one.x + one.side * 11 * open, one.y + 2, scale: open * (1.05 - Double(index) * 0.09)) { (small: FeastPen) in
                small.line("M \(-one.side * 11) -2 Q \(-one.side * 4) -8 0 -6", 0x7FCB86, 2)
                small.fill(bell, 0xFFFFFF)
                small.line(bell, 0xC9D8CC, 1)
            }
        }
    }

    // MARK: 8 mai et 11 novembre

    private static func cornflower(_ pen: FeastPen, _ g: Double) {
        pen.line("M 60 56 C 60 80 56 96 58 116", 0x4B9A58, 4)
        pen.fill("M 58 98 C 42 96 34 84 32 72 C 46 74 56 84 58 98 Z", 0x5DB06A)
        pen.fill("M 59 90 C 74 88 82 78 84 68 C 70 70 61 78 59 90 Z", 0x4B9A58)
        for index in 0..<10 {
            pen.at(60, 46, turn: Double(index) * 36, scale: 0.35 + 0.65 * g) { (petal: FeastPen) in
                petal.fill("M 0 -6 L -9 -32 L -4 -28 L 0 -36 L 4 -28 L 9 -32 Z", index.isMultiple(of: 2) ? 0x5B8CF5 : 0x3F6FE0)
            }
        }
        for index in 0..<8 {
            pen.at(60, 46, turn: Double(index) * 45 + 12, scale: 0.5 + 0.5 * g) { (heart: FeastPen) in heart.line("M 0 -3 L 0 -13", 0x22399E, 3) }
        }
        pen.dot(60, 46, 6.5, 0x1C2F86)
    }

    // MARK: Ascension

    private static func bridge(_ pen: FeastPen, _ g: Double) {
        pen.dot(86, 24 + 26 * (1 - g), 13, 0xFFC93C)
        pen.fill("M 4 58 Q 60 26 116 58 L 116 98 L 98 98 C 98 84.7 89.5 74 79 74 C 68.5 74 60 84.7 60 98 C 60 84.7 51.5 74 41 74 C 30.5 74 22 84.7 22 98 L 4 98 Z", 0xC8A27A)
        pen.line("M 4 58 Q 60 26 116 58", 0x8E6B48, 6)
        pen.line("M 60 54 L 60 70 M 30 58 L 30 68 M 90 58 L 90 68 M 42 64 L 52 64 M 68 64 L 78 64", 0xA98359, 2)
        pen.line("M 22 98 C 22 84.7 30.5 74 41 74 C 51.5 74 60 84.7 60 98 C 60 84.7 68.5 74 79 74 C 89.5 74 98 84.7 98 98", 0x8E6B48, 3)
        for (y, color) in [(104.0, 0x4CB4E7 as UInt32), (113.0, 0x7CCDF3 as UInt32)] {
            var wave: String = "M 4 \(y)"
            for step in 0..<7 {
                let x: Double = 4 + Double(step) * 16
                wave += " Q \(x + 4) \(y - 4) \(x + 8) \(y) Q \(x + 12) \(y + 4) \(x + 16) \(y)"
            }
            pen.line(wave, color, 4.5)
        }
    }

    // MARK: Pentecôte

    private static let bows: [(x: Double, y: Double, turn: Double, color: UInt32)] = [(53, 87, 30, 0xFF6B6B), (52, 99, -20, 0xFFC93C), (33, 106, 10, 0x4CB4E7)]

    private static func kite(_ pen: FeastPen, _ g: Double) {
        pen.line("M 60 79 C 40 84 70 98 44 102 S 24 112 14 114", 0x9AA3B5, 2)
        for one in bows {
            pen.at(one.x, one.y, turn: one.turn + 40 * (1 - g), scale: g) { (bow: FeastPen) in bow.fill("M 0 0 L -9 -5 L -9 5 Z M 0 0 L 9 -5 L 9 5 Z", one.color) }
        }
        // La toile tourne autour du nœud de la ficelle.
        pen.at(60, 79, turn: 14 - 34 * (1 - g)) { (sail: FeastPen) in
            sail.fill("M 0 -76 L 26 -44 L 0 0 L -26 -44 Z", 0xFF6B6B)
            sail.fill("M 0 -76 L 26 -44 L 0 -44 Z", 0xFFC93C)
            sail.fill("M -26 -44 L 0 -44 L 0 0 Z", 0x4CB4E7)
            sail.line("M 0 -76 L 0 0 M -26 -44 L 26 -44", 0xFFFFFF, 2, 0.8)
        }
    }

    // MARK: 14 juillet

    private static let bursts: [(x: Double, y: Double, reach: Double, color: UInt32, from: Double)] = [(40, 46, 30, 0x4C7DFF, 0), (86, 32, 21, 0xFF5A5F, 0.18), (80, 84, 25, 0xFFC93C, 0.34)]

    private static func fireworks(_ pen: FeastPen, _ g: Double) {
        pen.line("M 42 116 Q 44 98 41 84", 0x4C7DFF, 2, 0.4)
        for burst in bursts {
            let open: Double = late(g, burst.from, burst.from + 0.66)
            guard open > 0 else { continue }
            let reach: Double = burst.reach * open
            for index in 0..<12 {
                pen.at(burst.x, burst.y, turn: Double(index) * 30) { (ray: FeastPen) in
                    ray.line("M 0 \(-reach * 0.38) L 0 \(-reach * 0.86)", burst.color, 3.4)
                    ray.dot(0, -reach * 1.12, 2.4 * open, burst.color)
                }
            }
        }
    }

    // MARK: 15 août

    private static func parasol(_ pen: FeastPen, _ g: Double) {
        let edges: [Double] = [-46, -28, -9.5, 9.5, 28, 46]
        pen.fill("M 6 106 Q 60 88 114 106 L 114 114 Q 60 116 6 114 Z", 0xF2CF8D)
        pen.at(60, 104, turn: 12) { (pole: FeastPen) in
            pole.line("M 0 0 L 0 -84", 0xAEB6C4, 4.5)
            pole.at(0, -84, scale: 1, stretch: 0.25 + 0.75 * g) { (cloth: FeastPen) in
                for index in 0..<5 {
                    let left: Double = edges[index]
                    let right: Double = edges[index + 1]
                    cloth.fill("M 0 -8 Q \(left) -2 \(left) 36 Q \((left + right) / 2) 27 \(right) 36 Q \(right) -2 0 -8 Z", index.isMultiple(of: 2) ? 0xFF6B6B : 0xFFFFFF)
                }
            }
            pole.dot(0, -93, 3.5, 0xFFC93C)
        }
        // Le ballon roule jusqu'à sa place.
        pen.at(96 - 40 * (1 - g), 102, turn: -250 * (1 - g)) { (ball: FeastPen) in
            ball.dot(0, 0, 9, 0x4CB4E7)
            ball.fill("M 0 -9 Q 6 0 0 9 Q -6 0 0 -9 Z", 0xFFFFFF)
        }
    }

    // MARK: Toussaint

    private static let blooms: [(x: Double, y: Double, size: Double, from: Double, color: UInt32)] = [
        (38, 58, 0.8, 0, 0xF2A93B), (82, 58, 0.8, 0.1, 0xF2A93B), (60, 66, 0.75, 0.05, 0xE98BB4),
        (46, 36, 0.85, 0.2, 0xE98BB4), (76, 36, 0.85, 0.25, 0xFFD166), (60, 50, 0.95, 0.3, 0xFFF6E0)
    ]

    private static func chrysanthemum(_ pen: FeastPen, _ g: Double) {
        pen.fill("M 34 80 L 86 80 L 79 112 Q 78 116 74 116 L 46 116 Q 42 116 41 112 Z", 0xC8693D)
        pen.bar(30, 74, 60, 12, 4, 0xDD7E4F)
        for bloom in blooms {
            let open: Double = 0.3 + 0.7 * late(g, bloom.from, bloom.from + 0.7)
            pen.at(bloom.x, bloom.y, scale: bloom.size * open) { (flower: FeastPen) in
                for index in 0..<14 { flower.at(0, 0, turn: Double(index) * 360 / 14) { (petal: FeastPen) in petal.oval(0, -13, 3.6, 9, bloom.color) } }
                for index in 0..<10 { flower.at(0, 0, turn: Double(index) * 36 + 10) { (petal: FeastPen) in petal.oval(0, -7, 2.8, 6, bloom.color) } }
                flower.dot(0, 0, 5, 0xD98E1F)
            }
        }
    }

    // MARK: Noël

    private static let baubles: [(x: Double, y: Double, color: UInt32)] = [
        (48, 46, 0xFF5A5F), (68, 40, 0xFFC93C), (42, 70, 0x4CB4E7), (60, 66, 0xFFC93C), (77, 71, 0xFF5A5F),
        (34, 96, 0xFFC93C), (52, 92, 0xFF5A5F), (70, 95, 0x4CB4E7), (87, 97, 0xFFC93C)
    ]

    private static func tree(_ pen: FeastPen, _ g: Double) {
        pen.bar(53, 98, 14, 16, 3, 0x8A5A34)
        pen.fill("M 60 54 L 98 102 Q 60 110 22 102 Z", 0x2F8F52)
        pen.fill("M 60 34 L 90 76 Q 60 84 30 76 Z", 0x38A35F)
        pen.fill("M 60 14 L 81 50 Q 60 57 39 50 Z", 0x45B76E)
        for (index, one) in baubles.enumerated() {
            let from: Double = Double(index) * 0.06
            let open: Double = late(g, from, 0.4 + from)
            pen.dot(one.x, one.y, 8 * open, one.color, 0.25)
            pen.dot(one.x, one.y, 4.4 * open, one.color)
        }
        pen.at(60, 14, turn: -72 * (1 - g), scale: 0.4 + 0.6 * g) { (star: FeastPen) in
            star.fill("M 0 -12 L 3.06 -4.21 L 11.41 -3.71 L 4.95 1.61 L 7.05 9.71 L 0 5.2 L -7.05 9.71 L -4.95 1.61 L -11.41 -3.71 L -3.06 -4.21 Z", 0xFFD23F)
        }
    }

    // MARK: Saint-Valentin

    private static let hearts: [(x: Double, y: Double, size: Double, from: Double, color: UInt32)] = [(20, 22, 0.32, 0, 0xFF8FA8), (102, 22, 0.25, 0.25, 0xFFB3C2), (108, 58, 0.17, 0.45, 0xFF8FA8)]

    private static func heart(_ pen: FeastPen, _ g: Double) {
        let shape: String = "M 0 40 C -20 24 -46 6 -46 -16 C -46 -32 -34 -42 -21 -42 C -11 -42 -4 -36 0 -28 C 4 -36 11 -42 21 -42 C 34 -42 46 -32 46 -16 C 46 6 20 24 0 40 Z"
        pen.at(60, 72, scale: 0.68 + 0.26 * g) { (big: FeastPen) in
            big.fill(shape, 0xF0466B)
            big.line("M -33 -18 C -33 -26 -28 -31 -21 -31", 0xFFFFFF, 5, 0.55)
        }
        // Les petits montent l'un après l'autre.
        for one in hearts {
            let open: Double = late(g, one.from, one.from + 0.55)
            pen.at(one.x, one.y + 16 * (1 - open), scale: one.size * open) { (small: FeastPen) in small.fill(shape, one.color) }
        }
    }

    // MARK: Halloween

    /// La bougie s'allume dedans.
    private static func pumpkin(_ pen: FeastPen, _ g: Double) {
        pen.fill("M 56 40 C 56 24 60 16 70 12 L 75 20 C 68 23 66 28 66 40 Z", 0x5E8C3A)
        pen.oval(34, 72, 24, 33, 0xE8761E)
        pen.oval(86, 72, 24, 33, 0xE8761E)
        pen.oval(46, 71, 23, 36, 0xF58A2B)
        pen.oval(74, 71, 23, 36, 0xF58A2B)
        pen.oval(60, 71, 17, 37, 0xFF9F43)
        let face: String = "M 34 66 L 44 50 L 54 66 Z M 66 66 L 76 50 L 86 66 Z M 56 76 L 60 69 L 64 76 Z M 28 82 L 38 86 L 42 81 L 50 88 L 60 84 L 70 88 L 78 81 L 82 86 L 92 82 C 86 98 74 102 60 102 C 46 102 34 98 28 82 Z"
        pen.fill(face, 0x4A2208)
        pen.fill(face, 0xFFD84D, min(1, g))
    }

    // MARK: Fête des mères et des pères

    private static let tulips: [(x: Double, y: Double, lean: Double, from: Double, dark: UInt32, light: UInt32)] = [
        (35, 42, -24, 0, 0xF26D8D, 0xFF92AB), (85, 42, 24, 0.15, 0xF2A93B, 0xFFC55C), (60, 30, 0, 0.3, 0xE5484D, 0xFF7074)
    ]

    private static func bouquet(_ pen: FeastPen, _ g: Double) {
        pen.line("M 60 84 C 58 66 58 52 60 34 M 58 84 C 52 68 44 58 36 46 M 62 84 C 68 68 76 58 84 46", 0x4B9A58, 3.5)
        pen.fill("M 44 70 C 30 70 22 64 18 56 C 32 54 42 60 44 70 Z M 76 70 C 90 70 98 64 102 56 C 88 54 78 60 76 70 Z", 0x5DB06A)
        for one in tulips {
            pen.at(one.x, one.y, turn: one.lean, scale: 0.5 + 0.55 * late(g, one.from, one.from + 0.7)) { (tulip: FeastPen) in
                tulip.fill("M -15 -12 C -17 6 -9 14 0 14 C 9 14 17 6 15 -12 L 7 -3 L 0 -17 L -7 -3 Z", one.dark)
                tulip.fill("M 0 -17 L 7 -3 C 7 6 4 12 0 14 C -4 12 -7 6 -7 -3 Z", one.light)
            }
        }
        pen.fill("M 32 66 L 88 66 L 68 114 Q 60 118 52 114 Z", 0xF3E3C8)
        pen.fill("M 32 66 L 60 74 L 52 114 Z", 0xE3CDA6)
        pen.at(60, 92) { (bow: FeastPen) in
            bow.fill("M 0 0 L -15 -8 L -15 8 Z M 0 0 L 15 -8 L 15 8 Z", 0x4C7DFF)
            bow.dot(0, 0, 4.5, 0x2F5BD8)
        }
    }
}

/// Un crayon posé dans un repère : il avance, tourne, et dessine des tracés écrits « M x y L x y Q … C … Z ».
struct FeastPen {
    let context: GraphicsContext

    func at(_ x: Double, _ y: Double, turn: Double = 0, scale: Double = 1, stretch: Double = 1, draw: (FeastPen) -> Void) {
        // À zéro il n'y a rien à voir, et le repère n'a plus d'inverse.
        guard scale > 0.01, stretch > 0.01 else { return }
        var moved: GraphicsContext = context
        moved.translateBy(x: x, y: y)
        moved.rotate(by: .degrees(turn))
        moved.scaleBy(x: scale * stretch, y: scale)
        draw(FeastPen(context: moved))
    }

    func clipped(_ path: String) -> FeastPen {
        var cut: GraphicsContext = context
        cut.clip(to: FeastPen.path(path))
        return FeastPen(context: cut)
    }

    func fill(_ path: String, _ color: UInt32, _ opacity: Double = 1) {
        context.fill(FeastPen.path(path), with: .color(Color(hex: color).opacity(opacity)))
    }

    func line(_ path: String, _ color: UInt32, _ width: CGFloat, _ opacity: Double = 1) {
        context.stroke(FeastPen.path(path), with: .color(Color(hex: color).opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    func oval(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: UInt32, _ opacity: Double = 1) {
        guard width > 0, height > 0 else { return }
        context.fill(Path(ellipseIn: CGRect(x: x - width, y: y - height, width: width * 2, height: height * 2)), with: .color(Color(hex: color).opacity(opacity)))
    }

    func dot(_ x: Double, _ y: Double, _ radius: Double, _ color: UInt32, _ opacity: Double = 1) {
        oval(x, y, radius, radius, color, opacity)
    }

    func bar(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: CGFloat, _ color: UInt32) {
        context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius), with: .color(Color(hex: color)))
    }

    /// Un anneau, ou un morceau d'anneau : 0 à droite, 90 en bas.
    func ring(_ x: Double, _ y: Double, _ radius: Double, _ width: CGFloat, _ color: UInt32, from: Double = 0, to: Double = 360) {
        var arc: Path = Path()
        arc.addArc(center: CGPoint(x: x, y: y), radius: CGFloat(radius), startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        context.stroke(arc, with: .color(Color(hex: color)), lineWidth: width)
    }

    /// Lit un tracé en coordonnées absolues. `S` reprend la tangente de la courbe d'avant.
    static func path(_ text: String) -> Path {
        var path: Path = Path()
        var last: CGPoint = .zero
        var handle: CGPoint = .zero
        var command: Substring = "M"
        var numbers: [Double] = []

        func point(_ index: Int) -> CGPoint { return CGPoint(x: numbers[index], y: numbers[index + 1]) }

        for part in text.split(separator: " ") {
            guard let number = Double(part) else {
                command = part
                numbers = []
                if part == "Z" { path.closeSubpath() }
                continue
            }
            numbers.append(number)
            switch (command, numbers.count) {
            case ("M", 2):
                last = point(0)
                path.move(to: last)
            case ("L", 2):
                last = point(0)
                path.addLine(to: last)
            case ("Q", 4):
                last = point(2)
                path.addQuadCurve(to: last, control: point(0))
            case ("C", 6):
                handle = point(2)
                last = point(4)
                path.addCurve(to: last, control1: point(0), control2: handle)
            case ("S", 4):
                let mirror: CGPoint = CGPoint(x: 2 * last.x - handle.x, y: 2 * last.y - handle.y)
                handle = point(0)
                last = point(2)
                path.addCurve(to: last, control1: mirror, control2: handle)
            default:
                continue
            }
            numbers = []
        }
        return path
    }
}
