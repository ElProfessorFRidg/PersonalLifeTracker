import SwiftUI

/// Une ligne par contrainte, une case par mois : plus la case est pleine, plus il y en a eu ce mois-là.
struct CTYearGrid: View {
    struct Line: Equatable {
        let title: String
        let months: [Int]
        var total: Int { return months.reduce(0, +) }
    }

    @Environment(\.palette) private var palette
    let lines: [Line]
    /// Mois en cours, 0 = janvier. Nil pour une année finie.
    let current: Int?

    private static let letters: [String] = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    private static let names: [String] = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]

    var body: some View {
        PLTCard {
            ForEach(lines, id: \.title) { (line: Line) in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                        Text(line.title).foregroundStyle(palette.textPrimary)
                        Spacer(minLength: Theme.Spacing.s)
                        Text("\(line.total)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(palette.textPrimary)
                            .contentTransition(.numericText())
                    }
                    cells(line)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(line.title) : \(line.total)")
                .accessibilityValue(spoken(line))
            }
            HStack(spacing: 4) {
                ForEach(0..<12, id: \.self) { (month: Int) in
                    Text(CTYearGrid.letters[month])
                        .font(.system(size: 11, weight: month == current ? .bold : .regular))
                        .foregroundStyle(month == current ? palette.textPrimary : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .animation(.easeOut(duration: 0.35), value: lines)
    }

    private func cells(_ line: Line) -> some View {
        let peak: Double = Double(max(1, line.months.max() ?? 1))
        return PLTGrow { (growth: Double) in
            HStack(spacing: 4) {
                ForEach(Array(line.months.enumerated()), id: \.offset) { (month: Int, count: Int) in
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.fill)
                        if count > 0 {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(palette.work)
                                .opacity((0.35 + 0.65 * Double(count) / peak) * growth)
                                .scaleEffect(0.5 + 0.5 * growth)
                                .animation(.spring(duration: 0.4, bounce: 0.35).delay(Double(month) * 0.025), value: growth)
                            Text("\(count)")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Double(count) / peak > 0.5 ? palette.background : palette.textPrimary)
                                .minimumScaleFactor(0.6)
                        }
                    }
                    .opacity(isAhead(month) ? 0.4 : 1)
                }
            }
        }
        .frame(height: 26)
    }

    private func isAhead(_ month: Int) -> Bool {
        return current.map { month > $0 } ?? false
    }

    private func spoken(_ line: Line) -> String {
        return line.months.enumerated().filter { $0.element > 0 }.map { "\(CTYearGrid.names[$0.offset]) \($0.element)" }.joined(separator: ", ")
    }
}
