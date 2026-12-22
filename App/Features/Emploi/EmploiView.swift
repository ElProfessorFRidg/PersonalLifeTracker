import SwiftUI
import SwiftData

/// Ce que la feuille de contrat doit ouvrir : modification d'un contrat, création, ou création pré-remplie.
struct ContratRoute: Identifiable {
    let id: UUID = UUID()
    let contract: Contract?
    let draft: ContractDraft?
}

/// Emploi (sections 18 et 19). Poussé depuis Réglages. Prototype : design/prototype/src/screens/50_emploi.html.
/// Tout est optionnel : sans ce module, le noyau suit les heures comme avant.
struct EmploiView: View {
    @Environment(ModuleStore.self) private var modules
    @Query(sort: \Employer.createdAt) private var employers: [Employer]

    @State private var showNewEmployer: Bool = false

    var body: some View {
        PLTScreen(title: "Emploi") {
            if modules.isActive("employment") {
                activeContent
            } else {
                disabledContent
            }
        }
        .sheet(isPresented: $showNewEmployer) {
            EmployeurEditView(employer: nil)
        }
    }

    // MARK: Module activé

    @ViewBuilder
    private var activeContent: some View {
        if employers.isEmpty {
            PLTCard {
                PLTEmptyState(symbol: "briefcase",
                              title: "Aucun employeur",
                              actionTitle: "Ajouter mon employeur",
                              action: { showNewEmployer = true })
            }
        } else {
            ForEach(employers) { (employer: Employer) in
                EmployerBlock(employer: employer)
            }
            if modules.isActive("multi_employer") {
                Button("Ajouter un autre employeur") { showNewEmployer = true }
                    .buttonStyle(.pltSecondary)
            }
        }
        if hasLinks {
            linksGroup
        }
    }

    private var hasLinks: Bool {
        return modules.isActive("contract_hours") || modules.isActive("leave") || modules.isActive("pay")
    }

    private var linksGroup: some View {
        PLTListGroup {
            if modules.isActive("contract_hours") {
                link(symbol: "clock", title: "Heures du contrat") { ContratHeuresView() }
            }
            if modules.isActive("leave") {
                link(symbol: "sun.max", title: "Congés") { CongesView() }
            }
            if modules.isActive("pay") {
                link(symbol: "eurosign.circle", title: "Paie") { PaieView() }
            }
        }
    }

    private func link<Destination: View>(symbol: String, title: String,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            PLTRow(symbol: symbol, title: title, showsChevron: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: Module désactivé

    private var disabledContent: some View {
        PLTCard {
            PLTEmptyState(symbol: "briefcase",
                          title: "Emploi est désactivé",
                          actionTitle: "Activer Emploi",
                          action: { modules.setEnabled("employment", true) })
        }
    }
}

// MARK: - Un employeur et son contrat

private struct EmployerBlock: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette

    let employer: Employer

    @State private var route: ContratRoute? = nil
    @State private var showEditEmployer: Bool = false
    @State private var showChecklist: Bool = false
    @State private var showIndemnity: Bool = false
    @State private var checkedCount: Int = 0

    private var calendar: Calendar { return Calendar.current }

    private var sortedContracts: [Contract] {
        return employer.contracts.sorted { (a: Contract, b: Contract) -> Bool in
            return a.startDate > b.startDate
        }
    }

    /// Le contrat actif aujourd'hui, sinon le plus récent.
    private var current: Contract? {
        let list: [Contract] = sortedContracts
        let spans: [ContractSpan] = list.map { (c: Contract) -> ContractSpan in
            return ContractSpan(id: c.uid, start: c.startDate, end: c.endDate)
        }
        if let index = ContractRules.activeIndex(in: spans, at: Date(), calendar: calendar) {
            return list[index]
        }
        return list.first
    }

    private var otherContracts: [Contract] {
        let currentUID: UUID? = current?.uid
        return sortedContracts.filter { (c: Contract) -> Bool in c.uid != currentUID }
    }

    private func status(of c: Contract) -> ContractStatus {
        return ContractRules.status(start: c.startDate, end: c.endDate, trialEnd: c.trialEndDate, now: Date(), calendar: calendar)
    }

    private func draft(of c: Contract) -> ContractDraft {
        return ContractDraft(kind: c.kind, startDate: c.startDate, endDate: c.endDate, weeklyHours: c.weeklyHours, hourlyGrossRate: c.hourlyGrossRate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            employerSection
            if let c = current {
                contractSection(c)
                endSection(c)
                if !otherContracts.isEmpty {
                    othersSection
                }
            }
        }
        .sheet(item: $route) { (r: ContratRoute) in
            ContratEditView(employer: employer, contract: r.contract, draft: r.draft)
        }
        .sheet(isPresented: $showEditEmployer) {
            EmployeurEditView(employer: employer)
        }
        .sheet(isPresented: $showChecklist, onDismiss: { refreshChecked() }) {
            if let c = current {
                FinContratChecklistSheet(contractUID: c.uid)
            }
        }
        .sheet(isPresented: $showIndemnity) {
            IndemniteInfoSheet()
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
            PLTSectionHeader(title: "Ton employeur", actionTitle: "Modifier", action: { showEditEmployer = true })
            if let c = current {
                employerCard(c)
            } else {
                PLTCard {
                    HStack(spacing: Theme.Spacing.s) {
                        Circle()
                            .fill(EmployerColorChoice.tone(forKey: employer.colorHex).color(palette))
                            .frame(width: 12, height: 12)
                            .accessibilityHidden(true)
                        Text(employer.name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                    }
                    PLTEmptyState(symbol: "doc.text",
                                  title: "Pas encore de contrat",
                                  actionTitle: "Ajouter mon contrat",
                                  action: { route = ContratRoute(contract: nil, draft: nil) })
                }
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
            if let end = c.endDate {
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
                    ProgressView(value: ratio)
                        .tint(tone.color(palette))
                        .scaleEffect(x: 1, y: 2, anchor: .center)
                        .padding(.vertical, Theme.Spacing.xxs)
                        .accessibilityLabel("Avancement du contrat")
                        .accessibilityValue("\(Int((ratio * 100).rounded())) pour cent")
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
                PLTRow(title: "Taux horaire brut", value: rateText(c), action: edit)
                PLTRow(title: "Lieux rattachés",
                       value: c.placeUIDs.isEmpty ? "Aucun" : "\(c.placeUIDs.count)",
                       showsSeparator: false,
                       action: edit)
            }
            Button("Ajouter un contrat") { route = ContratRoute(contract: nil, draft: nil) }
                .buttonStyle(.pltText)
        }
    }

    private func hoursText(_ c: Contract) -> String {
        if c.weeklyHours <= 0 { return "À renseigner" }
        return DonneesText.glued("\(EmploiFormat.plain(c.weeklyHours)) h")
    }

    private func rateText(_ c: Contract) -> String {
        guard let rate = c.hourlyGrossRate else { return "À renseigner" }
        return settings.formatMoney(rate)
    }

    // MARK: Quand ça se termine

    @ViewBuilder
    private func endSection(_ c: Contract) -> some View {
        let st: ContractStatus = status(of: c)
        if c.endDate != nil || st == .ended {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Quand ça se termine")
                PLTListGroup {
                    PLTRow(symbol: "checklist",
                           title: "Papiers à demander",
                           value: "\(checkedCount)/\(ContractRules.endChecklist.count)",
                           showsChevron: true,
                           action: { showChecklist = true })
                    PLTRow(symbol: "eurosign.arrow.circlepath",
                           tone: .neutral,
                           title: "Indemnité de fin",
                           value: "À vérifier",
                           showsChevron: true,
                           showsSeparator: c.kind != .cdi,
                           action: { showIndemnity = true })
                    if c.kind != .cdi {
                        PLTRow(symbol: "arrow.triangle.2.circlepath",
                               title: "Renouveler le contrat",
                               showsChevron: true,
                               action: { route = ContratRoute(contract: nil, draft: ContractRules.renewalDraft(from: draft(of: c), now: Date(), calendar: calendar)) })
                        PLTRow(symbol: "arrow.up.right.circle",
                               title: "Passer en CDI",
                               showsChevron: true,
                               showsSeparator: false,
                               action: { route = ContratRoute(contract: nil, draft: ContractRules.cdiDraft(from: draft(of: c), now: Date(), calendar: calendar)) })
                    }
                }
            }
        }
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
