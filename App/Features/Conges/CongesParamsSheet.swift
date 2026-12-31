import SwiftUI

/// Règles de calcul des congés, modifiables. Les valeurs par défaut sont à vérifier : ta convention ou ton entreprise
/// peut fixer autre chose. Enregistrées dans UserDefaults par LeaveParameters.
struct CongesParamsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    /// Le reste calculé de la période d'avant, nil sans période d'avant.
    let carried: Double?
    let periodYear: Int
    let onSaved: (LeaveParameters) -> Void

    @State private var carriedText: String
    @State private var unit: LeaveUnit
    @State private var month: Int
    @State private var perMonthText: String
    @State private var maxText: String
    @State private var alertText: String
    @FocusState private var focused: String?

    init(initial: LeaveParameters, carried: Double?, periodYear: Int, onSaved: @escaping (LeaveParameters) -> Void) {
        self.onSaved = onSaved
        self.carried = carried
        self.periodYear = periodYear
        let own: LeaveCarry? = initial.carried.flatMap { $0.year == periodYear ? $0 : nil }
        _carriedText = State(initialValue: own.map { CongesFormat.number($0.days) } ?? "")
        _unit = State(initialValue: initial.unit)
        _month = State(initialValue: initial.referenceStartMonth)
        _perMonthText = State(initialValue: CongesFormat.number(initial.daysPerMonth))
        _maxText = State(initialValue: CongesFormat.number(initial.maxPerPeriod))
        _alertText = State(initialValue: String(initial.alertDays))
    }

    private var perMonth: Double? { return CongesFormat.parseDecimal(perMonthText) }
    private var maxDays: Double? { return CongesFormat.parseDecimal(maxText) }
    private var alertDays: Int? { return Int(alertText.trimmingCharacters(in: .whitespaces)) }

    private var isValid: Bool {
        guard let p = perMonth, let m = maxDays, let a = alertDays else { return false }
        if !carriedText.isEmpty && !(0...100).contains(CongesFormat.parseDecimal(carriedText) ?? -1) { return false }
        return p > 0 && p <= 10 && m > 0 && m <= 100 && a >= 0 && a <= 366
    }

    var body: some View {
        PlanningFormSheet(title: "Règles de calcul", isEnabled: isValid, action: { save() }) {
            unitSection
            numbersSection
            Button("Valeurs par défaut") { resetToDefaults() }
                .buttonStyle(.pltText)
                .frame(maxWidth: .infinity)
            DOMention(text: "À vérifier. Source : Code du travail, L3141-3 et L3141-4", detail: LeaveParameters.verificationNote)
        }
    }

    private var unitSection: some View {
        PLTCard {
            Picker("Unité de décompte", selection: $unit) {
                ForEach(LeaveUnit.allCases, id: \.self) { (u: LeaveUnit) in
                    Text(u.shortTitle).tag(u)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .onChange(of: unit) { (_: LeaveUnit, newValue: LeaveUnit) in
                let base: LeaveParameters = LeaveParameters.defaults(unit: newValue)
                perMonthText = CongesFormat.number(base.daysPerMonth)
                maxText = CongesFormat.number(base.maxPerPeriod)
            }
            Text(unit.title)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            PLTPickerRow("Début de période", selection: $month) {
                ForEach(1...12, id: \.self) { (m: Int) in
                    Text("1er \(CongesFormat.monthName(m))").tag(m)
                }
            }
        }
    }

    private var numbersSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Jours")
            PLTCard {
                numberRow(title: "Jours acquis par mois", placeholder: "2,5", text: $perMonthText)
                numberRow(title: "Maximum sur la période", placeholder: "30", text: $maxText)
                numberRow(title: "Alerte, jours avant la fin", placeholder: "60", text: $alertText)
                if let known = carried { numberRow(title: "Reste de la période d'avant", placeholder: CongesFormat.number(known), text: $carriedText) }
            }
            if !isValid {
                Text("Un des chiffres est vide ou hors limites.")
                    .font(.footnote)
                    .foregroundStyle(palette.danger)
            }
        }
    }

    private func numberRow(title: String, placeholder: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.body)
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: Theme.Spacing.s)
            PLTTextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .frame(maxWidth: 100, minHeight: 44)
                .focused($focused, equals: title)
                .accessibilityLabel(title)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = title }
    }

    private func save() {
        guard let p = perMonth, let m = maxDays, let a = alertDays else { return }
        var params: LeaveParameters = LeaveParameters.defaults(unit: unit)
        params.daysPerMonth = p
        params.maxPerPeriod = m
        params.referenceStartMonth = month
        params.alertDays = a
        params.carried = CongesFormat.parseDecimal(carriedText).map { LeaveCarry(year: periodYear, days: $0) }
        params.save(to: UserDefaults.standard)
        onSaved(params)
        dismiss()
    }

    /// Remplit les champs. Rien n'est gardé avant « Enregistrer ».
    private func resetToDefaults() {
        let base: LeaveParameters = LeaveParameters.defaults(unit: .ouvrable)
        unit = base.unit
        month = base.referenceStartMonth
        perMonthText = CongesFormat.number(base.daysPerMonth)
        maxText = CongesFormat.number(base.maxPerPeriod)
        alertText = String(base.alertDays)
        carriedText = ""
    }
}
