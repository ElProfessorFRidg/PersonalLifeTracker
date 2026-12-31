import SwiftUI
import SwiftData

struct PaieMonthRateRequest: Identifiable {
    let id: UUID = UUID()
    let contractUID: UUID
    let contractStart: Date
    /// Premier jour du mois affiché.
    let month: Date
}

/// Le taux d'un mois précis, ouvert depuis la paie de ce mois : le SMIC de l'époque en un toucher, ou une valeur.
struct PaieMonthRateSheet: View {
    let request: PaieMonthRateRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var allRates: [PayRate]
    @Query private var contracts: [Contract]
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0

    @State private var text: String = ""
    @State private var span: PayRateRules.Span = .onward
    @State private var errorMessage: String? = nil
    @State private var isClosed: Bool = false

    private var calendar: Calendar { return Calendar.current }

    private var entries: [PayRateEntry] {
        return PaieTauxActions.lines(contractUID: request.contractUID, rates: allRates, contracts: contracts).map { $0.entry }
    }

    /// Dernier jour du mois : c'est son taux qui s'affiche en grisé.
    private var lastDay: Date {
        return calendar.date(byAdding: DateComponents(month: 1, day: -1), to: request.month) ?? request.month
    }

    private var known: Decimal? { return PayCalculator.rate(on: lastDay, rates: entries, calendar: calendar) }

    private var smic: Decimal? {
        let kind: ContractKind = contracts.first(where: { $0.uid == request.contractUID })?.kind ?? .autre
        return EmploiContrat.canProposeSmic(kind) ? SmicReference.hourlyGross(on: request.month, override: smicOverride, calendar: calendar) : nil
    }

    private var isEmpty: Bool { return text.trimmingCharacters(in: .whitespaces).isEmpty }

    private var rate: Decimal? {
        if isEmpty { return known }
        guard let typed = PayCalculator.parseAmount(text), typed > 0 else { return nil }
        return typed
    }

    private var isSmic: Bool { return rate != nil && rate == smic }

    private var change: PayRateChange? {
        guard let rate = rate else { return nil }
        return PayRateRules.change(month: request.month, span: span, rate: isSmic ? nil : rate, existing: entries,
                                   contractStart: request.contractStart, override: smicOverride, calendar: calendar)
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Taux \(PaieFormat.ofMonth(request.month, calendar: calendar))") {
                PLTCard {
                    Text("Brut par heure")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                    PLTTextField(ArgentFormat.rate(known) ?? "0,00", text: $text)
                        .textFieldStyle(.plt)
                        .keyboardType(.decimalPad)
                        .font(.title3.monospacedDigit())
                        .accessibilityLabel("Taux horaire brut")
                    if let smic = smic {
                        DOPill(title: "SMIC \(PaieFormat.ofMonth(request.month, calendar: calendar)), \(PaieFormat.rateText(smic, settings: settings))", isOn: isSmic) {
                            text = ArgentFormat.rate(smic) ?? ""
                        }
                    }
                }
                if canChooseSpan { spanCard }
                result
                if let message = errorMessage {
                    PLTBanner(kind: .error, title: message)
                }
                Button("Enregistrer") { save() }
                    .buttonStyle(.pltPrimary)
                NavigationLink("Tous les taux") {
                    PaieTauxView(contractUID: request.contractUID, contractStart: request.contractStart)
                }
                .buttonStyle(.pltText)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    /// Un autre taux commence déjà le mois suivant : le choix ne changerait rien.
    private var canChooseSpan: Bool {
        guard let next = PayRateRules.nextChange(after: request.month, in: entries, calendar: calendar) else { return true }
        return next > (calendar.date(byAdding: .month, value: 1, to: request.month) ?? next)
    }

    private var spanCard: some View {
        PLTCard {
            DOFlowLayout {
                DOPill(title: onwardTitle, isOn: span == .onward) { span = .onward }
                DOPill(title: "Seulement en \(PaieFormat.monthName(request.month, calendar: calendar))", isOn: span == .month) { span = .month }
            }
        }
    }

    /// « À partir de novembre », ou « De juin à novembre » quand un autre taux est déjà noté après.
    private var onwardTitle: String {
        let from: String = PaieFormat.ofMonth(request.month, calendar: calendar)
        guard let next = PayRateRules.nextChange(after: request.month, in: entries, calendar: calendar),
              let last = calendar.date(byAdding: .day, value: -1, to: next) else { return "À partir \(from)" }
        return "\(DonneesText.capitalized(from)) à \(PaieFormat.monthName(last, calendar: calendar))"
    }

    /// Plusieurs valeurs d'un coup (le SMIC a changé depuis, ou l'ancien taux revient) : chacune avec sa date.
    @ViewBuilder
    private var result: some View {
        let list: [PayRateEntry] = (change?.rates ?? []) + (change?.restored.map { [$0] } ?? [])
        if list.count > 1 {
            PLTListGroup {
                ForEach(Array(list.enumerated()), id: \.offset) { item in
                    PLTRow(title: "Dès le \(PaieFormat.longDate(item.element.effectiveDate, calendar: calendar))",
                           value: PaieFormat.rateText(item.element.hourlyGross, settings: settings),
                           showsSeparator: item.offset < list.count - 1)
                }
            }
        }
    }

    private func save() {
        if isClosed { return }
        guard let change = change else {
            errorMessage = "Écris un taux comme 12,51."
            return
        }
        if !PaieTauxActions.apply(change, note: isSmic ? "SMIC" : "", contractUID: request.contractUID, context: context, undo: undoCenter) {
            errorMessage = "Taux pas enregistré, réessaie."
            return
        }
        isClosed = true
        dismiss()
    }
}
