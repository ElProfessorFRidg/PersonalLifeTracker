import SwiftUI

/// Chaque jour qui reste avant la dernière épreuve, une case par jour, une colonne par semaine. Les cases arrivent dans l'ordre.
struct ExamPathView: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let days: [ExamPathDay]

    @State private var shown: Double = 0

    var body: some View {
        let columns: Int = max(1, Int((Double(days.count) / 7).rounded(.up)))
        // Peu de semaines : des cases plus grandes, sans remplir tout l'écran.
        let wide: Int = max(columns, 16)
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ExamPathCanvas(days: days, columns: wide, shown: shown, palette: palette)
                .aspectRatio(CGFloat(wide) / 7, contentMode: .fit)
            HStack(spacing: Theme.Spacing.m) {
                key(.exam, "Épreuve")
                if days.contains(.work) { key(.work, "Taf") }
                if days.contains(.holiday) { key(.holiday, "Vacances") }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(palette.textSecondary)
        }
        .accessibilityHidden(true)
        .onAppear {
            if reducesMotion || reducesAnimations {
                shown = 1
            } else {
                withAnimation(.easeOut(duration: 1.1).delay(0.15)) { shown = 1 }
            }
        }
    }

    private func key(_ day: ExamPathDay, _ text: String) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(ExamPathCanvas.color(day, palette)).frame(width: 11, height: 11)
            Text(text)
        }
    }
}

private struct ExamPathCanvas: View, Animatable {
    let days: [ExamPathDay]
    let columns: Int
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
                let center: CGPoint = CGPoint(x: (CGFloat(index / 7) + 0.5) * step, y: (CGFloat(index % 7) + 0.5) * step)
                let rect: CGRect = CGRect(x: center.x - edge / 2, y: center.y - edge / 2, width: edge, height: edge)
                context.fill(Path(roundedRect: rect, cornerRadius: edge * 0.28), with: .color(ExamPathCanvas.color(day, palette)))
            }
        }
    }
}

/// « Tu passes quoi ? » : un toucher pose les dates officielles.
struct OfficialExamPicker: View {
    let now: Date
    let onPick: (ExamPeriod) -> Void
    /// Partiels, bac blanc, concours : à la main.
    let onOther: () -> Void

    @State private var opened: OfficialExam? = nil

    var body: some View {
        let calendar: Calendar = Calendar.current
        DOFlowLayout {
            ForEach(OfficialExams.upcoming(now: now, calendar: calendar)) { (exam: OfficialExam) in
                DOPill(title: exam.title, isOn: opened == exam) {
                    if exam.series.isEmpty { pick(exam, calendar) } else { withAnimation(.snappy) { opened = opened == exam ? nil : exam } }
                }
            }
            DOPill(title: "Autre", action: onOther)
        }
        if let exam = opened {
            DOFlowLayout {
                ForEach(exam.series) { (one: OfficialExam) in
                    DOPill(title: one.title.replacingOccurrences(of: "Bac ", with: "")) { pick(one, calendar) }
                }
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private func pick(_ exam: OfficialExam, _ calendar: Calendar) {
        if let period = OfficialExams.period(exam, calendar: calendar) { onPick(period) }
    }
}
