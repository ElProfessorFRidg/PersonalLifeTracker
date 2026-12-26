import SwiftUI

/// Le mois à venir en quatre lignes : un trait de cours, un trait de taf, un rond là où ça coince.
struct ClassWorkGridView: View {
    let grid: [[ClassWorkDay]]
    @Environment(\.palette) private var palette

    var body: some View {
        PLTCard {
            VStack(spacing: Theme.Spacing.s) {
                HStack(spacing: 0) {
                    ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { (_: Int, letter: String) in
                        Text(letter).font(.caption2.weight(.semibold)).foregroundStyle(palette.textSecondary).frame(maxWidth: .infinity)
                    }
                }
                ForEach(Array(grid.enumerated()), id: \.offset) { (_: Int, week: [ClassWorkDay]) in
                    HStack(spacing: 0) {
                        ForEach(week) { (day: ClassWorkDay) in cell(day) }
                    }
                }
            }
            // Sept colonnes : la taille s'arrête là où un nombre à deux chiffres tient encore.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ClassWorkGrid.summary(grid))
            HStack(spacing: Theme.Spacing.m) {
                legend("Cours", palette.chartStudy)
                legend("Taf", palette.chartWork)
            }
            .accessibilityHidden(true)
        }
    }

    private func cell(_ day: ClassWorkDay) -> some View {
        VStack(spacing: 3) {
            Text("\(Calendar.current.component(.day, from: day.day))")
                .font(.footnote.weight(day.isClash ? .bold : .medium).monospacedDigit())
                .foregroundStyle(day.isClash ? palette.dangerOn : palette.textPrimary)
                .frame(minWidth: 26, minHeight: 26)
                .background { if day.isClash { Circle().fill(palette.danger) } }
            bar(palette.chartStudy, isOn: day.hasClass)
            bar(palette.chartWork, isOn: day.hasWork)
        }
        .frame(maxWidth: .infinity)
        .opacity(day.isPast ? 0.35 : 1)
    }

    private func bar(_ color: Color, isOn: Bool) -> some View {
        Capsule().fill(isOn ? color : palette.fill).frame(width: 24, height: 5)
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Capsule().fill(color).frame(width: 16, height: 5)
            Text(title).font(.caption).foregroundStyle(palette.textSecondary)
        }
    }
}
