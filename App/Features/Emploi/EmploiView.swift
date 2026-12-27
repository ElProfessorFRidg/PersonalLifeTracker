import SwiftUI
import SwiftData

/// Ce que la feuille de contrat doit ouvrir : modification d'un contrat, création, ou création pré-remplie.
struct ContratRoute: Identifiable {
    let id: UUID = UUID()
    let contract: Contract?
    let draft: ContractDraft?
    /// Où se passe le nouveau contrat, si le planning le dit.
    var places: Set<UUID>? = nil
}

/// Emploi (sections 18 et 19). Poussé depuis Réglages. Prototype : design/prototype/src/screens/50_emploi.html.
/// Tout est optionnel : sans ce module, le noyau suit les heures comme avant.
struct EmploiView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @Query(sort: \Employer.createdAt) private var employers: [Employer]

    @State private var showNewEmployer: Bool = false
    @State private var showFirstContract: Bool = false

    var body: some View {
        page
        .sheet(isPresented: $showNewEmployer) {
            EmployeurEditView(employer: nil)
        }
        .sheet(isPresented: $showFirstContract) {
            PremierContratSheet(employer: nil)
        }
    }

    @ViewBuilder
    private var page: some View {
        if !modules.isActive("employment") {
            PLTScreen(title: "Emploi") { disabledContent }
        } else if let lead = EmploiContrat.lead(employers, calendar: Calendar.current) {
            FonctionPage(title: "Emploi", hero: {
                EmploiHero(employer: lead)
            }, content: {
                EmployerBlock(employer: lead, isLead: true)
                SmartStrip(spot: .contract)
                ForEach(employers.filter { $0.uid != lead.uid }) { (employer: Employer) in
                    EmployerBlock(employer: employer, isLead: false)
                }
                if hasLinks { linksGroup }
                ToolGroup(spot: .contract)
                Button("Ajouter un autre employeur") { showNewEmployer = true }
                    .buttonStyle(.pltSecondary)
            })
        } else {
            PLTScreen(title: "Emploi") {
                PLTEmptyState(symbol: "briefcase",
                              title: "Aucun contrat",
                              actionTitle: "Ajouter mon contrat",
                              action: { showFirstContract = true })
                if hasLinks { linksGroup }
            }
        }
    }

    // MARK: Module activé

    private var hasLinks: Bool {
        return modules.isActive("contract_hours") || modules.isActive("leave") || modules.isActive("pay")
    }

    private var linksGroup: some View {
        FactsReader { (facts: AppFacts) in
            links(ToolGroup.values(of: ["contract_hours", "leave", "pay"], facts: facts, modules: modules, settings: settings))
        }
    }

    private func links(_ values: [String: String]) -> some View {
        PLTListGroup {
            if modules.isActive("contract_hours") {
                link(symbol: "clock", title: "Heures du contrat", value: values["contract_hours"], isLast: !modules.isActive("leave") && !modules.isActive("pay")) { ContratHeuresView() }
            }
            if modules.isActive("leave") {
                link(symbol: "sun.max", title: "Congés", value: values["leave"], isLast: !modules.isActive("pay")) { CongesView() }
            }
            if modules.isActive("pay") {
                link(symbol: "eurosign.circle", title: "Paie", value: values["pay"], isLast: true) { PaieView() }
            }
        }
    }

    private func link<Destination: View>(symbol: String, title: String, value: String?, isLast: Bool,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            PLTRow(symbol: symbol, title: title, value: value, showsChevron: true, showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
    }

    // MARK: Module désactivé

    private var disabledContent: some View {
        PLTEmptyState(symbol: "briefcase",
                      title: "Emploi est désactivé",
                      actionTitle: "Activer Emploi",
                      action: { modules.setEnabled("employment", true) })
    }
}

/// Tête d'Emploi : les heures du contrat en grand, puis le temps qu'il reste.
private struct EmploiHero: View {
    let employer: Employer

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        if let c = EmploiContrat.current(of: employer, calendar: calendar) {
            ReponseHero(label: employer.name, value: EmploiContrat.hours(c),
                        note: "par semaine, \(c.kind.title), \(EmploiContrat.status(c, calendar: calendar).title.lowercased())")
            if let end = c.endDate, !EmploiContrat.goesOn(c, calendar: calendar) { countdown(c, end: end) }
        } else {
            ReponseHero(label: employer.name, value: "Pas encore de contrat")
        }
    }

    @ViewBuilder
    private func countdown(_ c: Contract, end: Date) -> some View {
        let text: String = ContractRules.countdownText(kind: c.kind, end: end, now: Date(), calendar: calendar) ?? ""
        let ratio: Double = ContractRules.progress(start: c.startDate, end: end, now: Date(), calendar: calendar) ?? 0
        PLTProgressTrack(fraction: ratio, tone: EmployerColorChoice.tone(forKey: employer.colorHex),
                         summary: "Avancement du contrat, \(Int((ratio * 100).rounded())) pour cent")
        PLTHeroCaption(text + ", le \(EmploiFormat.shortDate(end))")
    }
}

// MARK: - Un employeur et son contrat

private struct EmployerBlock: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(ContractEndedAnswers.key) private var finishedRaw: String = ""
    @Query(sort: \PayRate.effectiveDate) private var payRates: [PayRate]

    let employer: Employer
    /// Vrai pour l'employeur déjà en tête d'écran : pas de carte en double.
    let isLead: Bool

    @State private var route: ContratRoute? = nil
    @State private var showEditEmployer: Bool = false
    @State private var showFirstContract: Bool = false
    @State private var rateRequest: PaieRateFormRequest? = nil
    @State private var showChecklist: Bool = false
    @State private var checkedCount: Int = 0

    private var calendar: Calendar { return Calendar.current }

    private var sortedContracts: [Contract] {
        return employer.contracts.sorted { (a: Contract, b: Contract) -> Bool in
            return a.startDate > b.startDate
        }
    }

    private var current: Contract? { return EmploiContrat.current(of: employer, calendar: calendar) }

    private var otherContracts: [Contract] {
        let currentUID: UUID? = current?.uid
        return sortedContracts.filter { (c: Contract) -> Bool in c.uid != currentUID }
    }

    private func status(of c: Contract) -> ContractStatus { return EmploiContrat.status(c, calendar: calendar) }

    private func draft(of c: Contract) -> ContractDraft {
        return ContractDraft(kind: c.kind, startDate: c.startDate, endDate: c.endDate, weeklyHours: c.weeklyHours,
                             hourlyGrossRate: currentRate(c).map { PayMath.double($0) })
    }

    private func currentRate(_ c: Contract) -> Decimal? {
        return PaieData.currentRate(contract: c, payRates: payRates)?.hourlyGross
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            employerSection
            if let c = current {
                continuation(c)
                contractSection(c)
                endSection(c)
                if !otherContracts.isEmpty {
                    othersSection
                }
            }
        }
        .sheet(item: $route) { (r: ContratRoute) in
            ContratEditView(employer: employer, contract: r.contract, draft: r.draft, places: r.places)
        }
        .sheet(isPresented: $showEditEmployer) {
            EmployeurEditView(employer: employer)
        }
        .sheet(isPresented: $showFirstContract) {
            PremierContratSheet(employer: employer)
        }
        .sheet(item: $rateRequest) { (request: PaieRateFormRequest) in
            PaieTauxFormView(request: request)
        }
        .sheet(isPresented: $showChecklist, onDismiss: { refreshChecked() }) {
            if let c = current {
                FinContratChecklistSheet(contractUID: c.uid)
            }
        }
        .onAppear { refreshChecked() }
    }

    private func refreshChecked() {
        if let c = current {
            checkedCount = ContractRules.checklistDoneCount(checkedIDs: EndChecklistStore.checked(for: c.uid))
        } else {
            checkedCount = 0
        }
    }

    // MARK: Employeur et décompte

    private var employerSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if isLead {
                PLTSectionHeader(title: "Ton employeur")
                PLTListGroup {
                    PLTRow(symbol: "building.2", tone: .neutral, title: employer.name, showsChevron: true, showsSeparator: false, action: { showEditEmployer = true })
                }
            } else {
                PLTSectionHeader(title: employer.name, actionTitle: "Modifier", action: { showEditEmployer = true })
            }
            if let c = current {
                if isLead {
                    if let trial = trialText(c, now: Date()) { CTNote(text: trial) }
                } else {
                    employerCard(c)
                }
            } else {
                PLTEmptyState(symbol: "doc.text",
                              title: "Pas encore de contrat",
                              actionTitle: "Ajouter mon contrat",
                              action: { showFirstContract = true })
            }
        }
    }

    private func employerCard(_ c: Contract) -> some View {
        let st: ContractStatus = status(of: c)
        let now: Date = Date()
        let tone: PLTTone = EmployerColorChoice.tone(forKey: employer.colorHex)
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTChip(c.kind.title)
                PLTChip(st.title, kind: st == .endingSoon || st == .ended ? .doubt : .neutral)
            }
            HStack(spacing: Theme.Spacing.s) {
                Circle()
                    .fill(tone.color(palette))
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                Text(employer.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
            }
            if let end = c.endDate, !EmploiContrat.goesOn(c, calendar: calendar) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(ContractRules.countdownText(kind: c.kind, end: end, now: now, calendar: calendar) ?? "")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(palette.textPrimary)
                        Spacer(minLength: Theme.Spacing.s)
                        Text(EmploiFormat.shortDate(end))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }
                    let ratio: Double = ContractRules.progress(start: c.startDate, end: end, now: now, calendar: calendar) ?? 0
                    PLTProgressTrack(fraction: ratio, tone: tone, summary: "Avancement du contrat, \(Int((ratio * 100).rounded())) pour cent")
                }
            }
            if let trial = trialText(c, now: now) {
                Text(trial)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func trialText(_ c: Contract, now: Date) -> String? {
        let trial: TrialStatus = ContractRules.trialStatus(start: c.startDate, trialEnd: c.trialEndDate, now: now, calendar: calendar)
        switch trial {
        case .none, .notStarted: return nil
        case .inProgress(let daysLeft): return "Période d'essai : encore \(EmploiFormat.days(daysLeft))"
        case .finished: return "Période d'essai terminée"
        }
    }

    // MARK: Le contrat

    private func contractSection(_ c: Contract) -> some View {
        let edit: () -> Void = { route = ContratRoute(contract: c, draft: nil) }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ton contrat", actionTitle: "Modifier", action: edit)
            PLTListGroup {
                PLTRow(title: "Type", value: c.kind.title, action: edit)
                PLTRow(title: "Heures par semaine", value: hoursText(c), action: edit)
                PLTRow(title: "Début", value: EmploiFormat.date(c.startDate), action: edit)
                PLTRow(title: "Fin", value: c.endDate.map { (d: Date) -> String in EmploiFormat.date(d) } ?? "Aucune", action: edit)
                rateRow(c)
                PLTRow(title: "Lieux rattachés",
                       value: c.placeUIDs.isEmpty ? "Aucun" : "\(c.placeUIDs.count)",
                       showsSeparator: false,
                       action: edit)
            }
            Button("Ajouter un contrat") { route = ContratRoute(contract: nil, draft: nil) }
                .buttonStyle(.pltText)
        }
    }

    private func hoursText(_ c: Contract) -> String { return EmploiContrat.hours(c) }

    /// Le taux d'aujourd'hui, comme dans Paie. Sans taux : la saisie directement.
    @ViewBuilder
    private func rateRow(_ c: Contract) -> some View {
        if let rate = currentRate(c) {
            NavigationLink {
                PaieTauxView(contractUID: c.uid, contractStart: c.startDate)
            } label: {
                PLTRow(title: "Taux horaire brut", value: PaieFormat.rateText(rate, settings: settings), showsChevron: true)
            }
            .buttonStyle(.pltRow)
        } else {
            PLTRow(title: "Taux horaire brut", value: "À renseigner",
                   action: { rateRequest = PaieRateFormRequest(contractUID: c.uid, contractStart: c.startDate, isSmic: false) })
        }
    }

    // MARK: Quand ça se termine

    @ViewBuilder
    private func endSection(_ c: Contract) -> some View {
        let st: ContractStatus = status(of: c)
        if st == .ended || !EmploiContrat.goesOn(c, calendar: calendar) {
            FactsReader { (facts: AppFacts) in
                // La question du haut propose déjà la suite.
                let showsNext: Bool = c.kind != .cdi && !asksToContinue(c, facts)
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PLTSectionHeader(title: "Quand ça se termine")
                    PLTListGroup {
                        if ArgentJob.from(facts: facts, now: Date(), calendar: calendar).contract?.id == c.uid {
                            NavigationLink { LeavingJobView() } label: {
                                PLTRow(symbol: "shippingbox", title: "Dernière paie et papiers", value: "\(checkedCount)/\(ContractRules.endChecklist.count)",
                                       showsChevron: true, showsSeparator: showsNext)
                            }
                            .buttonStyle(.pltRow)
                        } else {
                            // Un ancien contrat : il ne reste que ses papiers.
                            PLTRow(symbol: "checklist", title: "Papiers à demander", value: "\(checkedCount)/\(ContractRules.endChecklist.count)",
                                   showsChevron: true, showsSeparator: showsNext, action: { showChecklist = true })
                        }
                        if showsNext {
                            PLTRow(symbol: "arrow.triangle.2.circlepath",
                                   title: c.kind == .interim ? "Prolonger la mission" : "Renouveler le contrat",
                                   showsChevron: true,
                                   action: { renew(c) })
                            if c.kind == .interim {
                                PLTRow(symbol: "plus", title: "Nouvelle mission", showsChevron: true, showsSeparator: false, action: { startMission(c, nil) })
                            } else {
                                PLTRow(symbol: "arrow.up.right.circle",
                                       title: "Passer en CDI",
                                       showsChevron: true,
                                       showsSeparator: false,
                                       action: { switchToCDI(c) })
                            }
                        }
                    }
                }
            }
        }
    }

    private func asksToContinue(_ c: Contract, _ facts: AppFacts) -> Bool { return next(c, facts) != nil }

    private func next(_ c: Contract, _ facts: AppFacts) -> ContractContinuation.Found? {
        guard status(of: c) == .ended, let found = ContractContinuation.find(facts: facts, now: Date(), calendar: calendar, finished: ContractEndedAnswers.decode(finishedRaw)), found.contract.id == c.uid else { return nil }
        return found
    }

    /// Contrat fini, mais tu bosses toujours là : la suite en un toucher, dates déjà remplies.
    @ViewBuilder
    private func continuation(_ c: Contract) -> some View {
        if status(of: c) == .ended {
            FactsReader { (facts: AppFacts) in
                if let found = next(c, facts), found.isMission {
                    PLTCard {
                        Text("Nouvelle mission ?")
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                        Text(missionText(found, facts))
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        Button("La noter") { startMission(c, found) }
                            .buttonStyle(.pltPrimary)
                        finishedButton(c)
                    }
                } else if asksToContinue(c, facts) {
                    PLTCard {
                        Text("Ton contrat continue ?")
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                        HStack(spacing: Theme.Spacing.s) {
                            Button("Renouvelé") { renew(c) }
                                .buttonStyle(.pltPrimary)
                            Button("En CDI") { switchToCDI(c) }
                                .buttonStyle(.pltSecondary)
                        }
                        finishedButton(c)
                    }
                }
            }
        }
    }

    /// « Usine, du 18 au 22 janvier ».
    private func missionText(_ found: ContractContinuation.Found, _ facts: AppFacts) -> String {
        let days: String = DonneesText.span(found.firstWork, found.lastWork ?? found.firstWork, calendar: calendar)
        guard let place = facts.place(found.placeID)?.name else { return DonneesText.capitalized(days) }
        return "\(place), \(days)"
    }

    private func startMission(_ c: Contract, _ found: ContractContinuation.Found?) {
        let next: ContractDraft = ContractRules.missionDraft(from: draft(of: c), firstWork: found?.firstWork, lastWork: found?.lastWork, now: Date(), calendar: calendar)
        route = ContratRoute(contract: nil, draft: next, places: (found?.placeID).map { [$0] })
    }

    private func finishedButton(_ c: Contract) -> some View {
        Button("Non, c'est fini") {
            let before: String = finishedRaw
            finishedRaw = ContractEndedAnswers.adding(c.uid, to: before)
            undoCenter?.register(message: "C'est noté") { finishedRaw = before }
        }
        .buttonStyle(.pltText)
        .frame(maxWidth: .infinity)
    }

    private func renew(_ c: Contract) {
        route = ContratRoute(contract: nil, draft: ContractRules.renewalDraft(from: draft(of: c), now: Date(), calendar: calendar))
    }

    private func switchToCDI(_ c: Contract) {
        route = ContratRoute(contract: nil, draft: ContractRules.cdiDraft(from: draft(of: c), now: Date(), calendar: calendar))
    }

    // MARK: Autres contrats

    private var othersSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Autres contrats")
            PLTListGroup {
                ForEach(otherContracts) { (c: Contract) in
                    PLTRow(symbol: "archivebox",
                           tone: .neutral,
                           title: "\(c.kind.title), \(EmploiFormat.date(c.startDate))",
                           subtitle: status(of: c).title,
                           value: hoursText(c),
                           showsChevron: true,
                           showsSeparator: c.uid != otherContracts.last?.uid,
                           action: { route = ContratRoute(contract: c, draft: nil) })
                }
            }
        }
    }
}
