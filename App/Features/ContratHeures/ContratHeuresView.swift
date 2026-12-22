import SwiftUI
import SwiftData

/// Mon contrat : équilibrage des heures (module contract_hours, sections 106 et 109).
/// Poussé depuis Emploi, sans argument. Prototype : design/prototype/src/screens/51_contrat.html.
/// L'écran informe, il ne dit jamais un droit : classement des heures et repos compensateur sont à vérifier.
struct ContratHeuresView: View {
    @Environment(ModuleStore.self) private var modules
    @Query(sort: \Employer.createdAt) private var employers: [Employer]

    @State private var selectedUID: UUID? = nil

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        PLTScreen(title: "Mon contrat") {
            if modules.isActive("contract_hours") && modules.isActive("employment") {
                activeContent
            } else {
                disabledContent
            }
        }
    }

    // MARK: Module désactivé

    @ViewBuilder
    private var disabledContent: some View {
        PLTCard {
            PLTEmptyState(symbol: "clock",
                          title: "Heures du contrat désactivées",
                          actionTitle: "Activer",
                          action: { modules.setEnabled("contract_hours", true) })
        }
    }

    // MARK: Module activé

    private func relevantContract(of employer: Employer) -> Contract? {
        let list: [Contract] = employer.contracts.sorted { (a: Contract, b: Contract) -> Bool in
            return a.startDate > b.startDate
        }
        let spans: [ContractSpan] = list.map { (c: Contract) -> ContractSpan in
            return ContractSpan(id: c.uid, start: c.startDate, end: c.endDate)
        }
        if let index = ContractRules.activeIndex(in: spans, at: Date(), calendar: calendar) {
            return list[index]
        }
        return list.first
    }

    private var candidates: [Employer] {
        return employers.filter { (e: Employer) -> Bool in
            return relevantContract(of: e) != nil
        }
    }

    private var resolved: Employer? {
        let list: [Employer] = candidates
        if let uid = selectedUID, let match = list.first(where: { (e: Employer) -> Bool in e.uid == uid }) {
            return match
        }
        return list.first
    }

    @ViewBuilder
    private var activeContent: some View {
        if let employer = resolved, let contract = relevantContract(of: employer) {
            if candidates.count > 1 {
                employerPicker
            }
            ContractHoursBody(employer: employer, contract: contract)
                .id(employer.uid)
        } else {
            noContractContent
        }
    }

    private var employerPicker: some View {
        let list: [Employer] = candidates
        let binding: Binding<UUID?> = Binding<UUID?>(
            get: { return resolved?.uid },
            set: { (v: UUID?) in selectedUID = v }
        )
        return PLTCard {
            PLTPickerRow("Employeur", selection: binding) {
                ForEach(list) { (e: Employer) in
                    Text(e.name).tag(Optional<UUID>(e.uid))
                }
            }
        }
    }

    @ViewBuilder
    private var noContractContent: some View {
        PLTCard {
            PLTEmptyState(symbol: "doc.text",
                          title: "Pas encore de contrat")
            NavigationLink {
                EmploiView()
            } label: {
                Text("Aller dans Emploi")
            }
            .buttonStyle(.pltPrimary)
        }
    }
}

// MARK: - Contenu pour un contrat

private struct ContractHoursBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Query(sort: \WorkSession.startDate, order: .reverse) private var sessions: [WorkSession]
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]

    let employer: Employer
    let contract: Contract

    @State private var now: Date = Date()
    @State private var sheet: ContratHeuresSheet? = nil
    @State private var editsContract: Bool = false
    @State private var rule: HoursCarryRule = .unknown
    @State private var alertOn: Bool = false
    @State private var thresholdsOn: Set<Int> = []

    init(employer: Employer, contract: Contract) {
        self.employer = employer
        self.contract = contract
    }

    private var calendar: Calendar { return Calendar.current }

    private var weeklyMinutes: Int {
        return Int((contract.weeklyHours * 60.0).rounded())
    }

    // MARK: Calcul

    private func input(_ s: WorkSession) -> HoursSessionInput {
        let end: Date? = s.endDate
        var minutes: Int? = nil
        if end == nil {
            // Session en cours : comptée à l'exact jusqu'à maintenant (comme la carte du jour).
            minutes = s.exactSeconds(now: now) / 60
        } else {
            switch settings.calculationBase {
            case .fullHours:
                minutes = s.normalizedMinutes(now: now)
            case .exact:
                minutes = s.exactSeconds(now: now) / 60
            }
        }
        return HoursSessionInput(start: s.startDate, end: end, minutes: minutes, isConfirmed: s.isConfirmed)
    }

    private var report: ContractHoursReport {
        let inputs: [HoursSessionInput] = sessions
            .filter { (s: WorkSession) -> Bool in s.activity == .work }
            .map { (s: WorkSession) -> HoursSessionInput in input(s) }
        let c: HoursContractInput = HoursContractInput(weeklyMinutes: weeklyMinutes, start: contract.startDate, end: contract.endDate)
        // Créneaux de taf de cet employeur, ou sans employeur précisé.
        let planned: [HoursPlannedShift] = shifts
            .filter { (s: PlannedShift) -> Bool in s.activity == .work && (s.employerUID == nil || s.employerUID == employer.uid) }
            .map { (s: PlannedShift) -> HoursPlannedShift in HoursPlannedShift(start: s.start, end: s.end) }
        return ContractHoursBalance.report(contract: c, sessions: inputs, planned: planned,
                                           today: now, rule: rule, calendar: calendar)
    }

    private var activeThresholds: [Int] {
        if !alertOn { return [] }
        return Array(thresholdsOn).sorted()
    }

    private func reload() {
        rule = ContratHeuresSettings.rule(for: employer.uid)
        alertOn = ContratHeuresSettings.alertEnabled(for: employer.uid)
        var set: Set<Int> = []
        for m in ContratHeuresSettings.thresholdChoices {
            if ContratHeuresSettings.isThresholdOn(m, for: employer.uid) {
                set.insert(m)
            }
        }
        thresholdsOn = set
    }

    // MARK: Corps

    var body: some View {
        let rep: ContractHoursReport = report
        return VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if weeklyMinutes <= 0 {
                noQuotaCard
            } else if rep.state == .notStarted {
                notStartedCard
            } else {
                mainContent(rep)
            }
        }
        .sheet(item: $sheet) { (s: ContratHeuresSheet) in
            sheetView(s)
        }
        .sheet(isPresented: $editsContract) {
            ContratEditView(employer: employer, contract: contract, draft: nil)
        }
        .onAppear {
            now = Date()
            reload()
        }
    }

    @ViewBuilder
    private func mainContent(_ rep: ContractHoursReport) -> some View {
        alertBanner(rep)
        if let w = rep.current {
            weekSection(w)
            daysSection(w)
        } else if rep.state == .ended {
            PLTBanner(kind: .info, title: "Contrat terminé le \(EmploiFormat.date(contract.endDate ?? now))")
        }
        countersSection(rep)
        historySection(rep)
        DOMention(text: "À vérifier avec ton contrat",
                  detail: "Toutes tes sessions de travail sont comptées, sans distinguer l'employeur. Heures complémentaires, majorations et repos compensateur dépendent de ton contrat et de ta convention.")
    }

    // MARK: États sans calcul

    private var noQuotaCard: some View {
        PLTCard {
            PLTEmptyState(symbol: "clock",
                          title: "Heures par semaine à renseigner",
                          actionTitle: "Compléter le contrat",
                          action: { editsContract = true })
        }
    }

    private var notStartedCard: some View {
        PLTCard {
            PLTEmptyState(symbol: "calendar",
                          title: "Ton contrat commence le \(EmploiFormat.date(contract.startDate))")
        }
    }

    // MARK: Alerte (109)

    @ViewBuilder
    private func alertBanner(_ rep: ContractHoursReport) -> some View {
        if let w = rep.current {
            let level: QuotaAlertLevel = ContractHoursBalance.quotaAlert(doneMinutes: w.doneMinutes,
                                                                         limitMinutes: w.quotaMinutes,
                                                                         thresholdsMinutes: activeThresholds,
                                                                         suppressed: false)
            if level != .off {
                PLTBanner(kind: .info,
                          title: ContractHoursText.alertTitle(level),
                          actionTitle: "Régler cette alerte",
                          action: { sheet = .alert })
            }
        }
    }

    // MARK: Ta semaine (106.2)

    private func chipKind(_ status: WeekStatus) -> PLTChipKind {
        switch status {
        case .inContract: return .work
        case .inProgress: return .neutral
        case .under: return .doubt
        case .over: return .doubt
        case .toConfirm: return .doubt
        }
    }

    private func rangeText(_ w: WeekBalance) -> String {
        let last: Date = ContractHoursBalance.addDays(6, to: w.weekStart, calendar: calendar)
        let sameMonth: Bool = calendar.component(.month, from: w.weekStart) == calendar.component(.month, from: last)
        let first: String = EmploiFormat.shortDate(w.weekStart)
        let start: String = sameMonth ? String(first.prefix(while: { (c: Character) -> Bool in c != " " })) : first
        return "\(start) au \(EmploiFormat.shortDate(last))"
    }

    private func weekNote(_ w: WeekBalance) -> String {
        var parts: [String] = []
        switch settings.calculationBase {
        case .fullHours: parts.append("Base : heures pleines.")
        case .exact: parts.append("Base : heure exacte.")
        }
        if w.pendingCount > 0 {
            parts.append("\(DonneesText.plural(w.pendingCount, "session", "sessions")) à confirmer, hors total.")
        }
        if w.isPartial {
            parts.append("Semaine incomplète : quota réduit aux jours couverts, à vérifier.")
        }
        return parts.joined(separator: " ")
    }

    private func overText(_ d: HoursDistribution) -> String {
        if d.overCount == 0 {
            let count: String = DonneesText.plural(d.weeksCount, "semaine", "semaines")
            return "Contrat jamais dépassé sur \(count)."
        }
        return ContractHoursText.distributionSentence(d, quotaMinutes: weeklyMinutes)
    }

    private func weekSection(_ w: WeekBalance) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                PLTSectionHeader(title: "Ta semaine")
                Spacer(minLength: Theme.Spacing.s)
                Text(rangeText(w))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            PLTCard {
                PLTChip(ContractHoursText.statusTitle(w.status), kind: chipKind(w.status))
                Text(ContractHoursText.headline(w))
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                ContratMeterView(doneMinutes: w.doneMinutes,
                                 plannedRemainingMinutes: w.plannedRemainingMinutes,
                                 quotaMinutes: w.quotaMinutes)
                ContratLegendView(showsPlanned: w.plannedRemainingMinutes > 0, quotaText: "Contrat \(ContractHoursText.hours(w.quotaMinutes))")
                LazyVGrid(columns: statColumns, spacing: Theme.Spacing.s) {
                    ContratTile(label: "Au contrat", value: ContractHoursText.hours(w.quotaMinutes), tone: .neutral)
                    ContratTile(label: "Fait", value: ContractHoursText.hours(w.doneMinutes), tone: .work)
                    if w.plannedRemainingMinutes > 0 {
                        ContratTile(label: "Encore prévu", value: ContractHoursText.hours(w.plannedRemainingMinutes), tone: .neutral)
                        ContratTile(label: "Projection", value: ContractHoursText.hours(w.projectedMinutes), tone: .neutral)
                    }
                }
                if let advice = adviceText(w) {
                    Text(advice)
                        .font(.subheadline)
                        .foregroundStyle(palette.textPrimary)
                }
                Text(weekNote(w))
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private var statColumns: [GridItem] {
        return [GridItem(.flexible(), spacing: Theme.Spacing.s), GridItem(.flexible(), spacing: Theme.Spacing.s)]
    }

    private func daysSection(_ w: WeekBalance) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Jour par jour")
            PLTCard {
                ContratDayBarsView(week: w)
            }
        }
    }

    // MARK: Répartir ou vérifier (106.3, 106.5, 106.7)

    /// Une seule phrase utile : comment répartir ce qui reste, ou ce qu'il faut vérifier au-delà du contrat.
    private func adviceText(_ w: WeekBalance) -> String? {
        guard let first = ContractHoursBalance.suggestions(for: w).first else { return nil }
        switch first {
        case .nothingToChange:
            return nil
        case .explainOver(let minutes):
            return "\(ContractHoursText.hours(minutes)) au-delà du contrat : majoration à vérifier."
        case .placeMissing(let minutes, let days):
            let perDay: Int = ContractHoursBalance.evenSplitMinutes(missing: minutes, days: days)
            let span: String = DonneesText.plural(days, "jour", "jours")
            return "Environ \(ContractHoursText.hours(perDay)) par jour sur \(span), aujourd'hui compris."
        }
    }

    private func ruleShortTitle(_ r: HoursCarryRule) -> String {
        switch r {
        case .unknown: return "À renseigner"
        case .carried: return "Reporté"
        case .smoothedMonth: return "Lissé"
        case .paid: return "Payé en plus"
        case .notCarried: return "Non reporté"
        }
    }

    // MARK: Compteurs et réglages (106.4, 109)

    private func countersSection(_ rep: ContractHoursReport) -> some View {
        let c: HoursCounters = rep.counters
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Tes compteurs")
            PLTListGroup {
                PLTRow(title: "Écarts avec le contrat",
                       value: ruleShortTitle(rule),
                       showsChevron: true,
                       action: { sheet = .rule })
                if rule != .unknown {
                    PLTRow(title: "Heures d'avance", value: ContractHoursText.hours(c.advanceMinutes))
                    PLTRow(title: "Heures à rattraper", value: ContractHoursText.hours(c.catchUpMinutes))
                }
                if rule == .paid {
                    PLTRow(title: "Heures en plus ce mois-ci", value: ContractHoursText.hours(c.paidExtraMinutes))
                }
                PLTRow(title: "Alerte de quota",
                       value: alertOn ? "Activée" : "Désactivée",
                       showsChevron: true,
                       showsSeparator: false,
                       action: { sheet = .alert })
            }
            if c.weeksSkippedPending > 0 {
                let skipped: String = DonneesText.plural(c.weeksSkippedPending, "semaine non comptée", "semaines non comptées")
                Text("\(skipped) : des sessions y sont à confirmer.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    // MARK: Historique (106.6)

    private func deltaText(_ w: WeekBalance) -> String {
        if w.status == .toConfirm { return "À confirmer" }
        let d: Int = w.doneMinutes - w.quotaMinutes
        if d == 0 { return "Pile" }
        if d > 0 { return "+\(ContractHoursText.hours(d))" }
        return "-\(ContractHoursText.hours(-d))"
    }

    private func historySection(_ rep: ContractHoursReport) -> some View {
        let finished: [WeekBalance] = Array(rep.weeks.filter { (w: WeekBalance) -> Bool in w.isComplete }.suffix(8))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Tes dernières semaines")
            if finished.isEmpty {
                PLTCard {
                    Text("Pas encore de semaine terminée")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                PLTCard {
                    ContratHistoryView(weeks: finished, quotaMinutes: weeklyMinutes)
                    if let d = rep.distribution {
                        LazyVGrid(columns: statColumns, spacing: Theme.Spacing.s) {
                            StatTile(label: "Moyenne", value: ContractHoursText.hours(d.averageMinutes))
                            StatTile(label: "Min et max",
                                     value: "\(ContractHoursText.shortHours(d.minMinutes)) à \(ContractHoursText.hours(d.maxMinutes))")
                        }
                        Text(overText(d))
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                    }
                    if finished.contains(where: { (w: WeekBalance) -> Bool in w.isPartial }) {
                        Text("Moyenne sans les semaines incomplètes.")
                            .font(.footnote)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                PLTListGroup {
                    ForEach(Array(finished.reversed()), id: \.weekStart) { (w: WeekBalance) in
                        PLTRow(title: "S\(w.isoWeek), \(rangeText(w))",
                               subtitle: "\(ContractHoursText.hours(w.doneMinutes)) sur \(ContractHoursText.hours(w.quotaMinutes))",
                               value: deltaText(w),
                               showsSeparator: w.weekStart != finished.first?.weekStart)
                            .accessibilityLabel("Semaine \(w.isoWeek), \(rangeText(w)), \(ContractHoursText.hours(w.doneMinutes)) sur \(ContractHoursText.hours(w.quotaMinutes)), écart \(deltaText(w))")
                    }
                }
            }
        }
    }

    // MARK: Feuilles

    private func thresholdBinding(_ minutes: Int) -> Binding<Bool> {
        return Binding<Bool>(
            get: { return thresholdsOn.contains(minutes) },
            set: { (on: Bool) in
                if on {
                    thresholdsOn.insert(minutes)
                } else {
                    thresholdsOn.remove(minutes)
                }
                ContratHeuresSettings.setThreshold(minutes, on: on, for: employer.uid)
            }
        )
    }

    private var alertBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { return alertOn },
            set: { (on: Bool) in
                alertOn = on
                ContratHeuresSettings.setAlertEnabled(on, for: employer.uid)
            }
        )
    }

    @ViewBuilder
    private func sheetView(_ s: ContratHeuresSheet) -> some View {
        switch s {
        case .rule:
            ContratRegleSheet(selection: rule, onSelect: { (r: HoursCarryRule) in
                rule = r
                ContratHeuresSettings.setRule(r, for: employer.uid)
            })
        case .alert:
            ContratAlerteSheet(enabled: alertBinding,
                               threshold2h: thresholdBinding(120),
                               threshold1h: thresholdBinding(60),
                               thresholdReached: thresholdBinding(0))
        }
    }
}

/// Tuile de la semaine du prototype : fond neutre, libellé, gros chiffre.
private struct ContratTile: View {
    @Environment(\.palette) private var palette
    let label: String
    let value: String
    let tone: PLTTone

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs + Theme.Spacing.xxs) {
                if tone != .neutral {
                    Circle()
                        .fill(tone.color(palette))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tone == .neutral ? palette.textSecondary : tone.color(palette))
            }
            Text(value)
                .font(.title.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(palette.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
