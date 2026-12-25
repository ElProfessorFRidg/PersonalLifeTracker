import SwiftUI

/// Ce que ton stage doit te payer, ou le chemin jusqu'aux heures où il devient payant.
struct InternPayCard: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    /// Le stage dont tu as dit « Je la touche ».
    @AppStorage("plt.intern.paid") private var paidID: String = ""
    let pay: InternPay
    let contractID: UUID

    private var isPaid: Bool { return paidID == contractID.uuidString }

    var body: some View {
        PLTCard {
            if pay.isDue { due } else { waiting }
            CTSourceLink(source: InternPay.source)
        }
    }

    @ViewBuilder
    private var due: some View {
        Text(isPaid ? "Ta gratification, ce mois-ci" : "Ton stage doit être payé").font(.headline)
        Text(isPaid ? money(pay.monthCents) : "\(money(pay.rateCents)) de l'heure")
            .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
            .contentTransition(.numericText(value: Double(pay.monthCents)))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        CTNote(text: "Au moins \(money(pay.doneCents)) depuis le début, pour \(Formatting.duration(minutes: pay.doneMinutes)). Estimation, à vérifier")
        if !isPaid {
            NavigationLink {
                WorkMessageView(kind: .internship)
            } label: {
                Label("Le demander", systemImage: "paperplane.fill")
            }
            .buttonStyle(.pltPrimary)
            Button("Je la touche déjà") { withAnimation(.snappy) { paidID = contractID.uuidString } }
                .buttonStyle(.pltText)
        }
    }

    @ViewBuilder
    private var waiting: some View {
        let goal: Int = InternPay.thresholdMinutes
        Text("Payé à partir de 309 h").font(.headline)
        PLTGauge(done: Double(pay.doneMinutes) / 60, planned: Double(pay.totalMinutes - pay.doneMinutes) / 60, target: Double(goal) / 60, tone: .work,
                 summary: "\(Formatting.duration(minutes: pay.doneMinutes)) faites sur 308 h")
        Text("\(Formatting.duration(minutes: pay.doneMinutes)) faites, \(Formatting.duration(minutes: pay.totalMinutes)) en tout. À vérifier")
            .font(.subheadline)
            .foregroundStyle(palette.textSecondary)
    }

    private func money(_ cents: Int) -> String { return settings.formatMoney(Double(cents) / 100) }
}
