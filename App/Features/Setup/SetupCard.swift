import SwiftUI
import SwiftData

/// Où en est la configuration, avec de quoi agir : lu par l'Accueil.
@MainActor
struct SetupSnapshot {
    let steps: [SetupStep]
    let progress: SetupProgress
    /// Première étape pas finie : l'action principale du premier jour.
    let next: SetupStep?
    /// Faux quand tout est fait, ou après « Plus tard » (revient si une permission se bloque ensuite).
    let isShown: Bool
    /// Valeur de chaque étape, à droite de sa ligne.
    let values: [SetupStepID: String]
    let perform: (SetupStep) -> Void
    let dismiss: () -> Void

    /// Localisation refusée ou insuffisante : iOS ne redemande pas, il faut passer par Réglages.
    var blockedLocation: SetupStep? {
        return steps.first(where: { $0.id == .location && $0.status == .blocked })
    }

    /// Libellé court du bouton d'une étape.
    static func actionTitle(_ step: SetupStep) -> String {
        if step.action == .openSystemSettings { return "Ouvrir Réglages" }
        if step.action == .createEmployerDraft || step.action == .openEmployment {
            return step.id == .contractHours && step.status == .todo ? "Ajouter tes heures" : "Ajouter ton contrat"
        }
        switch step.id {
        case .location: return "Autoriser la localisation"
        case .notifications: return "Autoriser les notifications"
        case .firstPlace: return "Ajouter ton lieu de taf"
        case .employer: return "Ajouter ton contrat"
        case .payRate: return "Ajouter ton taux"
        case .planning: return "Importer ton planning"
        case .contractHours: return "Ajouter tes heures"
        }
    }
}

/// Lit l'état réel de la configuration, le donne à `content`, et porte les feuilles et écrans que les étapes ouvrent.
@MainActor
struct SetupReader<Content: View>: View {
    private enum Sheet: Identifiable {
        case place
        case contract
        case rate(PaieRateFormRequest)

        var id: String {
            switch self {
            case .place: return "place"
            case .contract: return "contract"
            case .rate(let request): return request.id.uuidString
            }
        }
    }

    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase

    @Query private var places: [Place]
    @Query private var employers: [Employer]
    @Query private var contracts: [Contract]
    @Query private var payRates: [PayRate]
    @Query private var shifts: [PlannedShift]
    @Query private var sessions: [WorkSession]

    @State private var capabilities: CapabilityService = CapabilityService()
    @State private var permissions: PermissionRequester = PermissionRequester()
    @State private var automation: SetupAutomation = SetupAutomation()
    @State private var destination: SetupDestination? = nil
    @State private var sheet: Sheet? = nil
    /// Incrémenté après « Plus tard » pour relire UserDefaults.
    @State private var refreshToken: Int = 0

    private let content: (SetupSnapshot) -> Content

    init(@ViewBuilder content: @escaping (SetupSnapshot) -> Content) {
        self.content = content
    }

    var body: some View {
        content(snapshot)
            .onAppear { capabilities.refresh() }
            .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
                if phase == .active { capabilities.refresh() }
            }
            .navigationDestination(item: $destination) { (dest: SetupDestination) in
                destinationView(dest)
            }
            .sheet(item: $sheet) { (shown: Sheet) in
                sheetView(shown)
            }
    }

    @ViewBuilder
    private func destinationView(_ dest: SetupDestination) -> some View {
        switch dest {
        case .employment: EmploiView()
        case .pay: PaieView()
        case .planningImport: PlanningImportView()
        case .contractHours: ContratHeuresView()
        }
    }

    @ViewBuilder
    private func sheetView(_ shown: Sheet) -> some View {
        switch shown {
        case .place: LieuAjoutView(locateOnOpen: canLocate, initialType: .taf)
        case .contract: SetupContractSheet(contract: contracts.first)
        case .rate(let request): PaieTauxFormView(request: request)
        }
    }

    private var canLocate: Bool {
        return capabilities.location == .always || capabilities.location == .whenInUse
    }

    private var snapshot: SetupSnapshot {
        let facts: SetupFacts = SetupFactsBuilder.facts(capabilities: capabilities, modules: modules, places: places,
                                                        employers: employers, contracts: contracts, payRates: payRates,
                                                        shifts: shifts, sessionCount: sessions.count)
        let steps: [SetupStep] = SetupChecklist.applicableSteps(for: facts)
        let dismissal: SetupDismissal = SetupDismissal()
        let dismissed: Bool = refreshToken >= 0 && dismissal.isDismissed
        var values: [SetupStepID: String] = [:]
        for step in steps { values[step.id] = value(step.id) }
        return SetupSnapshot(steps: steps,
                             progress: SetupChecklist.progress(of: steps),
                             next: SetupChecklist.nextStep(in: steps),
                             isShown: SetupChecklist.shouldShowCard(steps: steps, isDismissed: dismissed, dismissedBlockedIDs: dismissal.blockedIDs),
                             values: values,
                             perform: { (step: SetupStep) in perform(step) },
                             dismiss: {
                                 SetupDismissal().dismiss(blockedIDs: SetupChecklist.blockedPermissionIDs(in: steps))
                                 refreshToken += 1
                             })
    }

    // MARK: Valeurs affichées

    private func value(_ id: SetupStepID) -> String {
        switch id {
        case .location:
            switch capabilities.location {
            case .always: return "Toujours"
            case .whenInUse: return "App ouverte"
            case .denied, .restricted: return "Refusée"
            case .notDetermined: return "À autoriser"
            }
        case .notifications:
            switch capabilities.notifications {
            case .allowed, .provisional: return "Autorisées"
            case .denied: return "Refusées"
            case .notDetermined: return "À autoriser"
            }
        case .firstPlace:
            return places.first(where: { $0.type == .taf })?.name ?? "Aucun"
        case .employer:
            return contracts.isEmpty ? "Aucun" : (employers.first?.name ?? "Aucun")
        case .payRate:
            let known: Double? = payRates.max(by: { $0.effectiveDate < $1.effectiveDate })?.hourlyGross
            return known.map { settings.formatMoney($0) } ?? "Aucun"
        case .planning:
            return shifts.isEmpty ? "Aucun" : DonneesText.plural(shifts.count, "créneau", "créneaux")
        case .contractHours:
            let hours: Double = contracts.map { $0.weeklyHours }.max() ?? 0
            let minutes: Int = Int(((hours > 0 ? hours : SetupContractSheet.usualHours) * 60).rounded())
            return ContractHoursText.hours(minutes)
        }
    }

    // MARK: Actions

    private func perform(_ step: SetupStep) {
        guard let action = step.action else { return }
        switch action {
        case .requestLocation:
            Task { @MainActor in
                await automation.requestLocation(permissions: permissions, capabilities: capabilities)
            }
        case .requestNotifications:
            Task { @MainActor in
                await automation.requestNotifications(permissions: permissions, capabilities: capabilities)
            }
        case .openSystemSettings:
            permissions.openSystemSettings()
        case .createFirstPlace:
            sheet = .place
        case .createEmployerDraft:
            sheet = .contract
        case .openEmployment:
            if contracts.isEmpty { destination = .employment } else { sheet = .contract }
        case .openPay:
            if let contract = contracts.first {
                sheet = .rate(PaieRateFormRequest(contractUID: contract.uid, contractStart: contract.startDate, isSmic: false))
            } else {
                destination = .pay
            }
        case .openPlanningImport:
            destination = .planningImport
        case .openContractHours:
            destination = .contractHours
        }
    }
}

/// « À régler » : toute la configuration en une liste, le premier jour. Les valeurs par défaut sont en grisé.
struct SetupChecklistCard: View {
    let setup: SetupSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "À régler", actionTitle: "Plus tard", action: setup.dismiss)
            PLTListGroup {
                ForEach(setup.steps, id: \.id) { (step: SetupStep) in
                    row(step)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ step: SetupStep) -> some View {
        let isLast: Bool = step.id == setup.steps.last?.id
        if step.status == .done {
            PLTRow(symbol: "checkmark", tone: .accent, title: step.title, value: setup.values[step.id], showsSeparator: !isLast)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Réglé")
        } else {
            let isRefused: Bool = step.status == .blocked && step.id.isPermission
            PLTRow(symbol: isRefused ? "exclamationmark.triangle" : SetupChecklistCard.symbol(step.id),
                   tone: isRefused ? .danger : .neutral,
                   title: step.title,
                   value: isRefused ? "Ouvrir Réglages" : setup.values[step.id],
                   showsChevron: true,
                   showsSeparator: !isLast,
                   isValuePlaceholder: !isRefused,
                   action: { setup.perform(step) })
                .accessibilityHint(SetupSnapshot.actionTitle(step))
        }
    }

    private static func symbol(_ id: SetupStepID) -> String {
        switch id {
        case .location: return "location"
        case .notifications: return "bell"
        case .firstPlace: return "mappin.and.ellipse"
        case .employer: return "doc.text"
        case .payRate: return "eurosign"
        case .planning: return "calendar"
        case .contractHours: return "clock"
        }
    }
}

/// Après le premier jour : une ou deux lignes à poser dans une liste de l'Accueil.
/// « Plus tard » reste dans le menu d'un appui long.
struct SetupCard: View {
    let setup: SetupSnapshot
    /// Trait sous la dernière ligne, quand d'autres suivent dans la même liste.
    var showsSeparator: Bool = false

    var body: some View {
        let others: SetupStep? = setup.steps.first(where: { $0.id != .location && ($0.status == .todo || $0.status == .blocked) })
        if setup.isShown {
            if let step = setup.blockedLocation {
                PLTRow(symbol: "location.slash",
                       tone: .danger,
                       title: setup.values[.location] == "Refusée" ? "Localisation refusée" : "Localisation limitée",
                       value: "Ouvrir Réglages",
                       showsChevron: true,
                       showsSeparator: showsSeparator || others != nil,
                       action: { setup.perform(step) })
                    .modifier(SetupLaterMenu(dismiss: setup.dismiss))
            }
            if let step = pendingRow(others) {
                NavigationLink {
                    SetupAssistantView()
                } label: {
                    PLTRow(symbol: "checklist", title: step.title, subtitle: "Configuration, \(setup.progress.text)",
                           showsChevron: true, showsSeparator: showsSeparator)
                }
                .buttonStyle(.plain)
                .modifier(SetupLaterMenu(dismiss: setup.dismiss))
            }
        }
    }

    /// La localisation jamais demandée passe par l'assistant, comme les autres étapes.
    private func pendingRow(_ others: SetupStep?) -> SetupStep? {
        if let next = setup.next, next.id == .location, next.status == .todo { return next }
        return others
    }
}

private struct SetupLaterMenu: ViewModifier {
    let dismiss: () -> Void

    func body(content: Content) -> some View {
        content
            .contextMenu { Button("Plus tard", action: dismiss) }
            .accessibilityAction(named: "Plus tard", dismiss)
    }
}

/// Contrat en une feuille : employeur, type, heures. Les valeurs par défaut sont en grisé, « OK » les confirme.
@MainActor
struct SetupContractSheet: View {
    /// Durée légale à temps plein, montrée en grisé tant que rien n'est saisi.
    static let usualHours: Double = Double(HorNoticeLaw.fullTimeWeeklyHours)

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    /// Contrat à compléter, nil pour en créer un.
    let contract: Contract?

    @State private var name: String = ""
    @State private var kind: ContractKind = .cdi
    @State private var hours: String = ""
    @State private var error: String? = nil

    private var knownHours: Double {
        guard let known = contract?.weeklyHours, known > 0 else { return SetupContractSheet.usualHours }
        return known
    }

    private var knownName: String {
        guard let known = contract?.employer?.name, !known.isEmpty else { return SetupAutomation.draftEmployerName }
        return known
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Ton contrat") {
                PLTCard {
                    field("Employeur") {
                        PLTTextField(knownName, text: $name)
                            .textInputAutocapitalization(.words)
                    }
                    if contract == nil {
                        Picker("Type de contrat", selection: $kind) {
                            Text("CDI").tag(ContractKind.cdi)
                            Text("CDD").tag(ContractKind.cdd)
                        }
                        .pickerStyle(.segmented)
                        .frame(minHeight: 44)
                    }
                    field("Heures par semaine") {
                        PLTTextField(SetupContractSheet.text(knownHours), text: $hours)
                            .keyboardType(.decimalPad)
                    }
                    if let message = error {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(palette.danger)
                    }
                }
                Button("OK") { save() }
                    .buttonStyle(.pltPrimary)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .onChange(of: hours) { error = hours.isEmpty || parsedHours != nil ? nil : "Vérifie les heures par semaine." }
        }
        .presentationDetents([.medium, .large])
    }

    private func field<Field: View>(_ label: String, @ViewBuilder content: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            content()
                .textFieldStyle(.plt)
                .accessibilityLabel(label)
        }
    }

    private static func text(_ hours: Double) -> String {
        return hours.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "fr_FR")))
    }

    /// Heures saisies, ou la valeur grisée si le champ est vide. Nil si la saisie ne tient pas debout.
    private var parsedHours: Double? {
        let typed: String = hours.trimmingCharacters(in: CharacterSet.whitespaces)
        if typed.isEmpty { return knownHours }
        guard let amount = PayCalculator.parseAmount(typed) else { return nil }
        let value: Double = PayMath.double(amount)
        return value > 0 && value <= ContractRules.maxPlausibleWeeklyHours ? value : nil
    }

    private func save() {
        guard let weekly = parsedHours else {
            error = "Vérifie les heures par semaine."
            return
        }
        if let known = contract {
            error = update(known, weekly: weekly)
        } else {
            error = create(weekly: weekly)
        }
        if error == nil { dismiss() }
    }

    private func update(_ contract: Contract, weekly: Double) -> String? {
        let before: (hours: Double, name: String?) = (contract.weeklyHours, contract.employer?.name)
        let cleaned: String = PlaceRules.cleanedName(name)
        contract.weeklyHours = weekly
        if !cleaned.isEmpty { contract.employer?.name = cleaned }
        do {
            try context.save()
        } catch {
            contract.weeklyHours = before.hours
            if let old = before.name { contract.employer?.name = old }
            return "Impossible d'enregistrer le contrat. Réessaie."
        }
        let uid: UUID = contract.uid
        let store: ModelContext = context
        undoCenter?.register(message: "Contrat enregistré") {
            let all: [Contract] = (try? store.fetch(FetchDescriptor<Contract>())) ?? []
            guard let saved = all.first(where: { $0.uid == uid }) else { return }
            saved.weeklyHours = before.hours
            if let old = before.name { saved.employer?.name = old }
            store.saveOrReport()
        }
        return nil
    }

    private func create(weekly: Double) -> String? {
        let automation: SetupAutomation = SetupAutomation()
        automation.createEmployerAndContract(modules: modules, context: context, undo: nil)
        guard let uid = automation.draftContractUID else { return "Impossible de créer le contrat. Réessaie." }
        let all: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        guard let employer = all.first(where: { $0.uid == uid })?.employer else { return "Impossible de créer le contrat. Réessaie." }
        let created: SetupCreated = SetupCreated(employerUIDs: [employer.uid])
        if let message = automation.confirmContract(kind: kind, weeklyHoursText: String(weekly), employerName: name, context: context) {
            SetupAutomation.rollback(created, modules: modules, context: context)
            return message
        }
        let store: ModelContext = context
        let active: ModuleStore = modules
        undoCenter?.register(message: "Contrat ajouté") {
            SetupAutomation.rollback(created, modules: active, context: store)
        }
        return nil
    }
}
