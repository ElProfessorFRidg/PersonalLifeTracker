import SwiftUI

/// La carte pour ces dates-là, avec tes heures et ton contrat. Rien sans contrat, ni en stage.
struct SickPaySection: View {
    let from: Date
    let to: Date
    var isAccident: Bool = false

    var body: some View {
        FactsReader { (facts: AppFacts) in card(facts, now: Date(), calendar: Calendar.current) }
    }

    @ViewBuilder
    private func card(_ facts: AppFacts, now: Date, calendar: Calendar) -> some View {
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        if let pay = SickPay.of(from: from, to: to, isAccident: isAccident, facts: facts, job: job, config: ArgentConfig.load(facts: facts, job: job), now: now,
                                calendar: calendar) {
            SickPayCard(pay: pay)
        }
    }
}

/// Ton arrêt en jours : ceux sans rien, puis ce que la Sécu verse.
struct SickPayCard: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidesMoney: Bool = false
    let pay: SickPay

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidesMoney) }

    var body: some View {
        PLTCard {
            Text("Versé par la Sécu").font(.headline)
            if pay.dayCents > 0 {
                Text(pay.paidDays > 0 ? money.about(pay.totalCents) : pay.isAccident ? "Payé dès demain" : "Rien les 3 premiers jours")
                    .font(.system(pay.paidDays > 0 ? .largeTitle : .title3, design: .rounded).weight(.bold).monospacedDigit())
                    .contentTransition(.numericText(value: Double(pay.totalCents)))
                    .animation(.snappy, value: pay.totalCents)
            }
            SickDays(count: pay.dayCount, paid: pay.paidDays)
            if pay.dayCents > 0 {
                line(pay.isAccident ? "Par jour" : "Par jour, dès le 4e", money.about(pay.dayCents))
                if pay.lateDays > 0 { line("Dès le 29e jour", money.about(pay.lateCents)) }
            }
            if !pay.isAccident { line("150 h en 3 mois", pay.hasHours ? "C'est bon" : Formatting.duration(minutes: pay.workedMinutes)) }
            if pay.lostMinutes > 0 {
                line("Prévu ces jours-là", pay.lostCents > 0 ? money.about(pay.lostCents) : Formatting.duration(minutes: pay.lostMinutes))
            }
            line(pay.isAccident ? "À dire à ton taf avant" : "Dernier jour d'envoi", DonneesText.day(pay.sendBy, calendar: Calendar.current))
            CTNote(text: pay.hasTopUp ? "Montants bruts. Après un an, ton employeur complète aussi. À vérifier" : "Montants bruts. Estimation, à vérifier")
            CTSourceLink(source: pay.isAccident ? SickPay.accidentSource : SickPay.source)
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                Text(label).foregroundStyle(palette.textSecondary).fixedSize()
                Spacer(minLength: Theme.Spacing.s)
                Text(value).fontWeight(.semibold).monospacedDigit().fixedSize()
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(label).foregroundStyle(palette.textSecondary)
                Text(value).fontWeight(.semibold).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// Une pastille par jour, deux semaines au plus : creuse sans rien, pleine payée.
private struct SickDays: View {
    @Environment(\.palette) private var palette
    let count: Int
    let paid: Int

    var body: some View {
        let shown: Int = min(14, max(1, count))
        let unpaid: Int = count - paid
        PLTGrow { (growth: Double) in
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(0..<shown, id: \.self) { (day: Int) in
                    Capsule()
                        .fill(day < unpaid ? palette.fill : palette.success)
                        .frame(maxWidth: 40)
                        .frame(height: 12)
                        .scaleEffect(x: 1, y: day < unpaid ? 1 : max(0.2, growth))
                }
                if count > shown { Text("+\(count - shown)").font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary).fixedSize() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DonneesText.plural(paid, "jour payé", "jours payés")) sur \(count)")
    }
}
