import SwiftUI
import SwiftData

/// "Ta convention" (section 21) : recherche parmi les packs du bundle. Écran poussé depuis PaieView.
/// Les packs ne contiennent que des valeurs avec leur source ; ce qui manque est "à renseigner".
struct PaieConventionView: View {
    let employer: Employer

    @Environment(\.palette) private var palette
    @State private var query: String = ""

    private var loaded: ConventionLoadResult { return ConventionCatalog.bundled }

    private var currentPack: ConventionPack {
        return ConventionCatalog.pack(for: employer.conventionID, in: loaded.packs)
    }

    private var results: [ConventionPack] {
        return ConventionCatalog.search(query, in: loaded.packs)
    }

    var body: some View {
        PLTScreen(title: employer.name) {
            if loaded.packs.isEmpty {
                PLTBanner(kind: .error, title: "Aucun pack de convention lisible",
                          message: "Aucune majoration n'est appliquée.")
            }
            if !loaded.rejected.isEmpty || !loaded.unreadableFiles.isEmpty {
                PLTBanner(kind: .warning, title: "Certains packs ont été écartés",
                          message: rejectedMessage)
            }
            currentSection
            searchSection
            resultsSection
            unknownSection
        }
    }

    private var rejectedMessage: String {
        var parts: [String] = []
        for r in loaded.rejected {
            let first: String = r.errors.first?.message ?? "pack invalide"
            parts.append(r.packID + " : " + first)
        }
        for f in loaded.unreadableFiles { parts.append(f + " : fichier illisible") }
        return parts.joined(separator: " ")
    }

    private var currentSection: some View {
        let pack: ConventionPack = currentPack
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Convention actuelle")
            PLTListGroup {
                NavigationLink {
                    PaieConventionRulesView(employer: employer, pack: pack)
                } label: {
                    PLTRow(title: pack.name,
                           subtitle: pack.isUnverified ? "À vérifier" : "Vérifiée le " + PaieRuleText.day(pack.verifiedOn ?? ""),
                           showsChevron: true,
                           showsSeparator: false)
                }
                .buttonStyle(.pltRow)
            }
        }
    }

    private var searchSection: some View {
        PLTCard {
            PLTTextField("Nom, secteur ou numéro IDCC", text: $query)
                .textFieldStyle(.plt)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .accessibilityLabel("Chercher une convention")
        }
    }

    private var resultsSection: some View {
        let list: [ConventionPack] = results
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: query.isEmpty ? "Toutes les conventions" : "Résultats")
            if list.isEmpty {
                PLTCard {
                    Text("Aucune convention trouvée")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                PLTListGroup {
                    ForEach(0..<list.count, id: \.self) { i in
                        resultRow(list[i], showsSeparator: i < list.count - 1)
                    }
                }
            }
        }
    }

    private func resultRow(_ pack: ConventionPack, showsSeparator: Bool) -> some View {
        let isCurrent: Bool = pack.id == currentPack.id
        return NavigationLink {
            PaieConventionRulesView(employer: employer, pack: pack)
        } label: {
            PLTRow(title: pack.name,
                   subtitle: pack.idcc.map { "IDCC " + $0 },
                   value: isCurrent ? "Choisie" : nil,
                   showsChevron: true,
                   showsSeparator: showsSeparator)
        }
        .buttonStyle(.pltRow)
    }

    private var unknownSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Je ne sais pas")
            CTNote(text: "L'IDCC, 4 chiffres, est en haut de ta fiche de paie.")
            PLTListGroup {
                packLink(id: ConventionCatalog.genericID, title: "Règles générales du Code du travail", last: false)
                packLink(id: ConventionCatalog.customID, title: "Saisir mes propres règles", last: true)
            }
        }
    }

    @ViewBuilder
    private func packLink(id: String, title: String, last: Bool) -> some View {
        if let pack = loaded.packs.first(where: { (p: ConventionPack) -> Bool in p.id == id }) {
            NavigationLink {
                PaieConventionRulesView(employer: employer, pack: pack)
            } label: {
                PLTRow(title: title, showsChevron: true, showsSeparator: !last)
            }
            .buttonStyle(.pltRow)
        }
    }
}

/// Règles d'un pack, choix, et surcharge de chaque valeur.
/// La règle ouverte : la feuille ne montre qu'elle.
enum PaieRuleFocus: String, Identifiable {
    case night, sunday, publicHoliday, overtime, minimumRate, cumulation

    var id: String { return rawValue }
}

struct PaieConventionRulesView: View {
    let employer: Employer
    let pack: ConventionPack

    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var overrides: ConventionRules
    @State private var editing: PaieRuleFocus? = nil
    @State private var showResetDialog: Bool = false
    @State private var errorMessage: String? = nil

    init(employer: Employer, pack: ConventionPack) {
        self.employer = employer
        self.pack = pack
        _overrides = State(initialValue: ConventionOverrides.load(packID: pack.id, defaults: UserDefaults.standard))
    }

    private var effective: ConventionRules {
        return ConventionOverrides.effectiveRules(pack: pack, overrides: overrides)
    }

    /// Heures du contrat suivi : le seuil proposé pour les heures en plus.
    private var contractHours: Double {
        return EmploiContrat.current(of: employer, calendar: Calendar.current)?.weeklyHours ?? 0
    }

    private var isChosen: Bool {
        return ConventionCatalog.pack(for: employer.conventionID, in: ConventionCatalog.bundled.packs).id == pack.id
    }

    var body: some View {
        PLTScreen(title: "Règles") {
            headerSection
            chooseSection
            if let message = errorMessage {
                PLTBanner(kind: .error, title: "Ça n'a pas marché", message: message)
            }
            rulesSection
            toFillSection
            editSection
        }
        .sheet(item: $editing) { (focus: PaieRuleFocus) in
            PaieRuleOverrideView(focus: focus, pack: pack, overrides: overrides, contractHours: contractHours, onSave: { (rules: ConventionRules) in
                saveOverrides(rules)
            })
        }
        .confirmationDialog("Revenir aux valeurs du pack ?", isPresented: $showResetDialog, titleVisibility: .visible) {
            Button("Effacer mes valeurs", role: .destructive) { resetOverrides() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tes valeurs pour ce pack sont effacées. Tes sessions ne changent pas.")
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTCard {
                Text(pack.name)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                if let idcc = pack.idcc {
                    Text("IDCC " + idcc)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
                if !pack.summary.isEmpty {
                    Text(pack.summary)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
                Text(validityText)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
            if pack.isUnverified {
                PLTBanner(kind: .warning, title: "Valeurs à vérifier",
                          message: pack.sourceNote.isEmpty ? PaieRuleText.verifyHint : pack.sourceNote)
            } else if !pack.sourceNote.isEmpty {
                PLTBanner(kind: .info, title: "Sources", message: pack.sourceNote)
            }
        }
    }

    private var validityText: String {
        var parts: [String] = []
        if let v = pack.validFrom { parts.append("Valable depuis le " + PaieRuleText.day(v)) } else { parts.append("Date de validité inconnue") }
        if let c = pack.verifiedOn { parts.append("vérifié le " + PaieRuleText.day(c)) } else { parts.append("jamais vérifié par l'app") }
        return parts.joined(separator: ", ") + "."
    }

    private var chooseSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if isChosen {
                PLTChip("Convention choisie", kind: .work)
            } else {
                Button("Utiliser cette convention") { choose() }
                    .buttonStyle(.pltPrimary)
            }
        }
    }

    private func choose() {
        let before: String? = employer.conventionID
        employer.conventionID = pack.id
        do {
            try context.save()
            errorMessage = nil
        } catch {
            context.rollback()
            errorMessage = "Je n'ai pas réussi à enregistrer ton choix. Réessaie ?"
            return
        }
        let uid: UUID = employer.uid
        let store: ModelContext = context
        undoCenter?.register(message: "Convention choisie") {
            let all: [Employer] = (try? store.fetch(FetchDescriptor<Employer>())) ?? []
            all.first(where: { $0.uid == uid })?.conventionID = before
            store.saveOrReport()
        }
    }

    private func resetOverrides() {
        let before: ConventionRules = overrides
        let packID: String = pack.id
        ConventionOverrides.clear(packID: packID, defaults: UserDefaults.standard)
        overrides = ConventionRules()
        undoCenter?.register(message: "Valeurs effacées") {
            overrides = before
            _ = ConventionOverrides.save(before, packID: packID, defaults: UserDefaults.standard)
        }
    }

    private var rulesSection: some View {
        let eff: ConventionRules = effective
        let holidayTitle: String = eff.publicHoliday.map { (h: PackHolidayRule) -> String in "Jours fériés, " + PaieRuleText.holidayScope(h) } ?? "Majoration des jours fériés"
        let days: [PackHolidayDay] = eff.publicHoliday?.days ?? []
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Majorations et minimum")
            PLTListGroup {
                nightRows(eff.night)
                ruleRow(.sunday, title: eff.sunday == nil ? "Majoration du dimanche" : "Dimanche",
                        note: eff.sunday.map { ruleNote($0.source, $0.sourceDate, overridden: isTyped(.sunday)) },
                        value: eff.sunday.map { PaieRuleText.rate($0.percent) })
                ruleRow(.publicHoliday, title: holidayTitle,
                        note: eff.publicHoliday.map { ruleNote($0.source, $0.sourceDate, overridden: isTyped(.publicHoliday)) },
                        value: eff.publicHoliday.map { PaieRuleText.rate($0.percent) })
                ForEach(days.indices, id: \.self) { (i: Int) in
                    PLTRow(title: PaieRuleText.holiday(days[i]), value: PaieRuleText.rate(days[i].percent))
                }
                if let c = eff.complementary {
                    PLTRow(title: "Heures complémentaires",
                           subtitle: ruleNote(c.source, c.sourceDate, overridden: false),
                           value: PaieRuleText.complementary(c))
                }
                ruleRow(nil, title: "Heures sup",
                        note: eff.overtime.map { (o: PackOvertimeRule) -> String in
                            PaieRuleText.overtimeSummary(o) + ". " + ruleNote(o.source, o.sourceDate, overridden: overrides.overtime != nil)
                        },
                        value: eff.overtime == nil ? nil : "")
                ruleRow(.minimumRate, title: eff.minimumRate?.label ?? "Taux horaire minimal",
                        note: eff.minimumRate.map { ruleNote($0.source, $0.sourceDate, overridden: isTyped(.minimumRate)) },
                        value: eff.minimumRate.map { PayExport.centsText($0.hourlyCents) + "\u{00A0}€/h" })
                PLTRow(title: "Deux majorations en même temps", subtitle: eff.cumulationMode.title, showsChevron: true, showsSeparator: false,
                       action: { editing = .cumulation })
            }
            Text(PaieRuleText.verifyHint)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    /// Valeur tapée à la main, pas un des cas proposés par la convention.
    private func isTyped(_ rule: PackChoice.Rule) -> Bool {
        return overrides.clearing(rule) != overrides && !pack.choices(for: rule).contains { $0.isChosen(in: overrides) }
    }

    private func ruleNote(_ source: String, _ date: String?, overridden: Bool) -> String {
        var text: String = PaieRuleText.sourceWithDate(source, date: date)
        if overridden { text += " Modifié par toi." }
        return text
    }

    @ViewBuilder
    private func nightRows(_ night: PackNightRule?) -> some View {
        if let n = night {
            let parts: [PackNightBand] = n.parts
            ForEach(parts.indices, id: \.self) { (i: Int) in
                ruleRow(.night, title: "Nuit " + PaieRuleText.window(parts[i].startMinute, parts[i].endMinute),
                        note: i == parts.count - 1 ? ruleNote(n.source, n.sourceDate, overridden: isTyped(.night)) : nil,
                        value: PaieRuleText.rate(parts[i].percent))
            }
        } else {
            ruleRow(.night, title: "Majoration de nuit", note: nil, value: nil)
        }
    }

    private static func focus(_ rule: PackChoice.Rule) -> PaieRuleFocus {
        switch rule {
        case .night: return .night
        case .sunday: return .sunday
        case .publicHoliday: return .publicHoliday
        case .minimumRate: return .minimumRate
        }
    }

    /// Une règle : un menu quand la convention propose des cas, sinon la feuille de saisie. `value` nil : pas encore connue.
    @ViewBuilder
    private func ruleRow(_ rule: PackChoice.Rule?, title: String, note: String?, value: String?, last: Bool = false) -> some View {
        let options: [PackChoice] = rule.map { pack.choices(for: $0) } ?? []
        let focus: PaieRuleFocus = rule.map { PaieConventionRulesView.focus($0) } ?? .overtime
        if options.isEmpty {
            PLTRow(title: title, subtitle: note, value: value ?? "À renseigner", showsChevron: true, showsSeparator: !last,
                   isValuePlaceholder: value == nil, action: { editing = focus })
        } else {
            Menu {
                ForEach(options) { (option: PackChoice) in
                    Button { saveOverrides(option.applied(to: overrides)) } label: {
                        if option.isChosen(in: overrides) {
                            Label(PaieRuleText.choice(option), systemImage: "checkmark")
                        } else {
                            Text(PaieRuleText.choice(option))
                        }
                    }
                }
                Divider()
                Button("Autre valeur") { editing = focus }
                if let rule = rule, overrides.clearing(rule) != overrides {
                    Button("Effacer mon choix", role: .destructive) { saveOverrides(overrides.clearing(rule)) }
                }
            } label: {
                PLTRow(title: title, subtitle: note, value: value ?? "À choisir", showsChevron: true, showsSeparator: !last,
                       isValuePlaceholder: value == nil)
            }
            .buttonStyle(.pltRow)
        }
    }

    @ViewBuilder
    private var toFillSection: some View {
        if !pack.toFill.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "À savoir")
                PLTCard {
                    ForEach(0..<pack.toFill.count, id: \.self) { i in
                        Text(pack.toFill[i])
                            .font(.subheadline)
                            .foregroundStyle(palette.textPrimary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var editSection: some View {
        if overrides != ConventionRules() {
            Button("Revenir aux valeurs du pack") { showResetDialog = true }
                .buttonStyle(.pltSecondary)
        }
    }

    private func saveOverrides(_ rules: ConventionRules) {
        let errors: [PackValidationError] = ConventionOverrides.save(rules, packID: pack.id, defaults: UserDefaults.standard)
        if let first = errors.first {
            errorMessage = first.message
        } else {
            overrides = rules
            errorMessage = nil
            // Des valeurs saisies pour une convention pas choisie ne compteraient nulle part.
            if !isChosen { choose() }
        }
    }
}

/// Feuille de modification des valeurs d'un pack. Ne garde comme surcharge que ce qui diffère du pack.
struct PaieRuleOverrideView: View {
    let focus: PaieRuleFocus
    let pack: ConventionPack
    /// Heures par semaine du contrat, 0 si inconnues.
    let contractHours: Double
    let onSave: (ConventionRules) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var nightOn: Bool
    @State private var nightStart: Date
    @State private var nightEnd: Date
    @State private var nightPercent: String
    @State private var nightBandPercents: [String]
    private let nightBands: [PackNightBand]
    private let overrides: ConventionRules
    /// Ce que montrait la feuille à l'ouverture : une règle pas touchée garde sa valeur, même si la feuille ne sait pas tout montrer.
    @State private var opened: [String: String] = [:]
    @State private var sundayOn: Bool
    @State private var sundayPercent: String
    @State private var holidayOn: Bool
    @State private var holidayAll: Bool
    @State private var holidayPercent: String
    @State private var overtimeOn: Bool
    @State private var thresholdHours: String
    @State private var band1Hours: String
    @State private var band1Percent: String
    @State private var band2Percent: String
    @State private var minimumOn: Bool
    @State private var minimumText: String
    @State private var cumulateSum: Bool
    @State private var errorMessage: String? = nil

    private static func plain(_ value: Double) -> String {
        return PaieRuleText.percent(value).replacingOccurrences(of: "\u{00A0}%", with: "")
    }

    private static func dateFor(minute: Int) -> Date {
        let cal: Calendar = Calendar.current
        return cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: cal.startOfDay(for: Date())) ?? Date()
    }

    private static func minute(of date: Date) -> Int {
        let cal: Calendar = Calendar.current
        return cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
    }

    init(focus: PaieRuleFocus, pack: ConventionPack, overrides: ConventionRules, contractHours: Double, onSave: @escaping (ConventionRules) -> Void) {
        self.pack = pack
        self.overrides = overrides
        self.contractHours = contractHours
        self.onSave = onSave
        self.focus = focus
        let eff: ConventionRules = overrides.merged(over: pack.rules)
        // Une règle pas encore renseignée s'ouvre allumée : tu viens la remplir.
        _nightOn = State(initialValue: eff.night != nil || focus == .night)
        _nightStart = State(initialValue: PaieRuleOverrideView.dateFor(minute: eff.night?.startMinute ?? 21 * 60))
        _nightEnd = State(initialValue: PaieRuleOverrideView.dateFor(minute: eff.night?.endMinute ?? 6 * 60))
        _nightPercent = State(initialValue: eff.night.map { (n: PackNightRule) -> String in PaieRuleOverrideView.plain(n.percent) } ?? "")
        nightBands = eff.night?.bands ?? []
        _nightBandPercents = State(initialValue: (eff.night?.bands ?? []).map { (b: PackNightBand) -> String in PaieRuleOverrideView.plain(b.percent) })
        _sundayOn = State(initialValue: eff.sunday != nil || focus == .sunday)
        _sundayPercent = State(initialValue: eff.sunday.map { (s: PackPercentRule) -> String in PaieRuleOverrideView.plain(s.percent) } ?? "")
        _holidayOn = State(initialValue: eff.publicHoliday != nil || focus == .publicHoliday)
        _holidayAll = State(initialValue: (eff.publicHoliday?.scope ?? PackHolidayRule.scopeAll) == PackHolidayRule.scopeAll)
        _holidayPercent = State(initialValue: eff.publicHoliday.map { (h: PackHolidayRule) -> String in PaieRuleOverrideView.plain(h.percent) } ?? "")
        _overtimeOn = State(initialValue: eff.overtime != nil || focus == .overtime)
        var threshold: String = ""
        var b1h: String = ""
        var b1p: String = ""
        var b2p: String = ""
        if let o = eff.overtime {
            threshold = PaieRuleOverrideView.plain(Double(o.weeklyThresholdMinutes) / 60)
            if o.bands.count >= 2, let limit = o.bands[0].overMinutes {
                b1h = PaieRuleOverrideView.plain(Double(limit) / 60)
                b1p = PaieRuleOverrideView.plain(o.bands[0].percent)
                b2p = PaieRuleOverrideView.plain(o.bands[o.bands.count - 1].percent)
            } else if let last = o.bands.last {
                b2p = PaieRuleOverrideView.plain(last.percent)
            }
        }
        _thresholdHours = State(initialValue: threshold)
        _band1Hours = State(initialValue: b1h)
        _band1Percent = State(initialValue: b1p)
        _band2Percent = State(initialValue: b2p)
        _minimumOn = State(initialValue: eff.minimumRate != nil || focus == .minimumRate)
        _minimumText = State(initialValue: eff.minimumRate.map { (m: PackMinimumRate) -> String in PayExport.centsText(m.hourlyCents) } ?? "")
        _cumulateSum = State(initialValue: eff.cumulationMode == .sum)
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Ta règle") {
                switch focus {
                case .night: nightCard
                case .sunday: sundayCard
                case .publicHoliday: holidayCard
                case .overtime: overtimeCard
                case .minimumRate: minimumCard
                case .cumulation: cumulCard
                }
                if let message = errorMessage {
                    PLTBanner(kind: .error, title: "Pas enregistré", message: message)
                }
                Button("Enregistrer") { save() }
                    .buttonStyle(.pltPrimary)
            }
            .onAppear { if opened.isEmpty { opened = typed } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private func percentField(_ title: String, text: Binding<String>) -> some View {
        return HStack {
            Text(title)
                .font(.body)
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: Theme.Spacing.s)
            PLTTextField("À saisir", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .textFieldStyle(.plt)
                .frame(width: 120)
                .accessibilityLabel(title)
        }
    }

    private var nightCard: some View {
        PLTCard {
            Toggle("Majoration de nuit", isOn: $nightOn).frame(minHeight: 44)
            if nightOn {
                DatePicker("Début de la nuit", selection: $nightStart, displayedComponents: .hourAndMinute)
                    .frame(minHeight: 44)
                DatePicker("Fin de la nuit", selection: $nightEnd, displayedComponents: .hourAndMinute)
                    .frame(minHeight: 44)
                percentField(nightBands.isEmpty ? "Majoration en %" : "En général, en %", text: $nightPercent)
                ForEach(nightBands.indices, id: \.self) { (i: Int) in
                    percentField("Nuit \(PaieRuleText.window(nightBands[i].startMinute, nightBands[i].endMinute)), en %", text: $nightBandPercents[i])
                }
            }
        }
    }

    private var sundayCard: some View {
        PLTCard {
            Toggle("Majoration du dimanche", isOn: $sundayOn).frame(minHeight: 44)
            if sundayOn { percentField("Majoration en %", text: $sundayPercent) }
        }
    }

    private var holidayCard: some View {
        PLTCard {
            Toggle("Majoration des jours fériés", isOn: $holidayOn).frame(minHeight: 44)
            if holidayOn {
                Picker("Jours concernés", selection: $holidayAll) {
                    Text("Tous").tag(true)
                    Text("1er mai seulement").tag(false)
                }
                .pickerStyle(.segmented)
                percentField("Majoration en %", text: $holidayPercent)
            }
        }
    }

    private var overtimeCard: some View {
        PLTCard {
            Toggle("Heures au-delà d'un seuil par semaine", isOn: $overtimeOn).frame(minHeight: 44)
            if overtimeOn {
                hoursField("Seuil, en heures par semaine", known: knownThreshold, text: $thresholdHours)
                hoursField("Première tranche, en heures (facultatif)", known: "Aucune", text: $band1Hours)
                if !band1Hours.trimmingCharacters(in: .whitespaces).isEmpty {
                    percentField("Première tranche en %", text: $band1Percent)
                    percentField("Ensuite en %", text: $band2Percent)
                } else {
                    percentField("Majoration en %", text: $band2Percent)
                }
            }
        }
    }

    /// Seuil grisé, pris si le champ reste vide : les heures du contrat, sinon la durée légale.
    private var knownThreshold: String {
        return PaieRuleOverrideView.plain(contractHours > 0 ? contractHours : Double(HorNoticeLaw.fullTimeWeeklyHours))
    }

    private func hoursField(_ title: String, known: String, text: Binding<String>) -> some View {
        return HStack {
            Text(title)
                .font(.body)
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: Theme.Spacing.s)
            PLTTextField(known, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .textFieldStyle(.plt)
                .frame(width: 120)
                .accessibilityLabel(title)
        }
    }

    private var minimumCard: some View {
        PLTCard {
            Toggle("Taux horaire minimal", isOn: $minimumOn).frame(minHeight: 44)
            if minimumOn {
                HStack {
                    Text("Brut par heure, en euros")
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                    Spacer(minLength: Theme.Spacing.s)
                    PLTTextField("0,00", text: $minimumText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.body.monospacedDigit())
                        .textFieldStyle(.plt)
                        .frame(width: 90)
                        .accessibilityLabel("Taux horaire minimal")
                }
                if pack.rules.minimumRate != nil {
                    Text("Ce minimum peut être changé, pas retiré.")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }

    private var cumulCard: some View {
        PLTCard {
            Text("Quand deux majorations se croisent")
                .font(.subheadline)
            Picker("Quand deux majorations se croisent", selection: $cumulateSum) {
                Text("La plus haute").tag(false)
                Text("Additionner").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Enregistrement

    /// Ce que montre chaque carte, pour savoir laquelle a changé.
    private var typed: [String: String] {
        let start: Int = PaieRuleOverrideView.minute(of: nightStart)
        let end: Int = PaieRuleOverrideView.minute(of: nightEnd)
        return ["night": "\(nightOn) \(start) \(end) \(nightPercent) \(nightBandPercents)",
                "sunday": "\(sundayOn) \(sundayPercent)",
                "holiday": "\(holidayOn) \(holidayAll) \(holidayPercent)",
                "overtime": "\(overtimeOn) \(thresholdHours) \(band1Hours) \(band1Percent) \(band2Percent)",
                "minimum": "\(minimumOn) \(minimumText)"]
    }

    private func save() {
        let typed: [String: String] = self.typed
        var result = ConventionRules()
        let user: String = PaieRuleText.userSource

        // Nuit
        if typed["night"] == opened["night"] {
            result.night = overrides.night
        } else if nightOn {
            guard let pct = PayRules.parsePercent(nightPercent) else { return fail("La majoration de nuit doit être un nombre entre 0 et 300.") }
            let s: Int = PaieRuleOverrideView.minute(of: nightStart)
            let e: Int = PaieRuleOverrideView.minute(of: nightEnd)
            if s == e { return fail("Le début et la fin de la nuit doivent être différents.") }
            var candidate = PackNightRule(startMinute: s, endMinute: e, percent: pct,
                                          source: pack.rules.night?.source ?? user, sourceDate: pack.rules.night?.sourceDate)
            // Un taux à part disparaît quand la nuit saisie ne contient plus ses heures.
            var bands: [PackNightBand] = []
            for (i, band) in nightBands.enumerated() {
                guard candidate.contains(secondOfDay: band.startMinute * 60),
                      candidate.contains(secondOfDay: ((band.endMinute + 1439) % 1440) * 60) else { continue }
                guard let p = PayRules.parsePercent(nightBandPercents[i]) else { return fail("La majoration de nuit doit être un nombre entre 0 et 300.") }
                bands.append(PackNightBand(startMinute: band.startMinute, endMinute: band.endMinute, percent: p))
            }
            candidate.bands = bands.isEmpty ? nil : bands
            if pack.rules.night != candidate {
                candidate.source = user
                candidate.sourceDate = nil
                result.night = candidate
            }
        } else if let p = pack.rules.night {
            result.night = PackNightRule(startMinute: p.startMinute, endMinute: p.endMinute, percent: 0, source: user)
        }

        // Dimanche
        if typed["sunday"] == opened["sunday"] {
            result.sunday = overrides.sunday
        } else if sundayOn {
            guard let pct = PayRules.parsePercent(sundayPercent) else { return fail("La majoration du dimanche doit être un nombre entre 0 et 300.") }
            let candidate = PackPercentRule(percent: pct, source: pack.rules.sunday?.source ?? user, sourceDate: pack.rules.sunday?.sourceDate)
            if pack.rules.sunday != candidate { result.sunday = PackPercentRule(percent: pct, source: user) }
        } else if pack.rules.sunday != nil {
            result.sunday = PackPercentRule(percent: 0, source: user)
        }

        // Jours fériés
        let scope: String = holidayAll ? PackHolidayRule.scopeAll : PackHolidayRule.scopeMayFirstOnly
        if typed["holiday"] == opened["holiday"] {
            result.publicHoliday = overrides.publicHoliday
        } else if holidayOn {
            guard let pct = PayRules.parsePercent(holidayPercent) else { return fail("La majoration des jours fériés doit être un nombre entre 0 et 300.") }
            let days: [PackHolidayDay]? = overrides.publicHoliday?.days ?? pack.rules.publicHoliday?.days
            let candidate = PackHolidayRule(scope: scope, percent: pct, source: pack.rules.publicHoliday?.source ?? user,
                                            sourceDate: pack.rules.publicHoliday?.sourceDate, days: days)
            if pack.rules.publicHoliday != candidate { result.publicHoliday = PackHolidayRule(scope: scope, percent: pct, source: user, days: days) }
        } else if let p = pack.rules.publicHoliday {
            result.publicHoliday = PackHolidayRule(scope: p.scope, percent: 0, source: user)
        }

        // Heures au-delà du seuil
        if typed["overtime"] == opened["overtime"] {
            result.overtime = overrides.overtime
        } else if overtimeOn {
            let typedThreshold: String = thresholdHours.trimmingCharacters(in: .whitespaces)
            guard let threshold = PayRules.parseHoursToMinutes(typedThreshold.isEmpty ? knownThreshold : typedThreshold) else { return fail("Le seuil doit être un nombre d'heures, par exemple 35.") }
            guard let p2 = PayRules.parsePercent(band2Percent) else { return fail("La majoration des heures en plus doit être un nombre entre 0 et 300.") }
            var bands: [PackOvertimeBand] = []
            if !band1Hours.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let limit = PayRules.parseHoursToMinutes(band1Hours) else { return fail("La première tranche doit être un nombre d'heures.") }
                guard let p1 = PayRules.parsePercent(band1Percent) else { return fail("Le pourcentage de la première tranche doit être un nombre entre 0 et 300.") }
                bands.append(PackOvertimeBand(overMinutes: limit, percent: p1))
            }
            bands.append(PackOvertimeBand(overMinutes: nil, percent: p2))
            let candidate = PackOvertimeRule(weeklyThresholdMinutes: threshold, bands: bands,
                                             source: pack.rules.overtime?.source ?? user, sourceDate: pack.rules.overtime?.sourceDate)
            if pack.rules.overtime != candidate {
                result.overtime = PackOvertimeRule(weeklyThresholdMinutes: threshold, bands: bands, source: user)
            }
        } else if let p = pack.rules.overtime {
            result.overtime = PackOvertimeRule(weeklyThresholdMinutes: p.weeklyThresholdMinutes,
                                               bands: [PackOvertimeBand(overMinutes: nil, percent: 0)], source: user)
        }

        // Taux minimal
        if typed["minimum"] == opened["minimum"] {
            result.minimumRate = overrides.minimumRate
        } else if minimumOn {
            guard let cents = PayRules.parseMoneyCents(minimumText) else { return fail("Le taux minimal doit être un montant, par exemple 12,02.") }
            let label: String = pack.rules.minimumRate?.label ?? "Taux horaire minimal"
            let candidate = PackMinimumRate(hourlyCents: cents, label: label,
                                            source: pack.rules.minimumRate?.source ?? user, sourceDate: pack.rules.minimumRate?.sourceDate)
            if pack.rules.minimumRate != candidate { result.minimumRate = PackMinimumRate(hourlyCents: cents, label: label, source: user) }
        }

        // Cumul
        let wanted: RuleCumulation = cumulateSum ? .sum : .highest
        if wanted != pack.rules.cumulationMode { result.cumulation = wanted.rawValue }

        let errors: [PackValidationError] = ConventionPackValidator.validate(rules: result)
        if let first = errors.first {
            fail(first.message)
            return
        }
        onSave(result)
        dismiss()
    }

    private func fail(_ message: String) {
        errorMessage = message
    }
}
