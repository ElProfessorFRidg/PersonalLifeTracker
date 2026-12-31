import SwiftUI
import SwiftData

/// Demande d'ouverture du formulaire de prime (feuille). `premium` = nil pour une nouvelle prime.
struct PaiePremiumFormRequest: Identifiable {
    let id: UUID = UUID()
    let premium: PayPremium?
}

/// Primes et indemnités d'un employeur (section 26). Tout est saisi par toi et marqué comme tel.
/// Rien n'est jamais ajouté sans ta confirmation. Écran poussé depuis PaieView.
struct PaiePrimesView: View {
    let employer: Employer

    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var all: [PayPremium] = []
    @State private var loadFailed: Bool = false
    @State private var saveFailed: Bool = false
    @State private var formRequest: PaiePremiumFormRequest? = nil

    private var employerKey: String { return employer.uid.uuidString }

    private var mine: [PayPremium] {
        return PremiumStore.premiums(for: employerKey, in: all)
    }

    var body: some View {
        let pack: ConventionPack = ConventionCatalog.pack(for: employer.conventionID, in: ConventionCatalog.bundled.packs)
        let missing: [PackPremium] = loadFailed ? [] : PackPremium.missing(pack.premiums, in: mine)
        PLTScreen(title: "Primes") {
            if loadFailed {
                PLTBanner(kind: .error, title: "Je n'ai pas pu relire tes primes",
                          message: "Rien n'est modifié. Ferme et rouvre l'écran.")
            }
            if saveFailed {
                PLTBanner(kind: .error, title: "Prime pas enregistrée, réessaie")
            }
            // Rien à toi, mais une prime à proposer : elle passe devant « Aucune prime ».
            if !mine.isEmpty || missing.isEmpty { listSection }
            plannedSection(missing)
            Button("Ajouter une prime") { formRequest = PaiePremiumFormRequest(premium: nil) }
                .buttonStyle(.pltPrimary)
                .disabled(loadFailed)
        }
        .onAppear { reload() }
        .sheet(item: $formRequest) { (request: PaiePremiumFormRequest) in
            PaiePrimeFormView(employerKey: employerKey, existing: request.premium,
                              onSave: { (p: PayPremium) in upsert(p) },
                              onDelete: { (id: String) in remove(id) })
        }
    }

    private func reload() {
        let loaded: PremiumLoad = PremiumStore.load(defaults: UserDefaults.standard)
        all = loaded.premiums
        loadFailed = loaded.failed
    }

    private func upsert(_ p: PayPremium) {
        if loadFailed { return }
        let next: [PayPremium] = PremiumStore.upserting(p, in: all)
        if PremiumStore.save(next, defaults: UserDefaults.standard) {
            all = next
            saveFailed = false
        } else {
            saveFailed = true
        }
    }

    private func remove(_ id: String) {
        if loadFailed { return }
        let before: PayPremium? = all.first(where: { $0.id == id })
        let next: [PayPremium] = PremiumStore.removing(id: id, from: all)
        if PremiumStore.save(next, defaults: UserDefaults.standard) {
            all = next
            saveFailed = false
            if let premium = before {
                undoCenter?.register(message: "Prime supprimée") { upsert(premium) }
            }
        } else {
            saveFailed = true
        }
    }

    private var listSection: some View {
        let list: [PayPremium] = mine
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if list.isEmpty {
                CTEmpty(symbol: "gift", title: "Aucune prime")
            } else {
                PLTListGroup {
                    ForEach(0..<list.count, id: \.self) { i in
                        row(list[i], showsSeparator: i < list.count - 1)
                    }
                }
            }
        }
    }

    /// Prévues par ta convention, pas encore dans ta liste.
    @ViewBuilder
    private func plannedSection(_ missing: [PackPremium]) -> some View {
        if !missing.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Prévu par ta convention")
                ForEach(missing) { (one: PackPremium) in
                    PLTCard {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(one.name).font(.headline)
                                if let note = one.note { Text(note).font(.subheadline).foregroundStyle(palette.textSecondary) }
                            }
                            Spacer(minLength: Theme.Spacing.s)
                            Text("+" + PaieRuleText.percent(one.percent)).font(.headline.monospacedDigit())
                        }
                        .accessibilityElement(children: .combine)
                        Button("Ajouter à ma paie") { add(one) }
                            .buttonStyle(.pltSecondary)
                        ArgentNote("\(one.source) À vérifier.")
                    }
                }
            }
        }
    }

    private func add(_ one: PackPremium) {
        let premium: PayPremium = one.premium(for: employerKey)
        upsert(premium)
        undoCenter?.register(message: "\(one.name) ajoutée") { remove(premium.id) }
    }

    private func row(_ p: PayPremium, showsSeparator: Bool) -> some View {
        var parts: [String] = [p.kind.title, p.frequency.title, p.basis.title]
        if p.frequency.supportsCondition && p.condition != .none { parts.append(p.condition.title.lowercased()) }
        let subtitle: String = parts.joined(separator: ", ")
        let value: String
        switch p.amountType {
        case .fixed: value = settings.formatMoney(PayMath.units(fromCents: p.amountCents))
        case .percentOfGross: value = PaieRuleText.percent(p.percent)
        }
        return PLTRow(title: p.name, subtitle: subtitle, value: value, showsChevron: true,
                      showsSeparator: showsSeparator,
                      action: { formRequest = PaiePremiumFormRequest(premium: p) })
    }
}

/// Feuille d'ajout ou de modification d'une prime. Porte sa NavigationStack.
struct PaiePrimeFormView: View {
    let employerKey: String
    let existing: PayPremium?
    let onSave: (PayPremium) -> Void
    let onDelete: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var name: String
    @State private var kind: PremiumKind
    @State private var amountType: PremiumAmountType
    @State private var amountText: String
    @State private var frequency: PremiumFrequency
    @State private var basis: PremiumBasis
    @State private var condition: PremiumCondition
    @State private var eveningStart: Date
    @State private var hasStart: Bool
    @State private var startDate: Date
    @State private var hasEnd: Bool
    @State private var endDate: Date
    @State private var anchorDate: Date
    @State private var note: String
    @State private var showsMore: Bool
    @State private var errorMessage: String? = nil
    @State private var showDeleteDialog: Bool = false
    @State private var isClosed: Bool = false

    init(employerKey: String, existing: PayPremium?, onSave: @escaping (PayPremium) -> Void, onDelete: @escaping (String) -> Void) {
        self.employerKey = employerKey
        self.existing = existing
        self.onSave = onSave
        self.onDelete = onDelete
        let cal: Calendar = Calendar.current
        let today: Date = cal.startOfDay(for: Date())
        let p: PayPremium? = existing
        _name = State(initialValue: p?.name ?? "")
        _kind = State(initialValue: p?.kind ?? PremiumKind.panier)
        _amountType = State(initialValue: p?.amountType ?? PremiumAmountType.fixed)
        var amount: String = ""
        if let p = p {
            switch p.amountType {
            case .fixed: amount = PayExport.centsText(p.amountCents)
            case .percentOfGross: amount = PaieRuleText.percent(p.percent).replacingOccurrences(of: "\u{00A0}%", with: "")
            }
        }
        _amountText = State(initialValue: amount)
        _frequency = State(initialValue: p?.frequency ?? PremiumFrequency.monthly)
        _basis = State(initialValue: p?.basis ?? PremiumBasis.gross)
        _condition = State(initialValue: p?.condition ?? PremiumCondition.none)
        let eveningMinute: Int = p?.eveningStartMinute ?? (20 * 60)
        _eveningStart = State(initialValue: cal.date(bySettingHour: eveningMinute / 60, minute: eveningMinute % 60, second: 0, of: today) ?? today)
        _hasStart = State(initialValue: p?.startDate != nil)
        _startDate = State(initialValue: p?.startDate ?? today)
        _hasEnd = State(initialValue: p?.endDate != nil)
        _endDate = State(initialValue: p?.endDate ?? today)
        _anchorDate = State(initialValue: p?.anchorDate ?? today)
        _note = State(initialValue: p?.note ?? "")
        // Ce qui est déjà réglé reste visible.
        _showsMore = State(initialValue: p.map { $0.startDate != nil || $0.endDate != nil || !$0.note.isEmpty || $0.basis != .gross } ?? false)
    }

    private var availableFrequencies: [PremiumFrequency] {
        if amountType == .percentOfGross { return [.monthly, .annual, .oneOff] }
        return PremiumFrequency.allCases
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: existing == nil ? "Ajouter une prime" : "Modifier la prime") {
                nameCard
                amountCard
                frequencyCard
                if frequency.supportsCondition { conditionCard }
                if frequency == .annual || frequency == .oneOff { anchorCard }
                moreCard
                if let message = errorMessage {
                    PLTBanner(kind: .error, title: "Pas enregistré", message: message)
                }
                Button("Enregistrer la prime") { save() }
                    .buttonStyle(.pltPrimary)
                if existing != nil {
                    Button("Supprimer cette prime", role: .destructive) { showDeleteDialog = true }
                        .buttonStyle(.pltText)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .confirmationDialog("Supprimer cette prime ?", isPresented: $showDeleteDialog, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let e = existing { onDelete(e.id) }
                    dismiss()
                }
                Button("Annuler", role: .cancel) {}
            }
        }
    }

    private var nameCard: some View {
        PLTCard {
            PLTTextField(kind.title, text: $name)
                .textFieldStyle(.plt)
                .accessibilityLabel("Nom de la prime")
            PLTPickerRow("Type", selection: $kind) {
                ForEach(PremiumKind.allCases, id: \.self) { (k: PremiumKind) in
                    Text(k.title).tag(k)
                }
            }
        }
    }

    private var amountCard: some View {
        PLTCard {
            Picker("Forme", selection: $amountType) {
                ForEach(PremiumAmountType.allCases, id: \.self) { (t: PremiumAmountType) in
                    Text(t.title).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: amountType) { _, newValue in
                if newValue == .percentOfGross && frequency.supportsCondition { frequency = .monthly }
            }
            PLTTextField(amountType == .fixed ? "Montant en euros" : "Pourcentage du brut", text: $amountText)
                .keyboardType(.decimalPad)
                .textFieldStyle(.plt)
                .font(.title3.monospacedDigit())
                .accessibilityLabel("Montant")
        }
    }

    private var frequencyCard: some View {
        PLTCard {
            PLTPickerRow("Fréquence", selection: $frequency) {
                ForEach(availableFrequencies, id: \.self) { (f: PremiumFrequency) in
                    Text(f.title).tag(f)
                }
            }
            if frequency == .monthly {
                CTNote(text: "En entier chaque mois, sans prorata.")
            }
        }
    }

    private var conditionCard: some View {
        PLTCard {
            PLTPickerRow("Condition", selection: $condition) {
                ForEach(PremiumCondition.allCases, id: \.self) { (c: PremiumCondition) in
                    Text(c.title).tag(c)
                }
            }
            if condition == .evening {
                DatePicker("La soirée commence à", selection: $eveningStart, displayedComponents: .hourAndMinute)
                    .frame(minHeight: 44)
            }
        }
    }

    private var anchorCard: some View {
        PLTCard {
            DatePicker(frequency == .annual ? "Mois de versement" : "Date de la prime", selection: $anchorDate, displayedComponents: .date)
                .frame(minHeight: 44)
        }
    }

    private var moreCard: some View {
        PLTCard {
            DisclosureGroup("Plus", isExpanded: $showsMore) {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    basisFields
                    periodFields
                }
                .padding(.top, Theme.Spacing.s)
            }
            .frame(minHeight: 44)
        }
    }

    private var periodFields: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Toggle("Commence à une date", isOn: $hasStart).frame(minHeight: 44)
            if hasStart {
                DatePicker("À partir du", selection: $startDate, displayedComponents: .date).frame(minHeight: 44)
            }
            Toggle("Se termine à une date", isOn: $hasEnd).frame(minHeight: 44)
            if hasEnd {
                DatePicker("Jusqu'au", selection: $endDate, displayedComponents: .date).frame(minHeight: 44)
            }
        }
    }

    private var basisFields: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Picker("Montant", selection: $basis) {
                ForEach(PremiumBasis.allCases, id: \.self) { (b: PremiumBasis) in
                    Text(b.title).tag(b)
                }
            }
            .pickerStyle(.segmented)
            PLTTextField("Note (facultatif)", text: $note)
                .textFieldStyle(.plt)
                .accessibilityLabel("Note")
        }
    }

    private func save() {
        if isClosed { return }
        let typed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed: String = typed.isEmpty ? kind.title : typed
        var cents: Int = 0
        var percent: Double = 0
        switch amountType {
        case .fixed:
            guard let c = PayRules.parseMoneyCents(amountText) else {
                errorMessage = "Écris un montant en euros, par exemple 5,50."
                return
            }
            cents = c
        case .percentOfGross:
            guard let p = PayRules.parsePercent(amountText), p > 0 else {
                errorMessage = "Écris un pourcentage plus grand que 0, par exemple 3."
                return
            }
            percent = p
        }
        if hasStart && hasEnd && endDate < startDate {
            errorMessage = "La date de fin est avant la date de début."
            return
        }
        let cal: Calendar = Calendar.current
        let eveningMinute: Int = cal.component(.hour, from: eveningStart) * 60 + cal.component(.minute, from: eveningStart)
        let premium = PayPremium(id: existing?.id ?? UUID().uuidString,
                                 employerKey: employerKey,
                                 name: trimmed,
                                 kind: kind,
                                 amountType: amountType,
                                 amountCents: cents,
                                 percent: percent,
                                 frequency: frequency,
                                 basis: basis,
                                 subjectToContributions: existing?.subjectToContributions ?? true,
                                 condition: frequency.supportsCondition ? condition : PremiumCondition.none,
                                 eveningStartMinute: (frequency.supportsCondition && condition == .evening) ? eveningMinute : nil,
                                 startDate: hasStart ? cal.startOfDay(for: startDate) : nil,
                                 endDate: hasEnd ? cal.startOfDay(for: endDate) : nil,
                                 anchorDate: (frequency == .annual || frequency == .oneOff) ? cal.startOfDay(for: anchorDate) : nil,
                                 note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        isClosed = true
        onSave(premium)
        dismiss()
    }
}
