import SwiftUI

/// Un dessin pour ce qui arrive : train supprimé, neige, fièvre, mariage, naissance, deuil. Il s'anime à l'arrivée, et recommence quand on le touche.
struct LifeObject: View {
    let scene: LifeScene
    var side: CGFloat = 132
    @State private var taps: Int = 0

    var body: some View {
        Button { taps += 1 } label: {
            PLTGrow { (growth: Double) in LifeDrawing(scene: scene, growth: growth) }
                .id(taps)
                .frame(width: side, height: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHidden(true)
    }
}

/// Dessiné sur un carré de 120, comme les fêtes.
private struct LifeDrawing: View, Animatable {
    let scene: LifeScene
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
            switch scene {
            case .train: LifeDrawing.train(pen, g)
            case .snow: LifeDrawing.snow(pen, g)
            case .fever: LifeDrawing.fever(pen, g)
            case .rings: LifeDrawing.rings(pen, g)
            case .candle: LifeDrawing.candle(pen, g)
            case .pram: LifeDrawing.pram(pen, g)
            }
        }
    }

    private static func late(_ g: Double, _ from: Double, _ to: Double) -> Double {
        return min(1, max(0, (g - from) / (to - from)))
    }

    private static func train(_ pen: FeastPen, _ g: Double) {
        pen.line("M 6 104 L 114 104 M 18 104 L 13 112 M 38 104 L 33 112 M 58 104 L 53 112 M 78 104 L 73 112 M 98 104 L 93 112", 0x7A8399, 4)
        pen.at(-34 * (1 - g), 0) { (train: FeastPen) in
            train.fill("M 14 36 C 14 30 18 26 24 26 L 66 26 C 86 26 100 48 104 74 C 106 86 100 92 92 92 L 14 92 Z", 0x3D7BF2)
            train.fill("M 14 74 L 104 74 C 106 86 100 92 92 92 L 14 92 Z", 0x2C5BC4)
            train.fill("M 72 36 C 84 40 92 52 95 64 L 72 64 Z", 0xBFE3FF)
            train.fill("M 22 40 L 38 40 L 38 62 L 22 62 Z M 46 40 L 62 40 L 62 62 L 46 62 Z", 0xBFE3FF)
            train.dot(97, 80, 3.5, 0xFFE066)
            for x in [30.0, 50, 80] {
                train.dot(x, 96, 8, 0x3A4560)
                train.dot(x, 96, 3.2, 0xAAB4C8)
            }
        }
        pen.at(98, 28, scale: late(g, 0.5, 1)) { (stop: FeastPen) in
            stop.dot(0, 0, 17, 0xF04D4D)
            stop.line("M -7 -7 L 7 7 M 7 -7 L -7 7", 0xFFFFFF, 5)
        }
    }

    private static let flakes: [(x: Double, y: Double, from: Double, size: Double)] = [(30, 84, 0, 1), (60, 92, 0.15, 1.25), (90, 84, 0.3, 1), (44, 108, 0.45, 0.75), (77, 109, 0.55, 0.8)]

    private static func snow(_ pen: FeastPen, _ g: Double) {
        for one in flakes {
            let k: Double = late(g, one.from, one.from + 0.45)
            pen.at(one.x, 60 + (one.y - 60) * k, turn: 90 * k, scale: one.size * k) { (flake: FeastPen) in
                flake.line("M 0 -8 L 0 8 M -7 -4 L 7 4 M -7 4 L 7 -4", 0x6FBDF7, 2.6)
            }
        }
        pen.oval(40, 50, 24, 22, 0xB4C4DE)
        pen.oval(82, 52, 22, 19, 0xB4C4DE)
        pen.oval(62, 38, 27, 26, 0xCFDBEE)
        pen.fill("M 26 54 L 96 54 L 96 60 C 96 68 90 71 84 71 L 36 71 C 26 71 20 66 20 58 Z", 0xB4C4DE)
        pen.oval(62, 46, 26, 22, 0xCFDBEE)
    }

    private static func fever(_ pen: FeastPen, _ g: Double) {
        pen.at(60, 60, turn: 24) { (tube: FeastPen) in
            let glass: String = "M -13 -44 C -13 -62 13 -62 13 -44 L 13 20 C 32 34 22 62 0 62 C -22 62 -32 34 -13 20 Z"
            tube.fill(glass, 0xE6ECF5)
            tube.line(glass, 0xB4C0D4, 2.4)
            let top: Double = 22 - 52 * g
            tube.line("M 0 38 L 0 \(top)", 0xF04D4D, 9)
            tube.dot(0, 40, 15, 0xF04D4D)
            tube.dot(-5, 35, 4, 0xFFFFFF, 0.55)
            tube.line("M 12 -34 L 6 -34 M 12 -20 L 6 -20 M 12 -6 L 6 -6 M 12 8 L 6 8", 0x8C98AE, 2.4)
        }
        pen.at(94, 36, scale: late(g, 0.6, 1)) { (drop: FeastPen) in
            drop.fill("M 0 -11 C 7 -2 9 2 9 6 C 9 12 5 15 0 15 C -5 15 -9 12 -9 6 C -9 2 -7 -2 0 -11 Z", 0x5BB8F0)
        }
    }

    private static func rings(_ pen: FeastPen, _ g: Double) {
        let gap: Double = 20 * max(0, 1 - g)
        let left: Double = 42 - gap
        let right: Double = 78 + gap
        pen.ring(left, 72, 27, 9, 0xF2B632)
        pen.ring(left, 72, 28.5, 2.4, 0xFFE9A8, from: 190, to: 290)
        pen.ring(right, 72, 27, 9, 0xC5CDDC)
        pen.ring(right, 72, 28.5, 2.4, 0xF4F7FC, from: 190, to: 290)
        // L'or repasse devant en haut : les deux sont enlacées.
        if g > 0.9 { pen.ring(left, 72, 27, 9, 0xF2B632, from: -70, to: -10) }
        pen.at(left, 34, scale: late(g, 0.5, 1)) { (stone: FeastPen) in
            stone.fill("M -13 -8 L -7 -16 L 7 -16 L 13 -8 L 0 8 Z", 0x6FD0F5)
            stone.fill("M -5 -8 L 0 -16 L 5 -8 L 0 8 Z", 0xC4EFFF)
        }
    }

    private static func candle(_ pen: FeastPen, _ g: Double) {
        pen.oval(60, 108, 34, 6, 0x8A6A4A)
        pen.fill("M 44 58 L 76 58 L 76 106 L 44 106 Z", 0xF0E3CB)
        pen.fill("M 64 58 L 76 58 L 76 106 L 64 106 Z", 0xDDCBAA)
        pen.oval(60, 58, 16, 5, 0xFFF8EA)
        pen.dot(60, 36, 30 * g, 0xFFC24B, 0.16)
        pen.line("M 60 58 L 60 50", 0x4A3B2A, 2.6)
        pen.at(60, 52, scale: 0.2 + 0.8 * g) { (flame: FeastPen) in
            flame.fill("M 0 -34 C 9 -20 12 -12 12 -7 C 12 1 6 4 0 4 C -6 4 -12 1 -12 -7 C -12 -12 -9 -20 0 -34 Z", 0xFFA63D)
            flame.fill("M 0 -20 C 5 -12 6 -8 6 -5 C 6 0 3 2 0 2 C -3 2 -6 0 -6 -5 C -6 -8 -5 -12 0 -20 Z", 0xFFE58A)
        }
    }

    private static func pram(_ pen: FeastPen, _ g: Double) {
        pen.at(60, 54, turn: -14 * (1 - g), scale: 1.2) { (pram: FeastPen) in
            pram.dot(8, -3, 11, 0xFFD9B8)
            pram.dot(4.5, -3, 1.6, 0x3A2A1E)
            pram.dot(11.5, -3, 1.6, 0x3A2A1E)
            pram.line("M 5 1.5 Q 8.5 4.5 12 1.5", 0x3A2A1E, 1.6)
            pram.line("M 30 6 L 40 -12", 0x3E98CE, 5)
            pram.line("M -14 34 L -18 42 M 14 34 L 18 42", 0x7D8AA3, 4)
            for x in [-18.0, 18] {
                pram.dot(x, 45, 7, 0x3A4560)
                pram.dot(x, 45, 2.6, 0xAAB4C8)
            }
            pram.fill("M -30 6 L 30 6 C 30 26 18 36 0 36 C -18 36 -30 26 -30 6 Z", 0x5BB8E8)
            pram.fill("M -30 6 L 0 6 L 0 -24 C -18 -24 -30 -10 -30 6 Z", 0x3E98CE)
            pram.fill("M -30 6 L 30 6 L 30 12 L -30 12 Z", 0xBFE6FA)
        }
    }
}
