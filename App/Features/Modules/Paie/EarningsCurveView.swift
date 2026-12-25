import SwiftUI

/// La paie du mois qui monte : trait plein pour ce qui est fait, pointillés pour ce qui est prévu, un point pour aujourd'hui.
struct EarningsCurveView: View {
    @Environment(\.palette) private var palette
    let curve: EarningsCurve
    /// Premier et dernier jour de la période.
    let labels: (first: String, today: String, last: String)

    private var points: [CGPoint] {
        let top: Double = max(1, curve.total)
        let count: Double = Double(max(1, curve.cents.count - 1))
        return curve.cents.enumerated().map { CGPoint(x: Double($0.offset) / count, y: 1 - $0.element / top) }
    }

    var body: some View {
        let all: [CGPoint] = points
        let today: Int = min(curve.today, all.count - 1)
        let split: Double = all[today].x
        PLTCard {
            VStack(spacing: Theme.Spacing.s) {
                PLTGrow { (growth: Double) in
                    ZStack {
                        CurveArea(points: Array(all.prefix(today + 1)))
                            .fill(LinearGradient(colors: [palette.work.opacity(0.35), palette.work.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                            .opacity(growth)
                        CurveLine(points: Array(all.suffix(from: today)))
                            .trim(from: 0, to: max(0, growth * 2 - 1))
                            .stroke(palette.work, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                        CurveLine(points: Array(all.prefix(today + 1)))
                            .trim(from: 0, to: min(1, growth * 2))
                            .stroke(palette.work, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        CurveDot(at: all[today], radius: 7 * growth).fill(palette.surface)
                        CurveDot(at: all[today], radius: 7 * growth).stroke(palette.work, lineWidth: 4)
                    }
                }
                .frame(height: 120)
                .padding(.horizontal, 9)
                .padding(.vertical, 9)
                dates(split)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: curve)
        .accessibilityHidden(true)
    }

    private func dates(_ split: Double) -> some View {
        return ZStack {
            HStack(spacing: 0) {
                // Aujourd'hui trop près d'un bord : son nom remplace celui du bord.
                if split > 0.4 { Text(labels.first) }
                Spacer(minLength: 0)
                if split < 0.6 { Text(labels.last) }
            }
            UnderPoint(x: split, inset: 9) {
                Text(labels.today).fontWeight(.semibold).foregroundStyle(palette.textPrimary)
            }
        }
        .font(.footnote)
        .foregroundStyle(palette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Pose un mot sous un point de la courbe, sans sortir de la carte.
private struct UnderPoint: Layout {
    let x: Double
    let inset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let word: CGSize = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: proposal.width ?? word.width, height: word.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let word = subviews.first else { return }
        let size: CGSize = word.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let wanted: CGFloat = bounds.minX + inset + (bounds.width - inset * 2) * CGFloat(x) - size.width / 2
        let left: CGFloat = max(bounds.minX, min(wanted, bounds.maxX - size.width))
        word.place(at: CGPoint(x: left, y: bounds.minY), proposal: ProposedViewSize(size))
    }
}

private struct CurveLine: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        return Path { (p: inout Path) in
            p.addLines(points.map { CGPoint(x: rect.minX + rect.width * $0.x, y: rect.minY + rect.height * $0.y) })
        }
    }
}

private struct CurveArea: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        guard let first = points.first, let last = points.last else { return Path() }
        var path: Path = CurveLine(points: points).path(in: rect)
        path.addLine(to: CGPoint(x: rect.minX + rect.width * last.x, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * first.x, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct CurveDot: Shape {
    let at: CGPoint
    var radius: Double
    var animatableData: Double {
        get { return radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center: CGPoint = CGPoint(x: rect.minX + rect.width * at.x, y: rect.minY + rect.height * at.y)
        return Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}
