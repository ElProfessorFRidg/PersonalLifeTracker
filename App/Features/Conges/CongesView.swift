import SwiftUI
import SwiftData

/// Ce que la feuille de congé doit ouvrir : modification d'un congé existant, ou création.
private struct CongesRoute: Identifiable {
    let id: UUID = UUID()
    let entry: LeaveEntry?
    var idea: LeaveIdea? = nil
    let employerUID: UUID?
}

/// Congés payés (section 23). Poussé depuis un autre écran. Tout est une estimation à comparer à ta fiche de paie.
struct CongesView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query(sort: \LeaveEntry.startDay, order: .reverse) private var entries: [LeaveEntry]

    @State private var params: LeaveParameters = LeaveParameters.load(from: UserDefaults.standard)
    @State private var route: CongesRoute? = nil
    @State private var showParams: Bool = false
    @State private var showContract: Bool = false
    @State private var selectedEmployerUID: UUID? = nil

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        Group {
            if modules.isActive("leave"), let employer = currentEmployer, !employer.contracts.isEmpty {
                activeScreen(employer: employer)
            } else {
                PLTScreen(title: "Congés payés") {
                    if modules.isActive("leave") {
                        noContractContent
                    } else {
                        disabledContent
                    }
                }
            }
        }
        .sheet(item: $route) { (r: CongesRoute) in
            CongesEditSheet(entry: r.entry, defaultDay: r.idea?.start ?? Date(), defaultEnd: r.idea?.end, employerUID: r.employerUID)
        }
        .sheet(isPresented: $showContract) {
            PremierContratSheet(employer: currentEmployer)
        }
        .sheet(isPresented: $showParams) {
            paramsSheet
        }
        .onAppear {
            reload()
        }
        .onChange(of: entries.count) { reload() }
    }

    private var paramsSheet: some View {
        let period: LeavePeriod = LeaveRules.referencePeriod(containing: Date(), startMonth: params.referenceStartMonth, calendar: calendar)
        var plain: LeaveParameters = params
        plain.carried = nil
        let known: [LeaveSpan] = currentEmployer.map { spans(of: $0) } ?? []
        let days: [LeaveRange] = currentEmployer.map { ranges(of: entries(of: $0)) } ?? []
        let left: Double? = known.contains { $0.start < period.start }
            ? LeaveRules.carriedDays(spans: known, ranges: days, period: period, params: plain, calendar: calendar) : nil
        return CongesParamsSheet(initial: params, carried: left, periodYear: calendar.component(.year, from: period.start),
                                 onSaved: { (_: LeaveParameters) in reload() })
    }

    private func reload() {
        let saved: LeaveParameters = LeaveParameters.load(from: UserDefaults.standard)
        params = (try? FactsBuilder.load(context: context, base: AppSettings().calculationBase)).map { saved.following($0, now: Date(), calendar: calendar) } ?? saved
    }

    // MARK: Données

    private var currentEmployer: Employer? {
        if let uid = selectedEmployerUID, let found = employers.first(where: { (e: Employer) -> Bool in e.uid == uid }) {
            return found
        }
        return EmploiContrat.lead(employers, calendar: calendar)
    }

    /// Un congé posé sans employeur, ou dont l'employeur n'existe plus, va à celui du contrat de ce jour-là : jamais caché.
    private func entries(of employer: Employer) -> [LeaveEntry] {
        return entries.filter { (e: LeaveEntry) -> Bool in
            if let uid = e.employerUID, employers.contains(where: { $0.uid == uid }) { return uid == employer.uid }
            return CongesFormat.employer(on: e.startDay, in: employers, calendar: calendar)?.uid == employer.uid
        }
    }

    private func ranges(of list: [LeaveEntry]) -> [LeaveRange] {
        return list.map { (e: LeaveEntry) -> LeaveRange in
            LeaveRange(start: e.startDay, end: e.endDay, kind: LeaveKindChoice.from(raw: e.kindRaw))
        }
    }

    private func spans(of employer: Employer) -> [LeaveSpan] {
        return employer.contracts.map { (c: Contract) -> LeaveSpan in
            return LeaveSpan(start: c.startDate, end: c.endDate)
        }
    }

    // MARK: Module désactivé

    private var disabledContent: some View {
        PLTEmptyState(symbol: "sun.max",
                      title: "Congés payés désactivés",
                      actionTitle: "Activer",
                      action: { modules.setEnabled("leave", true) })
    }

    // MARK: Pas de contrat

    private var noContractContent: some View {
        PLTEmptyState(symbol: "doc.text", title: "Pas encore de contrat", actionTitle: "Ajouter mon contrat", action: { showContract = true })
    }

    // MARK: Module activé

    private func activeScreen(employer: Employer) -> some View {
        let list: [LeaveEntry] = entries(of: employer)
        let balance: LeaveBalance = LeaveRules.balance(spans: spans(of: employer),
                                                       ranges: ranges(of: list),
                                                       asOf: Date(),
                                                       params: params,
                                                       calendar: calendar)
        return PLTHeroScreen(title: "Congés payés") {
            balanceHero(balance)
        } content: {
            if let ill = list.first(where: { LeaveKindChoice.from(raw: $0.kindRaw).isIllness
                && PlanningRules.leaveCovers(day: Date(), startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }) {
                SickPaySection(from: ill.startDay, to: ill.endDay, isAccident: ill.kindRaw == LeaveKindChoice.accident.rawValue)
            }
            if balance.isOverdrawn {
                PLTBanner(kind: .warning,
                          title: "\(CongesFormat.days(balance.overdrawnBy)) de plus que ton acquis estimé")
            }
            if balance.risk.isAlert {
                PLTBanner(kind: .warning,
                          title: "\(CongesFormat.days(balance.risk.daysAtRisk)) à poser avant le \(CongesFormat.longDate(balance.risk.expiryDate))",
                          message: "Report possible ou non selon ton entreprise, à vérifier.")
            }
            LeaveSunsCard(balance: balance)
            LeaveIdeasSection(remaining: balance.remaining, unit: params.unit) { (idea: LeaveIdea) in
                route = CongesRoute(entry: nil, idea: idea, employerUID: employer.uid)
            }
            SmartStrip(spot: .leave)
            listSection(list: list)
            settingsGroup
        } bar: {
            Button("Poser un congé") { route = CongesRoute(entry: nil, employerUID: employer.uid) }
                .buttonStyle(.pltPrimary)
        }
    }

    private func balanceHero(_ balance: LeaveBalance) -> some View {
        let unit: String = params.unit == .ouvrable ? "jours ouvrables" : "jours ouvrés"
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            PLTHeroCaption(balance.isOverdrawn ? "Solde" : "Il te reste")
            PLTHeroFigure(CongesFormat.number(balance.remaining), suffix: abs(balance.remaining) < 2 ? "jour" : "jours")
            PLTHeroCaption(CongesFormat.range(start: balance.period.start, end: balance.period.end, calendar: calendar))
            DOMention(text: "Estimation en \(unit)",
                      detail: (params.skipsHolidays ? "Ton taf ferme les fériés : ils ne comptent pas. " : "Fériés comptés, sauf le 1er mai. ") + "Absences assimilées à du travail non gérées. Ta fiche de paie et ta convention collective font foi.")
        }
    }

    private var employersWithContract: [Employer] {
        return employers.filter { !$0.contracts.isEmpty }
    }

    private var settingsGroup: some View {
        PLTListGroup {
            if employersWithContract.count > 1 { employerPicker }
            PLTRow(symbol: "slider.horizontal.3", title: "Règles de calcul", showsChevron: true, showsSeparator: false,
                   action: { showParams = true })
        }
    }

    private var employerPicker: some View {
        PLTPickerRow("Employeur", selection: employerBinding) {
            ForEach(employersWithContract) { (e: Employer) in
                Text(e.name).tag(e.uid)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .overlay(alignment: .bottom) { DODivider() }
    }

    private var employerBinding: Binding<UUID> {
        return Binding<UUID>(
            get: { return currentEmployer?.uid ?? UUID() },
            set: { (newValue: UUID) in selectedEmployerUID = newValue }
        )
    }

    @ViewBuilder
    private func listSection(list: [LeaveEntry]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Tes congés")
            if list.isEmpty {
                DOMention(text: "Aucun congé posé")
            } else {
                PLTListGroup {
                    ForEach(Array(list.enumerated()), id: \.offset) { item in
                        leaveRow(item.element, isLast: item.offset == list.count - 1)
                    }
                }
            }
        }
    }

    private func leaveRow(_ entry: LeaveEntry, isLast: Bool) -> some View {
        let kind: LeaveKindChoice = LeaveKindChoice.from(raw: entry.kindRaw)
        let counted: Int = LeaveRules.countedDays(from: entry.startDay, to: entry.endDay, unit: params.unit, skipsHolidays: params.skipsHolidays, calendar: calendar)
        let title: String = CongesFormat.range(start: entry.startDay, end: entry.endDay, calendar: calendar)
        let subtitle: String = kind.consumesBalance ? kind.title : "\(kind.title), hors solde"
        return PLTRow(symbol: "calendar",
                      tone: kind.consumesBalance ? .accent : .neutral,
                      title: title,
                      subtitle: subtitle,
                      value: CongesFormat.days(Double(counted)),
                      showsChevron: true,
                      showsSeparator: !isLast,
                      action: { route = CongesRoute(entry: entry, employerUID: entry.employerUID) })
    }
}
