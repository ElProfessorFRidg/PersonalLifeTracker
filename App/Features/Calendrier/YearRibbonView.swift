import SwiftUI

/// L'année en un ruban : les vacances se déroulent de janvier à décembre, un point par férié, un trait pour aujourd'hui.
struct YearRibbonView: View {
    @Environment(\.palette) private var palette
    let ribbon: YearRibbon

    private static let letters: [String] = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        PLTCard {
            VStack(spacing: Theme.Spacing.xs) {
                PLTGrow { (growth: Double) in
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(palette.fill)
                        RibbonMonths().stroke(palette.separator, lineWidth: 1)
                        RibbonSpans(spans: ribbon.breaks, progress: growth).fill(palette.warning)
                        if let today = ribbon.today {
                            RibbonMark(at: today).stroke(palette.textPrimary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        }
                    }
                }
                .frame(height: 34)
                RibbonDots(dots: ribbon.holidays).fill(palette.textSecondary).frame(height: 6)
                HStack(spacing: 0) {
                    ForEach(0..<12, id: \.self) { (month: Int) in
                        Text(YearRibbonView.letters[month])
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: ribbon)
        .accessibilityHidden(true)
    }
}

private struct RibbonMonths: Shape {
    func path(in rect: CGRect) -> Path {
        return Path { (p: inout Path) in
            for month in 1..<12 {
                let x: CGFloat = rect.minX + rect.width * CGFloat(month) / 12
                p.move(to: CGPoint(x: x, y: rect.minY + 8))
                p.addLine(to: CGPoint(x: x, y: rect.maxY - 8))
            }
        }
    }
}

private struct RibbonSpans: Shape {
    let spans: [ClosedRange<Double>]
    var progress: Double
    var animatableData: Double {
        get { return progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        return Path { (p: inout Path) in
            for span in spans where span.lowerBound < progress {
                let from: CGFloat = rect.minX + rect.width * CGFloat(span.lowerBound)
                let to: CGFloat = rect.minX + rect.width * CGFloat(min(progress, span.upperBound))
                let part: CGRect = CGRect(x: from, y: rect.minY + 4, width: max(3, to - from), height: rect.height - 8)
                p.addPath(RoundedRectangle(cornerRadius: 5, style: .continuous).path(in: part))
            }
        }
    }
}

private struct RibbonMark: Shape {
    let at: Double

    func path(in rect: CGRect) -> Path {
        let x: CGFloat = min(rect.maxX - 2, max(rect.minX + 2, rect.minX + rect.width * CGFloat(at)))
        return Path { (p: inout Path) in
            p.move(to: CGPoint(x: x, y: rect.minY - 2))
            p.addLine(to: CGPoint(x: x, y: rect.maxY + 2))
        }
    }
}

private struct RibbonDots: Shape {
    let dots: [Double]

    func path(in rect: CGRect) -> Path {
        return Path { (p: inout Path) in
            for dot in dots {
                p.addEllipse(in: CGRect(x: rect.minX + rect.width * CGFloat(dot) - 2.5, y: rect.midY - 2.5, width: 5, height: 5))
            }
        }
    }
}
