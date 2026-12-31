import SwiftUI
import SwiftData

/// Un taux de l'historique. `rateUID` est nil pour celui écrit dans le contrat.
struct PaieRateLine: Identifiable {
    let entry: PayRateEntry
    let rateUID: UUID?
    let note: String

    var id: String { return rateUID?.uuidString ?? "contrat" }
}

/// Enregistrement des taux. Un seul taux par date : le même jour, le nouveau remplace l'ancien. Tout est annulable.
@MainActor
enum PaieTauxActions {
    private struct Saved {
        let uid: UUID
        let date: Date
        let value: Double
        let note: String
    }

    static func lines(contractUID: UUID, rates: [PayRate], contracts: [Contract]) -> [PaieRateLine] {
        let mine: [PayRate] = rates.filter { $0.contractUID == contractUID }
        let entries: [PayRateEntry]
        if let contract = contracts.first(where: { $0.uid == contractUID }) {
            // Ses taux à lui : ceux d'un contrat d'avant se changent là-bas.
            entries = JobHistory.rates(of: PaieData.fact(contract), in: [PaieData.fact(contract)],
                                       rates: mine.map { RateFact(contractID: $0.contractUID, effective: $0.effectiveDate, hourlyGross: $0.hourlyGross) }, calendar: Calendar.current)
        } else {
            entries = mine.map { (r: PayRate) -> PayRateEntry in PayRateEntry(effectiveDate: r.effectiveDate, hourlyGross: PayMath.decimal(r.hourlyGross)) }
        }
        let list: [PaieRateLine] = entries.map { (entry: PayRateEntry) -> PaieRateLine in
            let saved: PayRate? = mine.first(where: { $0.effectiveDate == entry.effectiveDate && PayMath.decimal($0.hourlyGross) == entry.hourlyGross })
            return PaieRateLine(entry: entry, rateUID: saved?.uid, note: saved?.note ?? "Taux du contrat")
        }
        return list.sorted { $0.entry.effectiveDate > $1.entry.effectiveDate }
    }

    /// Pose un taux depuis un mois : ceux datés de la période sont remplacés, celui d'avant revient le mois suivant si besoin.
    static func apply(_ change: PayRateChange, note: String, contractUID: UUID, context: ModelContext, undo: UndoCenter?) -> Bool {
        if change.rates.isEmpty { return false }
        let calendar: Calendar = Calendar.current
        let before: [Saved] = snapshot(contractUID, context: context)
        let mine: [PayRate] = fetch(contractUID, context: context).sorted { $0.effectiveDate < $1.effectiveDate }
        let restoredNote: String = change.restored.flatMap { (r: PayRateEntry) -> String? in
            mine.last(where: { $0.effectiveDate < r.effectiveDate })?.note
        } ?? ""
        keepContractRate(from: change.start, until: change.end, contractUID: contractUID, context: context)
        for rate in mine {
            let day: Date = calendar.startOfDay(for: rate.effectiveDate)
            if day >= change.start && day < (change.end ?? Date.distantFuture) { context.delete(rate) }
        }
        for entry in change.rates {
            context.insert(PayRate(contractUID: contractUID, effectiveDate: entry.effectiveDate, hourlyGross: PayMath.double(entry.hourlyGross), note: note))
        }
        if let restored = change.restored {
            context.insert(PayRate(contractUID: contractUID, effectiveDate: restored.effectiveDate,
                                   hourlyGross: PayMath.double(restored.hourlyGross), note: restoredNote))
        }
        return commit("Taux enregistré", before: before, contractRate: contractRate(contractUID, context: context),
                      contractUID: contractUID, context: context, undo: undo)
    }

    /// Un taux daté d'avant le contrat ferait oublier celui écrit dedans : il est daté à son tour.
    private static func keepContractRate(from start: Date, until end: Date?, contractUID: UUID, context: ModelContext) {
        guard let known = contract(contractUID, context: context) else { return }
        let lines: [PaieRateLine] = PaieTauxActions.lines(contractUID: contractUID, rates: fetch(contractUID, context: context), contracts: [known])
        guard let line = lines.first(where: { $0.rateUID == nil }), line.entry.effectiveDate > start else { return }
        if let end = end, line.entry.effectiveDate < end { return }
        context.insert(PayRate(contractUID: contractUID, effectiveDate: line.entry.effectiveDate,
                               hourlyGross: PayMath.double(line.entry.hourlyGross), note: line.note))
    }

    /// Un stage payé au minimum : rien n'est retiré du brut.
    static func followInternship(context: ModelContext, defaults: UserDefaults = UserDefaults.standard) {
        guard let contracts = try? context.fetch(FetchDescriptor<Contract>()), let rates = try? context.fetch(FetchDescriptor<PayRate>()) else { return }
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        let spans: [ContractSpan] = contracts.map { ContractSpan(id: $0.uid, start: $0.startDate, end: $0.endDate) }
        let current: Contract? = ContractRules.followedIndex(in: spans, at: now, calendar: calendar).map { contracts[$0] }
        let isIntern: Bool = current.map { (c: Contract) -> Bool in
            let dated: PayRate? = rates.filter { $0.contractUID == c.uid && $0.effectiveDate <= now }.max { $0.effectiveDate < $1.effectiveDate }
            let hourly: Double = dated?.hourlyGross ?? c.hourlyGrossRate ?? 0
            return c.kind == .stage && Int((hourly * 100).rounded()) <= InternPay.rateCents(on: now, calendar: calendar)
        } ?? false
        PayPreferences.followInternship(isIntern, defaults: defaults)
    }

    /// Nouveau SMIC dans l'app : les contrats dont le dernier taux est noté « SMIC » le suivent. Une seule fois par valeur,
    /// pour ne pas remettre un taux que tu as supprimé.
    static func followSmic(context: ModelContext, defaults: UserDefaults = UserDefaults.standard) {
        let key: String = "plt.pay.smic.followed"
        let latest: Int = SmicReference.history.last?.from ?? 0
        if defaults.integer(forKey: key) >= latest { return }
        let calendar: Calendar = Calendar.current
        guard let rates = try? context.fetch(FetchDescriptor<PayRate>()), let contracts = try? context.fetch(FetchDescriptor<Contract>()) else { return }
        for contract in contracts {
            let mine: [PayRate] = rates.filter { $0.contractUID == contract.uid }
            guard let last = mine.max(by: { $0.effectiveDate < $1.effectiveDate }), last.note == "SMIC" else { continue }
            let entry: PayRateEntry = PayRateEntry(effectiveDate: last.effectiveDate, hourlyGross: PayMath.decimal(last.hourlyGross))
            for next in PayRateRules.newSmicEntries(after: entry, calendar: calendar) where next.effectiveDate <= (contract.endDate ?? Date.distantFuture) {
                context.insert(PayRate(contractUID: contract.uid, effectiveDate: next.effectiveDate, hourlyGross: PayMath.double(next.hourlyGross), note: "SMIC"))
            }
        }
        do {
            try context.save()
            defaults.set(latest, forKey: key)
        } catch {
            context.rollback()
        }
    }

    /// `editing` : le taux ouvert, remplacé par le premier de `entries`. `keepsContractRate` : faux quand c'est celui du contrat qu'on modifie.
    static func save(_ entries: [PayRateEntry], note: String, editing: UUID?, keepsContractRate: Bool = true, contractUID: UUID,
                     context: ModelContext, undo: UndoCenter?) -> Bool {
        let calendar: Calendar = Calendar.current
        let before: [Saved] = snapshot(contractUID, context: context)
        if keepsContractRate, let first = entries.map({ calendar.startOfDay(for: $0.effectiveDate) }).min() {
            keepContractRate(from: first, until: nil, contractUID: contractUID, context: context)
        }
        for (index, entry) in entries.enumerated() {
            let day: Date = calendar.startOfDay(for: entry.effectiveDate)
            let mine: [PayRate] = fetch(contractUID, context: context)
            let sameDay: PayRate? = mine.first(where: { calendar.startOfDay(for: $0.effectiveDate) == day })
            let opened: PayRate? = index == 0 ? mine.first(where: { $0.uid == editing }) : nil
            if let target = opened ?? sameDay {
                if let other = sameDay, other.uid != target.uid { context.delete(other) }
                target.effectiveDate = day
                target.hourlyGross = PayMath.double(entry.hourlyGross)
                target.note = note
            } else {
                context.insert(PayRate(contractUID: contractUID, effectiveDate: day, hourlyGross: PayMath.double(entry.hourlyGross), note: note))
            }
        }
        return commit("Taux enregistré", before: before, contractRate: contractRate(contractUID, context: context),
                      contractUID: contractUID, context: context, undo: undo)
    }

    static func delete(_ line: PaieRateLine, contractUID: UUID, context: ModelContext, undo: UndoCenter?) -> Bool {
        let before: [Saved] = snapshot(contractUID, context: context)
        let oldRate: Double? = contractRate(contractUID, context: context)
        if let uid = line.rateUID {
            if let rate = fetch(contractUID, context: context).first(where: { $0.uid == uid }) { context.delete(rate) }
        } else {
            contract(contractUID, context: context)?.hourlyGrossRate = nil
        }
        return commit("Taux supprimé", before: before, contractRate: oldRate, contractUID: contractUID, context: context, undo: undo)
    }

    private static func commit(_ message: String, before: [Saved], contractRate: Double?, contractUID: UUID,
                               context: ModelContext, undo: UndoCenter?) -> Bool {
        do {
            try context.save()
        } catch {
            context.rollback()
            return false
        }
        undo?.register(message: message) {
            for rate in fetch(contractUID, context: context) { context.delete(rate) }
            for item in before {
                let rate: PayRate = PayRate(contractUID: contractUID, effectiveDate: item.date, hourlyGross: item.value, note: item.note)
                rate.uid = item.uid
                context.insert(rate)
            }
            contract(contractUID, context: context)?.hourlyGrossRate = contractRate
            context.saveOrReport()
        }
        return true
    }

    private static func fetch(_ contractUID: UUID, context: ModelContext) -> [PayRate] {
        let all: [PayRate] = (try? context.fetch(FetchDescriptor<PayRate>())) ?? []
        return all.filter { $0.contractUID == contractUID && !$0.isDeleted }
    }

    private static func snapshot(_ contractUID: UUID, context: ModelContext) -> [Saved] {
        return fetch(contractUID, context: context).map { (r: PayRate) -> Saved in
            Saved(uid: r.uid, date: r.effectiveDate, value: r.hourlyGross, note: r.note)
        }
    }

    private static func contract(_ uid: UUID, context: ModelContext) -> Contract? {
        let all: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        return all.first(where: { $0.uid == uid })
    }

    private static func contractRate(_ uid: UUID, context: ModelContext) -> Double? {
        return contract(uid, context: context)?.hourlyGrossRate
    }
}

/// Historique des taux horaires d'un contrat (section 69). Écran poussé depuis PaieView et Emploi.
/// Un taux vaut à partir de sa date d'effet : les mois passés ne changent pas quand un nouveau taux arrive.
struct PaieTauxView: View {
    let contractUID: UUID
    let contractStart: Date

    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \PayRate.effectiveDate, order: .reverse) private var allRates: [PayRate]
    @Query private var contracts: [Contract]
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0

    @State private var formRequest: PaieRateFormRequest? = nil
    @State private var pendingDelete: PaieRateLine? = nil
    @State private var showDeleteDialog: Bool = false
    @State private var deleteFailed: Bool = false

    private var calendar: Calendar { return Calendar.current }

    private var lines: [PaieRateLine] {
        return PaieTauxActions.lines(contractUID: contractUID, rates: allRates, contracts: contracts)
    }

    var body: some View {
        let list: [PaieRateLine] = lines
        let current: PayRateEntry? = PayRateRules.current(list.map { $0.entry }, on: Date(), calendar: calendar)
        FonctionPage(title: "Taux horaires", hero: {
            ReponseHero(label: "Brut par heure",
                        value: current.map { PaieFormat.rateText($0.hourlyGross, settings: settings) } ?? "Aucun taux",
                        note: current.map { "À partir du \(PaieFormat.longDate($0.effectiveDate, calendar: calendar))" })
        }, content: {
            actionsSection
            historySection(list)
            smicSection
        })
        .sheet(item: $formRequest) { (request: PaieRateFormRequest) in
            PaieTauxFormView(request: request)
        }
        .confirmationDialog("Supprimer ce taux ?", isPresented: $showDeleteDialog, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deletePending() }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Les mois concernés seront recalculés avec le taux d'avant.")
        }
    }

    @ViewBuilder
    private func historySection(_ list: [PaieRateLine]) -> some View {
        if deleteFailed {
            PLTBanner(kind: .error, title: "Taux pas supprimé, réessaie")
        }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Par période")
                PLTListGroup {
                    let periods: [PayRatePeriod] = PayRateRules.periods(list.map { $0.entry }, today: Date(), calendar: calendar)
                    ForEach(Array(list.enumerated()), id: \.element.id) { item in
                        rateRow(item.element, period: periods[item.offset], older: item.offset + 1 < list.count ? list[item.offset + 1] : nil)
                    }
                }
            }
        }
    }

    /// « Du 1er juin 2026 au 30 novembre 2026. SMIC », et le SMIC de la fin s'il est passé au-dessus.
    private func periodText(_ line: PaieRateLine, _ period: PayRatePeriod) -> String {
        let start: String = PaieFormat.longDate(line.entry.effectiveDate, calendar: calendar)
        let dates: String = period.end.map { "Du \(start) au \(PaieFormat.longDate($0, calendar: calendar))" } ?? "Depuis le \(start)"
        let note: String = period.isSmic ? "SMIC" : line.note
        let isLow: Bool = EmploiContrat.canProposeSmic(contracts.first(where: { $0.uid == contractUID })?.kind ?? .autre)
        let low: String = isLow ? period.higherSmic.map { ". Sous le SMIC (\(PaieFormat.rateText($0, settings: settings))), à vérifier" } ?? "" : ""
        return (note.isEmpty ? dates : "\(dates). \(note)") + low
    }

    private func rateRow(_ line: PaieRateLine, period: PayRatePeriod, older: PaieRateLine?) -> some View {
        let date: String = PaieFormat.longDate(line.entry.effectiveDate, calendar: calendar)
        let change: Decimal? = older.flatMap { PayCalculator.percentChange(from: $0.entry.hourlyGross, to: line.entry.hourlyGross) }
        return HStack(spacing: 0) {
            PLTRow(title: PaieFormat.rateText(line.entry.hourlyGross, settings: settings) + " brut par heure",
                   subtitle: periodText(line, period),
                   value: change.map { percentText($0) },
                   showsSeparator: older != nil,
                   action: { edit(line) })
                .accessibilityHint("Modifier")
            Button {
                pendingDelete = line
                showDeleteDialog = true
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Supprimer le taux du \(date)")
        }
    }

    private func edit(_ line: PaieRateLine) {
        formRequest = PaieRateFormRequest(contractUID: contractUID, contractStart: contractStart, isSmic: false, editing: line)
    }

    private func percentText(_ pct: Decimal) -> String {
        let value: Double = PayMath.double(pct)
        let sign: String = value > 0 ? "+" : ""
        return sign + String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",") + "\u{00A0}%"
    }

    private var actionsSection: some View {
        VStack(spacing: Theme.Spacing.s) {
            Button("Ajouter un taux") {
                formRequest = PaieRateFormRequest(contractUID: contractUID, contractStart: contractStart, isSmic: false)
            }
            .buttonStyle(.pltPrimary)
            Button("Je suis au SMIC") {
                formRequest = PaieRateFormRequest(contractUID: contractUID, contractStart: contractStart, isSmic: true)
            }
            .buttonStyle(.pltSecondary)
        }
    }

    private var smicSection: some View {
        let smic: (hourlyGross: Decimal, isOverride: Bool) = SmicReference.resolved(overrideValue: smicOverride > 0 ? smicOverride : nil)
        let date: String = PaieFormat.longDate(SmicReference.effectiveDate(calendar: calendar), calendar: calendar)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTListGroup {
                PLTRow(title: "SMIC horaire brut",
                       subtitle: smic.isOverride ? "Modifié par toi" : "Au \(date). À vérifier",
                       value: PaieFormat.rateText(smic.hourlyGross, settings: settings),
                       showsSeparator: smic.isOverride)
                if smic.isOverride {
                    PLTRow(title: "Revenir à la valeur de l'app",
                           showsSeparator: false,
                           action: { smicOverride = 0 })
                }
            }
            if let url = URL(string: SmicReference.sourceURL) {
                Link("Source : \(SmicReference.sourceName)", destination: url)
                    .buttonStyle(.pltText)
            }
        }
    }

    private func deletePending() {
        guard let line = pendingDelete else { return }
        deleteFailed = !PaieTauxActions.delete(line, contractUID: contractUID, context: context, undo: undoCenter)
        pendingDelete = nil
    }
}

enum PaieRateUnit: String, CaseIterable, Identifiable {
    case gross
    case net

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gross: return "Brut"
        case .net: return "Net"
        }
    }
}

/// Feuille d'un taux : ajout, modification, ou « Je suis au SMIC ». Porte sa NavigationStack.
/// Champ vide : la valeur grisée est enregistrée. Sans aucun taux connu, c'est le SMIC, chaque valeur à sa date.
struct PaieTauxFormView: View {
    let request: PaieRateFormRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var allRates: [PayRate]
    @Query private var contracts: [Contract]
    @AppStorage(PayPreferences.Key.netRatio) private var netRatioStored: Double = PayPreferences.defaultNetRatio
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0

    @State private var text: String = ""
    @State private var unit: PaieRateUnit = .gross
    /// Nil tant que tu n'as pas choisi : la date proposée.
    @State private var pickedDate: Date? = nil
    @State private var note: String
    @State private var keepAsSmic: Bool = false
    @State private var errorMessage: String? = nil
    @State private var isClosed: Bool = false

    init(request: PaieRateFormRequest) {
        self.request = request
        let known: String = request.editing.map { (line: PaieRateLine) -> String in line.rateUID == nil ? "" : line.note } ?? ""
        _note = State(initialValue: known)
    }

    private var calendar: Calendar { return Calendar.current }

    private var ratioDecimal: Decimal {
        return PayMath.decimal(PayPreferences.clampedRatio(netRatioStored))
    }

    private var entries: [PayRateEntry] {
        return PaieTauxActions.lines(contractUID: request.contractUID, rates: allRates, contracts: contracts).map { $0.entry }
    }

    /// Taux déjà connu : celui ouvert, sinon celui d'aujourd'hui. Nil pour le SMIC, ou sans taux.
    private var knownRate: Decimal? {
        if let line = request.editing { return line.entry.hourlyGross }
        if request.isSmic { return nil }
        return PayRateRules.current(entries, on: pickedDate ?? request.date ?? Date(), calendar: calendar)?.hourlyGross
    }

    /// Demandé, ou proposé faute de taux. Jamais proposé pour une alternance ou un stage.
    private var smic: Decimal? {
        if knownRate != nil { return nil }
        let kind: ContractKind = contracts.first(where: { $0.uid == request.contractUID })?.kind ?? .autre
        if !request.isSmic && !EmploiContrat.canProposeSmic(kind) { return nil }
        return SmicReference.resolved(overrideValue: smicOverride > 0 ? smicOverride : nil).hourlyGross
    }

    private var isEmpty: Bool { return text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Le SMIC de la date choisie : un ancien mois garde son ancien SMIC.
    private var smicThen: Decimal? {
        let kind: ContractKind = contracts.first(where: { $0.uid == request.contractUID })?.kind ?? .autre
        return EmploiContrat.canProposeSmic(kind) ? SmicReference.hourlyGross(on: date, override: smicOverride, calendar: calendar) : nil
    }

    private var date: Date {
        if let picked = pickedDate { return calendar.startOfDay(for: picked) }
        if let line = request.editing { return calendar.startOfDay(for: line.entry.effectiveDate) }
        if let proposed = request.date { return calendar.startOfDay(for: proposed) }
        if request.isSmic && !entries.isEmpty { return PayRateRules.smicStart(entries, contractStart: request.contractStart, calendar: calendar) }
        return PayRateRules.proposedDate(hasRate: !entries.isEmpty, contractStart: request.contractStart, today: Date(), calendar: calendar)
    }

    private var typedGross: Decimal? {
        guard let v = PayCalculator.parseAmount(text), v > 0 else { return nil }
        return unit == .gross ? v : PayCalculator.grossFromNet(net: v, ratio: ratioDecimal)
    }

    /// Ce qui sera enregistré, nil si la saisie ne se lit pas.
    private var pending: [PayRateEntry]? {
        if !isEmpty { return typedGross.map { [PayRateEntry(effectiveDate: date, hourlyGross: $0)] } }
        if unit == .net { return nil }
        if let known = knownRate { return [PayRateEntry(effectiveDate: date, hourlyGross: known)] }
        if smic == nil { return nil }
        return PayRateRules.smicEntries(contractStart: date, override: smicOverride, calendar: calendar)
    }

    private var title: String {
        if request.editing != nil { return "Modifier le taux" }
        return request.isSmic ? "Je suis au SMIC" : "Ajouter un taux"
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: title) {
                rateCard
                dateCard
                smicValues
                if request.isSmic && !isEmpty {
                    PLTCard {
                        Toggle("Garder cette valeur comme SMIC de référence", isOn: $keepAsSmic)
                            .frame(minHeight: 44)
                    }
                }
                if let message = errorMessage {
                    PLTBanner(kind: .error, title: message)
                }
                Button("Enregistrer ce taux") { save() }
                    .buttonStyle(.pltPrimary)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private var placeholder: String {
        guard unit == .gross else { return "0,00" }
        return ArgentFormat.rate(knownRate ?? smic) ?? "0,00"
    }

    private var rateCard: some View {
        PLTCard {
            Text("Taux horaire")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            PLTTextField(placeholder, text: $text)
                .textFieldStyle(.plt)
                .keyboardType(.decimalPad)
                .font(.title3.monospacedDigit())
                .accessibilityLabel("Taux horaire")
            Picker("Unité", selection: $unit) {
                ForEach(PaieRateUnit.allCases) { (u: PaieRateUnit) in
                    Text(u.title).tag(u)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            if unit == .net, let gross = typedGross {
                Text("Estimation : environ \(PaieFormat.rateText(gross, settings: settings)) brut par heure, ratio \(PaieFormat.ratioText(PayPreferences.clampedRatio(netRatioStored)))")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
            if !request.isSmic, unit == .gross, let then = smicThen {
                DOPill(title: "SMIC à cette date, \(PaieFormat.rateText(then, settings: settings))", isOn: (typedGross ?? knownRate) == then) {
                    text = ArgentFormat.rate(then) ?? ""
                }
            }
            if isEmpty && unit == .gross && smic != nil && smicOverride <= 0 { EmploiSmicSource() }
        }
    }

    private var dateCard: some View {
        PLTCard {
            DatePicker("À partir du", selection: Binding<Date>(get: { return date }, set: { (value: Date) in pickedDate = value }),
                       displayedComponents: .date)
                .frame(minHeight: 44)
            PLTTextField("Note (facultatif)", text: $note)
                .textFieldStyle(.plt)
                .accessibilityLabel("Note")
        }
    }

    /// Le SMIC a changé depuis cette date : chaque valeur s'enregistre à la sienne.
    @ViewBuilder
    private var smicValues: some View {
        let list: [PayRateEntry] = pending ?? []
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
        guard let list = pending, !list.isEmpty else {
            errorMessage = "Écris un taux comme 12,51."
            return
        }
        let typedNote: String = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let usesSmic: Bool = request.isSmic || (isEmpty && knownRate == nil)
        let finalNote: String = typedNote.isEmpty && usesSmic ? "SMIC" : typedNote
        let saved: Bool
        if request.isSmic && isEmpty {
            // « Je suis au SMIC » : chaque valeur à sa date, à la place des taux notés depuis.
            saved = PaieTauxActions.apply(PayRateChange(rates: list, restored: nil, start: date, end: nil), note: finalNote,
                                          contractUID: request.contractUID, context: context, undo: undoCenter)
        } else {
            saved = PaieTauxActions.save(list, note: finalNote, editing: request.editing?.rateUID, keepsContractRate: request.editing == nil,
                                         contractUID: request.contractUID, context: context, undo: undoCenter)
        }
        if !saved {
            errorMessage = "Taux pas enregistré, réessaie."
            return
        }
        if request.isSmic && keepAsSmic, let own = typedGross { smicOverride = PayMath.double(own) }
        isClosed = true
        dismiss()
    }
}
