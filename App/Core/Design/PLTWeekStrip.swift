import SwiftUI

/// Les sept jours d'une semaine sur une ligne. Un point : il y a déjà quelque chose ce jour-là.
struct PLTWeekStrip: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var spot
    /// Le lundi.
    let start: Date
    let calendar: Calendar
    var busy: Set<Int> = []
    /// 0 = lundi.
    @Binding var day: Int

    private static let letters: [String] = ["L", "M", "M", "J", "V", "S", "D"]

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ForEach(0..<7, id: \.self) { (index: Int) in cell(index) }
        }
        // Sept colonnes tiennent sur un iPhone : le texte s'arrête avant de les casser.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(.selection, trigger: day)
    }

    private func cell(_ index: Int) -> some View {
        let isOn: Bool = day == index
        let date: Date = calendar.date(byAdding: .day, value: index, to: start) ?? start
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { day = index }
        } label: {
            VStack(spacing: 2) {
                Text(PLTWeekStrip.letters[index]).font(.caption2.weight(.semibold)).opacity(0.7)
                Text("\(calendar.component(.day, from: date))").font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                Circle().frame(width: 4, height: 4).opacity(busy.contains(index) ? 1 : 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(isOn ? palette.accentOn : palette.textPrimary)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 14, style: .continuous)
                shape.fill(palette.fill)
                if isOn { shape.fill(palette.accent).matchedGeometryEffect(id: "spot", in: spot) }
            }
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(DonneesText.dayTitle(date, calendar: calendar))
        .accessibilityValue(busy.contains(index) ? "Déjà des heures" : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
