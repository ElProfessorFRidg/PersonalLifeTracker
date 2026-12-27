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
    /// Quand tout est fait.
    let completionMessage: String
    let perform: (SetupStep) -> Void
    /// Ouvre une étape après l'autre. Fermer une feuille sans répondre arrête tout.
    let performAll: () -> Void
    let dismiss: () -> Void

    /// Localisation refusée ou insuffisante : iOS ne redemande pas, il faut passer par Réglages.
    var blockedLocation: SetupStep? {
        return steps.first(where: { $0.id == .location && $0.status == .blocked })
    }

    /// Libellé court du bouton d'une étape.
    static func actionTitle(_ step: SetupStep) -> String {
        guard let action = step.action else { return step.title }
        switch action {
        case .requestLocation: return "Autoriser la localisation"
        case .requestAlways: return "Passer à « Toujours »"
        case .requestNotifications: return "Autoriser les notifications"
        case .openSystemSettings: return "Réglages de l'iPhone"
        case .createFirstPlace: return "Ajouter ton lieu de taf"
        case .addPlaces: return "Ajouter un lieu"
        case .createEmployerDraft: return "Ajouter ton contrat"
        case .openEmployment: return step.id == .contractHours && step.status == .todo ? "Ajouter tes heures" : "Ajouter ton contrat"
        case .openPay: return "Ajouter ton taux"
        case .openPlanningImport: return "Importer ton planning"
        }
    }
}

/// Écrans poussés par une étape. Le reste s'ouvre en feuille.
enum SetupDestination: Hashable {
    case pay
    case planningImport
}

/// Lit l'état réel de la configuration, le donne à `content`, et porte les feuilles et écrans que les étapes ouvrent.
@MainActor
struct SetupReader<Content: View>: View {
    private enum Sheet: Identifiable {
        case location
        case notifications
        case workPlace
        case places
        case contract
        case rate(PaieRateFormRequest)

        var id: String {
            switch self {
            case .location: return "location"
            case .notifications: return "notifications"
            case .workPlace: return "workPlace"
            case .places: return "places"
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
    /// Savoir qu'il y en a une suffit.
    @Query(FetchDescriptor<WorkSession>.latest(1)) private var sessions: [WorkSession]

    @State private var capabilities: CapabilityService = CapabilityService()
    @State private var permissions: PermissionRequester = PermissionRequester()
    @State private var destination: SetupDestination? = nil
    @State private var sheet: Sheet? = nil
    /// Étape ouverte, et celles qui attendent leur tour après « Tout configurer ».
    @State private var current: SetupStepID? = nil
    @State private var queue: [SetupStepID] = []
    /// L'écran d'explication a reçu une réponse, même « Plus tard » : on passe à la suite.
    @State private var hasAnswered: Bool = false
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
            .onChange(of: permissions.location) { (_: LocationAccessLevel, _: LocationAccessLevel) in
                capabilities.refresh()
            }
            .navigationDestination(item: $destination) { (dest: SetupDestination) in
                destinationView(dest)
            }
            .sheet(item: $sheet, onDismiss: { sheetClosed() }) { (shown: Sheet) in
                sheetView(shown)
            }
    }

    @ViewBuilder
    private func destinationView(_ dest: SetupDestination) -> some View {
        switch dest {
        case .pay: PaieView()
        case .planningImport: PlanningImportView()
        }
    }

    @ViewBuilder
    private func sheetView(_ shown: Sheet) -> some View {
        switch shown {
        case .location:
            SetupStepSheet { OnboardingLocationStep(permissions: permissions, onContinue: { answer(shown) }) }
        case .notifications:
            SetupStepSheet { OnboardingNotificationsStep(permissions: permissions, onContinue: { answer(shown) }) }
        case .workPlace:
            SetupStepSheet { OnboardingPlacePage(slot: .work, permissions: permissions, onDone: { answer(shown) }) }
        case .places:
            SetupPlacesSheet(permissions: permissions, onDone: { answer(shown) })
        case .contract:
            if let known = contracts.first {
                SetupContractSheet(contract: known)
            } else {
                PremierContratSheet(employer: employers.first)
            }
        case .rate(let request): PaieTauxFormView(request: request)
        }
    }

    /// Une réponse tardive d'une feuille déjà fermée ne ferme pas la suivante.
    private func answer(_ shown: Sheet) {
        guard sheet?.id == shown.id else { return }
        hasAnswered = true
        sheet = nil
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
                             completionMessage: SetupChecklist.completionMessage(for: facts),
                             perform: { (step: SetupStep) in
                                 queue = []
                                 perform(step)
                             },
                             performAll: {
                                 queue = steps.filter { SetupReader.isPending($0) }.map { $0.id }
                                 performNext()
                             },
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
            case .always: return capabilities.hasPreciseLocation == false ? "Approximative" : "Toujours"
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
            let known: [OnboardingPlaceSlot: Place] = OnboardingPlaces.bySlot(places)
            if let taf = known[.work] { return taf.name }
            return modules.isActive("employment") ? "Aucun" : (places.first?.name ?? "Aucun")
        case .employer:
            return contracts.isEmpty ? "Aucun" : (employers.first?.name ?? "Aucun")
        case .payRate:
            let known: Double? = payRates.max(by: { $0.effectiveDate < $1.effectiveDate })?.hourlyGross
            return known.map { settings.formatMoney($0) } ?? "Aucun"
        case .planning:
            return shifts.isEmpty ? "Aucun" : DonneesText.plural(shifts.count, "créneau", "créneaux")
        case .contractHours:
            let hours: Double = contracts.map { $0.weeklyHours }.max() ?? 0
            return hours > 0 ? ContractHoursText.hours(Int((hours * 60).rounded())) : "Aucune"
        }
    }

    // MARK: Actions

    private static func isPending(_ step: SetupStep) -> Bool {
        return step.status == .todo || step.status == .blocked
    }

    /// Les autorisations passent toujours par l'écran qui explique : la fenêtre d'iOS ne s'ouvre qu'avec son bouton.
    private func perform(_ step: SetupStep) {
        guard let action = step.action else { return }
        current = step.id
        hasAnswered = false
        switch action {
        case .requestLocation, .requestAlways:
            sheet = .location
        case .requestNotifications:
            sheet = .notifications
        case .openSystemSettings:
            permissions.openSystemSettings()
        case .createFirstPlace:
            sheet = .workPlace
        case .addPlaces:
            sheet = .places
        case .createEmployerDraft, .openEmployment:
            sheet = .contract
        case .openPay:
            if let contract = contracts.first {
                sheet = .rate(PaieRateFormRequest(contractUID: contract.uid, contractStart: contract.startDate, isSmic: false))
            } else {
                destination = .pay
            }
        case .openPlanningImport:
            destination = .planningImport
        }
    }

    /// Prochaine étape de « Tout configurer », relue à jour : le contrat saisi règle aussi les heures.
    private func performNext() {
        let steps: [SetupStep] = snapshot.steps
        while !queue.isEmpty {
            let id: SetupStepID = queue.removeFirst()
            guard let step = steps.first(where: { $0.id == id }), SetupReader.isPending(step) else { continue }
            if step.action == .openSystemSettings {
                // L'écran dit ce qui bloque avant d'envoyer dans Réglages.
                current = step.id
                hasAnswered = false
                sheet = step.id == .location ? .location : .notifications
            } else {
                perform(step)
            }
            if destination != nil { queue = [] }
            return
        }
    }

    private func sheetClosed() {
        capabilities.refresh()
        let isDone: Bool = snapshot.steps.first(where: { $0.id == current })?.status == .done
        if hasAnswered || isDone { performNext() } else { queue = [] }
    }
}

/// Une étape de l'onboarding, en feuille.
struct SetupStepSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                }
        }
    }
}

/// Les trois lieux de l'onboarding, chacun sur sa fiche.
private struct SetupPlacesSheet: View {
    @State private var path: [OnboardingPlaceSlot] = []
    let permissions: PermissionRequester
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $path) {
            OnboardingPlacesStep(homeWasAsked: false, onOpen: { (slot: OnboardingPlaceSlot) in if path.isEmpty { path = [slot] } },
                                 onContinue: onDone)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                }
                .navigationDestination(for: OnboardingPlaceSlot.self) { (slot: OnboardingPlaceSlot) in
                    OnboardingPlacePage(slot: slot, permissions: permissions, onDone: { path = [] })
                        .navigationBarTitleDisplayMode(.inline)
                }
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
                    SetupStepRow(setup: setup, step: step, showsSeparator: step.id != setup.steps.last?.id)
                }
            }
        }
    }
}

/// Une étape : sa valeur quand c'est réglé, sinon toute la ligne ouvre l'écran qui la règle.
struct SetupStepRow: View {
    let setup: SetupSnapshot
    let step: SetupStep
    let showsSeparator: Bool

    var body: some View {
        if step.status == .done {
            PLTRow(symbol: "checkmark", tone: .accent, title: step.title, value: setup.values[step.id], showsSeparator: showsSeparator)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Réglé")
        } else {
            let isBlocked: Bool = step.status == .blocked
            let isRefused: Bool = isBlocked && step.id.isPermission
            PLTRow(symbol: isRefused ? "exclamationmark.triangle" : SetupStepRow.symbol(step.id),
                   tone: isRefused ? .danger : .neutral,
                   title: step.title,
                   subtitle: isBlocked && !isRefused ? step.why : nil,
                   value: isRefused ? "Réglages de l'iPhone" : setup.values[step.id],
                   showsChevron: true,
                   showsSeparator: showsSeparator,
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
/// Une croix pour plus tard.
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
                       value: "Réglages de l'iPhone",
                       showsChevron: true,
                       showsSeparator: showsSeparator || others != nil,
                       action: { setup.perform(step) })
                    .modifier(SetupLaterMenu(dismiss: setup.dismiss))
            }
            if let step = pendingRow(others) {
                HStack(spacing: 0) {
                    NavigationLink {
                        SetupAssistantView()
                    } label: {
                        PLTRow(symbol: "checklist", title: step.title, subtitle: "Configuration, \(setup.progress.text)",
                               showsChevron: true, showsSeparator: showsSeparator)
                    }
                    .buttonStyle(.plain)
                    PLTIconButton(systemName: "xmark", label: "Plus tard", action: setup.dismiss)
                        .padding(.trailing, Theme.Spacing.xs)
                }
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    /// Contrat à compléter. Le premier se crée dans PremierContratSheet.
    let contract: Contract

    @State private var name: String = ""
    @State private var hours: String = ""
    @State private var error: String? = nil

    private var knownHours: Double? { return contract.weeklyHours > 0 ? contract.weeklyHours : nil }

    private var knownName: String {
        guard let known = contract.employer?.name, !known.isEmpty else { return SetupAutomation.draftEmployerName }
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
                    field("Heures par semaine") {
                        PLTTextField(knownHours.map { SetupContractSheet.text($0) } ?? "À renseigner", text: $hours)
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
        error = update(contract, weekly: weekly)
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
}
