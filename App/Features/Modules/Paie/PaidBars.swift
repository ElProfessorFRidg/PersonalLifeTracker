import SwiftUI

/// Une barre par paie : l'attendu en creux, le reçu qui le remplit. Un mois touché se lit et se corrige en dessous.
struct PaidBars: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .caption) private var labelHeight: CGFloat = 18
    let months: [PaidMonth]
    let calendar: Calendar
    let text: (Int) -> String
    @Binding var chosen: String

    private static let height: CGFloat = 116

    var body: some View {
        PLTGrow { (growth: Double) in
            HStack(alignment: .bottom, spacing: Theme.Spacing.s) {
                ForEach(months) { (one: PaidMonth) in column(one, growth: growth) }
            }
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func column(_ one: PaidMonth, growth: Double) -> some View {
        let isOn: Bool = one.key == chosen
        return Button { withAnimation(.snappy) { chosen = one.key } } label: {
            VStack(spacing: Theme.Spacing.xs) {
                bar(one, growth: growth, isOn: isOn)
                Text(Formatting.formatter("MMM", calendar: calendar).string(from: one.month))
                    .font(.caption.weight(isOn ? .bold : .medium))
                    .foregroundStyle(isOn ? palette.textPrimary : palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(height: labelHeight)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(spoken(one))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func bar(_ one: PaidMonth, growth: Double, isOn: Bool) -> some View {
        let expected: Double = PaidMonths.share(one.expectedCents, in: months) * growth
        let received: Double = PaidMonths.share(one.receivedCents ?? 0, in: months) * growth
        let outline: CGFloat = max(10, PaidBars.height * CGFloat(expected))
        let fill: CGFloat = one.receivedCents == nil ? 0 : max(10, PaidBars.height * CGFloat(received))
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.fill)
                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.textSecondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])) }
                .frame(height: outline)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.work)
                .frame(height: fill)
                .opacity(isOn ? 1 : 0.55)
        }
        .frame(maxWidth: 48)
        .frame(height: PaidBars.height, alignment: .bottom)
        .pltAnimation(.spring(duration: 0.5, bounce: 0.25), value: one.receivedCents)
    }

    private func spoken(_ one: PaidMonth) -> String {
        let month: String = ArgentPeriod.monthTitle(one.month, calendar: calendar)
        guard let got = one.receivedCents else { return "\(month), rien de noté" }
        return "\(month), \(text(got)) reçus"
    }
}

/// Les barres, le mois choisi et son montant. La saisie reste ici : taper un chiffre ne recalcule pas six mois de paie.
struct PaidMonthsCard: View {
    @Environment(\.palette) private var palette
    let months: [PaidMonth]
    let calendar: Calendar
    let money: ArgentMoney
    let save: (String, Int) -> Void
    /// Le mois touché. Vide : la dernière paie.
    @State private var chosen: String = ""
    @State private var typedText: String = ""
    @State private var savedCount: Int = 0

    var body: some View {
        let shown: PaidMonth? = months.first(where: { $0.key == chosen }) ?? months.last
        PLTCard {
            if months.count > 1 {
                PaidBars(months: months, calendar: calendar, text: { money.text($0) }, chosen: Binding<String>(get: { shown?.key ?? "" }, set: { (key: String) in
                    chosen = key
                    typedText = ""
                }))
            }
            if let one = shown {
                detail(one)
                entry(one)
            }
        }
        .sensoryFeedback(.success, trigger: savedCount)
    }

    private func detail(_ one: PaidMonth) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(DonneesText.capitalized(ArgentPeriod.monthTitle(one.month, calendar: calendar))).font(.subheadline).foregroundStyle(palette.textSecondary)
            if let got = one.receivedCents {
                Text(money.text(got))
                    .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText(value: Double(got)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let line = verdict(one) { Text(line).font(.subheadline).foregroundStyle(palette.textPrimary) }
            } else if one.expectedCents > 0 {
                Text("\(money.about(one.expectedCents)) attendus").font(.title3.weight(.semibold)).foregroundStyle(palette.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// L'estimation reste un repère : seul un montant tapé est noté comme reçu.
    @ViewBuilder
    private func entry(_ one: PaidMonth) -> some View {
        let typed: Int? = ArgentParse.cents(typedText)
        let guess: Int = one.receivedCents ?? one.expectedCents
        ArgentField(label: "Montant net reçu", text: $typedText, placeholder: !money.hidden && guess > 0 ? ArgentParse.text(cents: guess) : nil)
        Button("Enregistrer") {
            guard let cents = typed else { return }
            typedText = ""
            savedCount += 1
            save(one.key, cents)
        }
        .buttonStyle(.pltSecondary)
        .disabled(typed == nil)
    }

    private func verdict(_ one: PaidMonth) -> String? {
        guard let found = PaidMonths.verdict(one) else { return nil }
        switch found {
        case .asExpected: return "Comme prévu"
        case .less(let cents): return "\(money.about(cents)) de moins que prévu"
        case .more(let cents): return "\(money.about(cents)) de plus que prévu"
        }
    }
}
