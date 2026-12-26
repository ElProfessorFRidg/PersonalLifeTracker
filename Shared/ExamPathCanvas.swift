import SwiftUI

/// Les jours qui restent, colonne par colonne. L'app range une semaine par colonne, le petit widget remplit sa place.
struct ExamPathCanvas: View, Animatable {
    let days: [ExamPathDay]
    let columns: Int
    var rows: Int = 7
    var shown: Double
    let palette: Palette

    var animatableData: Double {
        get { return shown }
        set { shown = newValue }
    }

    static func color(_ day: ExamPathDay, _ palette: Palette) -> Color {
        switch day {
        case .none: return .clear
        case .free: return palette.fill
        case .holiday: return palette.chartStudy.opacity(0.28)
        case .work: return palette.chartWork
        case .exam: return palette.chartStudy
        }
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let step: CGFloat = size.width / CGFloat(columns)
            let side: CGFloat = step * 0.76
            for (index, day) in days.enumerated() where day != .none {
                // Chaque case grandit un peu après celle d'avant ; les épreuves dépassent un instant leur taille.
                let turn: Double = Double(index) / Double(max(1, days.count)) * 0.8
                let own: Double = min(1, max(0, (shown - turn) / 0.2))
                if own <= 0 { continue }
                let bump: Double = day == .exam ? 1 + 0.35 * sin(own * .pi) : 1
                let edge: CGFloat = side * CGFloat(own * bump)
                let center: CGPoint = CGPoint(x: (CGFloat(index / rows) + 0.5) * step, y: (CGFloat(index % rows) + 0.5) * step)
                let rect: CGRect = CGRect(x: center.x - edge / 2, y: center.y - edge / 2, width: edge, height: edge)
                context.fill(Path(roundedRect: rect, cornerRadius: edge * 0.28), with: .color(ExamPathCanvas.color(day, palette)))
            }
        }
    }

    /// Le nombre de lignes qui donne les plus grandes cases.
    static func rows(count: Int, in size: CGSize) -> Int {
        guard count > 0, size.width > 0, size.height > 0 else { return 1 }
        var best: (rows: Int, side: CGFloat) = (1, 0)
        for rows in 1...count {
            let columns: Int = (count + rows - 1) / rows
            let side: CGFloat = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
            if side > best.side { best = (rows, side) }
        }
        return best.rows
    }
}
