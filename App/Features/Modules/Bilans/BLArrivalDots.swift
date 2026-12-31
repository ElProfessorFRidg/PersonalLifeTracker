import SwiftUI

/// Chaque point est une arrivée : à gauche en avance, à droite en retard. Le trait : l'heure prévue.
struct BLArrivalDots: View {
    @Environment(\.palette) private var palette
    let deltas: [Int]
    let tone: PLTTone

    /// Au-delà, le point reste au bord.
    static let limit: Int = 30
    private static let height: CGFloat = 78

    var body: some View {
        let reach: Int = BLArrivalDots.reach(deltas)
        let dots: [Dot] = BLArrivalDots.dots(deltas, reach: reach)
        VStack(spacing: Theme.Spacing.xs) {
            PLTGrow { (growth: Double) in
                Canvas { (context: inout GraphicsContext, size: CGSize) in
                    let base: CGFloat = size.height - 9
                    let middle: CGFloat = size.width / 2
                    let line: Path = Path { (p: inout Path) in
                        p.move(to: CGPoint(x: 0, y: base))
                        p.addLine(to: CGPoint(x: size.width, y: base))
                    }
                    context.stroke(line, with: .color(palette.separator), lineWidth: 1)
                    let mark: Path = Path { (p: inout Path) in
                        p.move(to: CGPoint(x: middle, y: 0))
                        p.addLine(to: CGPoint(x: middle, y: size.height))
                    }
                    context.stroke(mark, with: .color(palette.textPrimary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    for dot in dots {
                        let x: CGFloat = middle + (size.width / 2 - 10) * CGFloat(dot.at)
                        let y: CGFloat = base - CGFloat(dot.level) * 13
                        let color: Color = dot.at > 0 ? palette.warning : tone.chart(palette)
                        context.fill(Path(ellipseIn: CGRect(x: x - 5.5, y: y - 5.5, width: 11, height: 11)), with: .color(color.opacity(0.85)))
                    }
                }
                .opacity(growth)
                .scaleEffect(x: 0.6 + 0.4 * growth, y: 1)
            }
            .frame(height: BLArrivalDots.height)
            HStack {
                Text("\(reach) min avant")
                Spacer(minLength: Theme.Spacing.s)
                Text("\(reach) min après")
            }
            .font(.caption)
            .foregroundStyle(palette.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BLArrivalDots.spoken(deltas))
    }

    struct Dot: Equatable {
        /// De -1 (très en avance) à 1 (très en retard).
        let at: Double
        let level: Int
    }

    /// La demi-largeur du dessin, en minutes : 10, 20 ou 30.
    static func reach(_ deltas: [Int]) -> Int {
        let widest: Int = deltas.map { abs($0) }.max() ?? 0
        return min(limit, max(10, (widest + 9) / 10 * 10))
    }

    /// Les arrivées voisines s'empilent, cinq au plus.
    static func dots(_ deltas: [Int], reach: Int) -> [Dot] {
        var seen: [Int: Int] = [:]
        let step: Int = max(1, reach / 10)
        return deltas.sorted().compactMap { (delta: Int) -> Dot? in
            let kept: Int = min(reach, max(-reach, delta))
            let slot: Int = Int((Double(kept) / Double(step)).rounded())
            let level: Int = seen[slot, default: 0]
            seen[slot] = level + 1
            return level < 5 ? Dot(at: Double(slot * step) / Double(reach), level: level) : nil
        }
    }

    static func spoken(_ deltas: [Int]) -> String {
        let late: Int = deltas.filter { $0 > 0 }.count
        return "\(DonneesText.plural(deltas.count, "arrivée", "arrivées")), dont \(late) après l'heure prévue"
    }
}
