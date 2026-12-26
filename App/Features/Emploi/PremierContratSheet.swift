import SwiftUI
import SwiftData
import UIKit

/// Premier contrat, sur place, depuis n'importe quel écran qui en a besoin : employeur, dates, heures et taux en une feuille.
/// Les valeurs grisées sont celles enregistrées si le champ reste vide.
struct PremierContratSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(PremierContratSheet.firstWork) private var firstWork: [WorkSession]
    @Query(sort: \Place.name) private var places: [Place]
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0

    /// Employeur déjà connu, nil pour en créer un.
    let employer: Employer?
    /// Fiche de paie déjà lue : elle remplit le taux et les heures.
    var payslip: PayslipReading? = nil
    /// Contrat déjà lu : il remplit tout ce qu'il dit.
    var paper: ContractReading? = nil

    @State private var name: String = ""
    @State private var kind: ContractKind = .cdi
    /// Nil tant que tu n'as pas choisi : la première session de taf connue, sinon aujourd'hui.
    @State private var pickedStart: Date? = nil
    @State private var hasEnd: Bool = false
    @State private var endDate: Date = Date()
    @State private var hoursText: String = ""
    @State private var rateText: String = ""
    @State private var errorMessage: String? = nil
    @State private var isClosed: Bool = false
    @State private var isReading: Bool = false
    @State private var slipNote: String? = nil
    @State private var trialEnd: Date? = nil
    /// Convention écrite dans le contrat, gardée si l'employeur n'en a pas.
    @State private var idcc: Int? = nil

    private var calendar: Calendar { return Calendar.current }

    /// Un employeur sans contrat attend déjà le sien : pas de doublon.
    private var known: Employer? {
        return employer ?? employers.first(where: { $0.contracts.isEmpty })
    }

    private var startDate: Date {
        return calendar.startOfDay(for: pickedStart ?? firstWork.first?.startDate ?? Date())
    }

    private static var firstWork: FetchDescriptor<WorkSession> {
        let work: String = ActivityType.work.rawValue
        var query: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.activityRaw == work },
                                                                               sortBy: [SortDescriptor(\.startDate)])
        query.fetchLimit = 1
        return query
    }

    private var showsRate: Bool { return modules.isActive("pay") }

    private var smic: Decimal? {
        guard EmploiContrat.canProposeSmic(kind) else { return nil }
        return SmicReference.resolved(overrideValue: smicOverride > 0 ? smicOverride : nil).hourlyGross
    }

    private var isRateEmpty: Bool { return rateText.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Ton contrat") {
                payslipCard
                employerCard
                datesCard
                payCard
                if let message = errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(palette.danger)
                }
                Button("Enregistrer") { save() }
                    .buttonStyle(.pltPrimary)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private var payslipCard: some View {
        PLTCard {
            PLTSectionHeader(title: "Contrat ou fiche de paie")
            ImageSourceButtons(isBusy: isReading) { (images: [UIImage]) in
                if images.isEmpty { return }
                isReading = true
                Task { @MainActor in
                    let found: WorkPaper = await PayslipPhotoService.readPaper(images)
                    isReading = false
                    switch found {
                    case .payslip(let slip): use(slip)
                    case .contract(let contract): use(contract)
                    }
                }
            }
            if let slipNote = slipNote { ToolNote(slipNote) }
        }
        .onAppear {
            if slipNote != nil { return }
            if let known = paper { use(known) } else if let known = payslip { use(known) }
        }
    }

    private func use(_ found: PayslipReading) {
        if let rate = found.hourlyRate { rateText = String(rate).replacingOccurrences(of: ".", with: ",") }
        if let weekly = found.weeklyHours { hoursText = EmploiFormat.plain(weekly) }
        slipNote = found.hourlyRate == nil ? "Taux illisible sur cette fiche." : "Lu sur la fiche, à vérifier."
    }

    private func use(_ found: ContractReading) {
        if let read = found.kind { kind = read }
        if let employer = found.employer { name = employer }
        if let start = found.start { pickedStart = start }
        if let end = found.end {
            hasEnd = true
            endDate = end
        }
        if let rate = found.hourlyRate { rateText = EmploiFormat.plain(rate) }
        if let weekly = found.weeklyHours { hoursText = EmploiFormat.plain(weekly) }
        trialEnd = found.trialEnd
        idcc = found.idcc ?? found.convention.flatMap { ConventionCatalog.named($0, in: ConventionCatalog.bundled.packs) }?.idcc.flatMap { Int($0) }
        slipNote = found.hasValues ? "Lu sur le contrat, à vérifier." : "Rien de lisible sur ces pages."
    }

    /// Convention lue sur le contrat, montrée avant d'être enregistrée.
    private var readConvention: ConventionPack? {
        guard let code = idcc, (known?.conventionID).map({ $0.isEmpty }) ?? true else { return nil }
        return ConventionCatalog.bundled.packs.first { $0.idcc.flatMap { Int($0) } == code }
    }

    private var employerCard: some View {
        PLTCard {
            PLTTextField(known?.name ?? SetupAutomation.draftEmployerName, text: $name)
                .textInputAutocapitalization(.words)
                .textFieldStyle(.plt)
                .accessibilityLabel("Employeur")
            PLTPickerRow("Type", selection: $kind) {
                ForEach(ContractKind.allCases, id: \.self) { (k: ContractKind) in
                    Text(k.title).tag(k)
                }
            }
            if let pack = readConvention {
                LabeledContent("Convention", value: pack.name)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private var datesCard: some View {
        let start: Binding<Date> = Binding<Date>(get: { return startDate },
                                                 set: { (value: Date) in
                                                     pickedStart = value
                                                     if endDate < value { endDate = defaultEnd(after: value) }
                                                 })
        return PLTCard {
            DatePicker("Début", selection: start, displayedComponents: .date)
                .frame(minHeight: 44)
            Toggle("Date de fin", isOn: $hasEnd)
                .frame(minHeight: 44)
            if hasEnd {
                DatePicker("Fin", selection: $endDate, in: startDate..., displayedComponents: .date)
                    .frame(minHeight: 44)
            }
            if let trial = trialEnd {
                DatePicker("Fin d'essai", selection: Binding<Date>(get: { max(trial, startDate) }, set: { trialEnd = $0 }), in: startDate...,
                           displayedComponents: .date)
                    .frame(minHeight: 44)
            }
        }
        .onChange(of: hasEnd) { if hasEnd && endDate <= Date() { endDate = defaultEnd(after: max(startDate, Date())) } }
    }

    private var payCard: some View {
        PLTCard {
            EmploiChamp(title: "Heures par semaine", placeholder: "À renseigner", text: $hoursText)
            if showsRate {
                EmploiChamp(title: "Taux horaire brut", placeholder: ArgentFormat.rate(smic) ?? "À renseigner",
                            text: $rateText, unit: settings.currency.symbol)
                if isRateEmpty && smic != nil && smicOverride <= 0 { EmploiSmicSource() }
            }
        }
    }

    private func defaultEnd(after date: Date) -> Date {
        return calendar.date(byAdding: .month, value: 3, to: date) ?? date
    }

    // MARK: Enregistrer

    private var hours: Double? {
        if hoursText.trimmingCharacters(in: .whitespaces).isEmpty { return 0 }
        guard let value = EmploiFormat.parseDecimal(hoursText), value > 0, value <= ContractRules.maxPlausibleWeeklyHours else { return nil }
        return value
    }

    /// Taux à enregistrer, nil si la saisie ne se lit pas.
    private var rates: [PayRateEntry]? {
        if !showsRate { return [] }
        if isRateEmpty {
            return smic == nil ? [] : PayRateRules.smicEntries(contractStart: startDate, override: smicOverride, calendar: calendar)
        }
        guard let value = PayCalculator.parseAmount(rateText), value > 0 else { return nil }
        return [PayRateEntry(effectiveDate: startDate, hourlyGross: value)]
    }

    private func save() {
        if isClosed { return }
        guard let weekly = hours else {
            errorMessage = "Vérifie les heures par semaine."
            return
        }
        guard let entries = rates else {
            errorMessage = "Écris un taux comme 12,51."
            return
        }
        let end: Date? = hasEnd ? calendar.startOfDay(for: endDate) : nil
        if let last = end, last < startDate {
            errorMessage = ContractIssue.endBeforeStart.message
            return
        }
        let typed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldName: String? = known?.name
        let isNewEmployer: Bool = known == nil
        let target: Employer
        if let existing = known {
            target = existing
            if !typed.isEmpty { target.name = typed }
        } else {
            target = Employer(name: typed.isEmpty ? SetupAutomation.draftEmployerName : typed)
            target.colorHex = "work"
            context.insert(target)
        }
        if let code = idcc, target.conventionID == nil { target.conventionID = String(code) }
        let contract: Contract = Contract(kind: kind, startDate: startDate, endDate: end, weeklyHours: weekly, employer: nil)
        let work: [Place] = places.filter { (p: Place) -> Bool in p.type == .taf }
        if work.count == 1 { contract.placeUIDs = work.map { $0.uid } }
        contract.trialEndDate = trialEnd.map { calendar.startOfDay(for: max($0, startDate)) }
        context.insert(contract)
        contract.employer = target
        for entry in entries {
            context.insert(PayRate(contractUID: contract.uid, effectiveDate: entry.effectiveDate, hourlyGross: PayMath.double(entry.hourlyGross),
                                   note: isRateEmpty ? "SMIC" : ""))
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            errorMessage = "Contrat pas enregistré, réessaie."
            return
        }
        isClosed = true
        if !modules.isActive("employment") { modules.setEnabled("employment", true) }
        registerUndo(contractUID: contract.uid, employerUID: target.uid, isNewEmployer: isNewEmployer, oldName: oldName)
        dismiss()
    }

    private func registerUndo(contractUID: UUID, employerUID: UUID, isNewEmployer: Bool, oldName: String?) {
        let store: ModelContext = context
        undoCenter?.register(message: "Contrat ajouté") {
            let rates: [PayRate] = (try? store.fetch(FetchDescriptor<PayRate>())) ?? []
            for rate in rates where rate.contractUID == contractUID { store.delete(rate) }
            let contracts: [Contract] = (try? store.fetch(FetchDescriptor<Contract>())) ?? []
            for contract in contracts where contract.uid == contractUID { store.delete(contract) }
            let all: [Employer] = (try? store.fetch(FetchDescriptor<Employer>())) ?? []
            if let saved = all.first(where: { $0.uid == employerUID }) {
                if isNewEmployer {
                    store.delete(saved)
                } else if let old = oldName {
                    saved.name = old
                }
            }
            store.saveOrReport()
        }
    }
}
