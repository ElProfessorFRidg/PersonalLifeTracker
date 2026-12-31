import SwiftUI

/// Chaque trajet mesuré est un point, du plus court au plus long. Le trait : ton temps habituel. L'anneau : Plans.
struct TripDotsView: View {
    @Environment(\.palette) private var palette
    let minutes: [Int]
    let median: Int
    /// Nil tant que Plans n'a pas répondu.
    let estimate: Int?

    var body: some View {
        let low: Int = min(minutes.min() ?? median, estimate ?? median)
        let high: Int = max(minutes.max() ?? median, estimate ?? median)
        let spread: Double = Double(max(1, high - low))
        let points: [(at: Double, level: Int)] = TripDotsView.stacked(minutes).map { (at: Double($0.minute - low) / spread, level: $0.level) }
        VStack(spacing: Theme.Spacing.xs) {
            PLTGrow { (growth: Double) in
                ZStack {
                    TripLine().stroke(palette.separator, lineWidth: 1)
                    ForEach(Array(points.enumerated()), id: \.offset) { (_: Int, point: (at: Double, level: Int)) in
                        TripDot(at: point.at * growth, level: point.level, radius: 5).fill(palette.accent).opacity(0.55)
                    }
                    TripMark(at: Double(median - low) / spread * growth).stroke(palette.textPrimary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    if let estimate = estimate {
                        TripDot(at: Double(estimate - low) / spread, level: 0, radius: 9).stroke(palette.warning, lineWidth: 2.5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .frame(height: 44)
            HStack {
                Text("\(low) min")
                Spacer(minLength: Theme.Spacing.s)
                Text("\(high) min")
            }
            .font(.caption)
            .foregroundStyle(palette.textSecondary)
        }
        .pltAnimation(.spring(duration: 0.5, bounce: 0.35), value: estimate)
        .accessibilityHidden(true)
    }

    /// Deux trajets de même durée s'empilent, trois au plus.
    static func stacked(_ minutes: [Int]) -> [(minute: Int, level: Int)] {
        var seen: [Int: Int] = [:]
        return minutes.sorted().compactMap { (minute: Int) -> (minute: Int, level: Int)? in
            let level: Int = seen[minute, default: 0]
            seen[minute] = level + 1
            return level < 3 ? (minute: minute, level: level) : nil
        }
    }

    /// Marge de chaque côté pour que rien ne sorte.
    fileprivate static func x(_ fraction: Double, in rect: CGRect) -> CGFloat {
        return rect.minX + 11 + (rect.width - 22) * CGFloat(fraction)
    }

    fileprivate static func base(_ rect: CGRect) -> CGFloat { return rect.maxY - 11 }
}

private struct TripLine: Shape {
    func path(in rect: CGRect) -> Path {
        return Path { (p: inout Path) in
            p.move(to: CGPoint(x: rect.minX, y: TripDotsView.base(rect)))
            p.addLine(to: CGPoint(x: rect.maxX, y: TripDotsView.base(rect)))
        }
    }
}

private struct TripDot: Shape {
    var at: Double
    let level: Int
    let radius: CGFloat
    var animatableData: Double {
        get { return at }
        set { at = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center: CGPoint = CGPoint(x: TripDotsView.x(at, in: rect), y: TripDotsView.base(rect) - CGFloat(level) * 11)
        return Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}

private struct TripMark: Shape {
    var at: Double
    var animatableData: Double {
        get { return at }
        set { at = newValue }
    }

    func path(in rect: CGRect) -> Path {
        return Path { (p: inout Path) in
            p.move(to: CGPoint(x: TripDotsView.x(at, in: rect), y: rect.minY + 2))
            p.addLine(to: CGPoint(x: TripDotsView.x(at, in: rect), y: TripDotsView.base(rect) + 7))
        }
    }
}
