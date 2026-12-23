import SwiftUI
import SwiftData

/// Mon contrat : équilibrage des heures (module contract_hours, sections 106 et 109).
/// Poussé depuis Emploi, sans argument. Prototype : design/prototype/src/screens/51_contrat.html.
/// L'écran informe, il ne dit jamais un droit : classement des heures et repos compensateur sont à vérifier.
struct ContratHeuresView: View {
    @Environment(ModuleStore.self) private var modules
    @Query(sort: \Employer.createdAt) private var employers: [Employer]

    @State private var selectedUID: UUID? = nil
    @State private var showContract: Bool = false

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        if modules.isActive("contract_hours") && modules.isActive("employment") {
            activeContent
        } else {
            PLTScreen(title: "Mon contrat") { disabledContent }
        }
    }

    // MARK: Module désactivé

    @ViewBuilder
    private var disabledContent: some View {
        PLTEmptyState(symbol: "clock",
                      title: "Heures du contrat désactivées",
                      actionTitle: "Activer",
                      action: { modules.setEnabled("contract_hours", true) })
    }

    // MARK: Module activé

    private func relevantContract(of employer: Employer) -> Contract? {
        return EmploiContrat.current(of: employer, calendar: calendar)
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
        return EmploiContrat.lead(list, calendar: calendar)
    }

    @ViewBuilder
    private var activeContent: some View {
        if let employer = resolved, let contract = relevantContract(of: employer) {
            ContractHoursBody(employer: employer, contract: contract, picker: candidates.count > 1 ? AnyView(employerPicker) : nil)
                .id(employer.uid)
        } else {
            PLTScreen(title: "Mon contrat") { noContractContent }
                .sheet(isPresented: $showContract) { PremierContratSheet(employer: nil) }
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

    private var noContractContent: some View {
        PLTEmptyState(symbol: "doc.text", title: "Pas encore de contrat", actionTitle: "Ajouter mon contrat", action: { showContract = true })
    }
}

// MARK: - Contenu pour un contrat

private struct ContractHoursBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkSession.startDate, order: .reverse) private var sessions: [WorkSession]
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query private var leaves: [LeaveEntry]

    let employer: Employer
    let contract: Contract
    /// Choix de l'employeur, seulement s'il y en a plusieurs.
    let picker: AnyView?

    @State private var now: Date = Date()
    @State private var sheet: ContratHeuresSheet? = nil
    @State private var editsContract: Bool = false
    @State private var rule: HoursCarryRule = .unknown
    @State private var alertOn: Bool = false
    @State private var thresholdsOn: Set<Int> = []

    init(employer: Employer, contract: Contract, picker: AnyView?) {
        self.employer = employer
        self.contract = contract
        self.picker = picker
    }

    private var calendar: Calendar { return Calendar.current }

    private var weeklyMinutes: Int {
        return Int((contract.weeklyHours * 60.0).rounded())
    }

    // MARK: Calcul

    private func input(_ s: WorkSession) -> HoursSessionInput {
        let kept = s.worked(base: settings.calculationBase, now: now)
        // Une heure encore à choisir : pas de durée tant que la réponse manque, comme avant.
        let minutes: Int? = kept.isProvisional ? nil : kept.seconds / 60
        return HoursSessionInput(start: s.startDate, end: s.endDate, minutes: minutes, isConfirmed: s.isConfirmed)
    }

    private var report: ContractHoursReport {
        let inputs: [HoursSessionInput] = sessions
            .filter { (s: WorkSession) -> Bool in s.activity == .work }
            .map { (s: WorkSession) -> HoursSessionInput in input(s) }
        let c: HoursContractInput = HoursContractInput(weeklyMinutes: weeklyMinutes, start: contract.startDate, end: contract.endDate)
        // Créneaux de taf de cet employeur, ou sans employeur précisé, hors jours de congé : les mêmes que dans le Planning.
        let away: [LeaveFact] = leaves.map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID)
        }
        let planned: [HoursPlannedShift] = shifts
            .filter { (s: PlannedShift) -> Bool in
                s.activity == .work && s.end > s.start && (s.employerUID == nil || s.employerUID == employer.uid)
                    && !PlanningWeekRules.isOnLeave(ShiftFact(start: s.start, end: s.end, employerID: s.employerUID), leaves: away, calendar: calendar)
            }
            .map { (s: PlannedShift) -> HoursPlannedShift in HoursPlannedShift(start: s.start, end: s.end) }
        return ContractHoursBalance.report(contract: c, sessions: inputs, planned: planned,
                                           today: now, rule: rule, trackedSince: inputs.map { $0.start }.min() ?? now, calendar: calendar)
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
        return FonctionPage(title: "Mon contrat", hero: {
            hero(rep)
        }, content: {
            if let picker = picker { picker }
            if weeklyMinutes <= 0 {
                Button("Compléter le contrat") { editsContract = true }
                    .buttonStyle(.pltPrimary)
            } else if rep.state != .notStarted {
                mainContent(rep)
            }
        })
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
    private func hero(_ rep: ContractHoursReport) -> some View {
        if weeklyMinutes <= 0 {
            ReponseHero(label: employer.name, value: "Heures par semaine à renseigner")
        } else if rep.state == .notStarted {
            ReponseHero(label: employer.name, value: "Pas commencé", note: "Début le \(EmploiFormat.date(contract.startDate))")
        } else if let w = rep.current {
            PLTHeroCaption(weekLine(w))
            SemaineCadran(plan: StatsWeekPlan(doneSeconds: w.doneMinutes * 60, remainingByDay: [w.plannedRemainingMinutes * 60],
                                              targetSeconds: w.quotaMinutes * 60),
                          isFinished: w.isComplete)
            if let advice = adviceText(w) { PLTHeroCaption(advice) }
        } else {
            ReponseHero(label: employer.name, value: "Contrat terminé", note: contract.endDate.map { "Le \(EmploiFormat.date($0))" })
        }
    }

    @ViewBuilder
    private func mainContent(_ rep: ContractHoursReport) -> some View {
        alertBanner(rep)
        if let w = rep.current {
            BarresCarte(title: "Par jour", items: dayItems(w)) {
                if let note = weekNote(w) {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        countersSection(rep)
        historySection(rep)
        DOMention(text: "À vérifier avec ton contrat",
                  detail: "Toutes tes sessions de travail sont comptées, sans distinguer l'employeur. Heures complémentaires, majorations et repos compensateur dépendent de ton contrat et de ta convention.")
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

    private func rangeText(_ w: WeekBalance) -> String {
        let last: Date = ContractHoursBalance.addDays(6, to: w.weekStart, calendar: calendar)
        let sameMonth: Bool = calendar.component(.month, from: w.weekStart) == calendar.component(.month, from: last)
        let first: String = EmploiFormat.shortDate(w.weekStart)
        let start: String = sameMonth ? String(first.prefix(while: { (c: Character) -> Bool in c != " " })) : first
        return "\(start) au \(EmploiFormat.shortDate(last))"
    }

    private func weekLine(_ w: WeekBalance) -> String {
        let base: String
        switch settings.calculationBase {
        case .fullHours: base = "heures pleines"
        case .exact: base = "heure exacte"
        }
        return "\(employer.name), \(rangeText(w)), \(base)"
    }

    private func weekNote(_ w: WeekBalance) -> String? {
        var parts: [String] = []
        if w.pendingCount > 0 {
            parts.append("\(DonneesText.plural(w.pendingCount, "session", "sessions")) à confirmer, hors total.")
        }
        if w.isPartial {
            parts.append("Semaine incomplète : quota réduit aux jours couverts, à vérifier.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Fait en plein, ce qui reste prévu en pointillé (seulement aujourd'hui et après).
    private func dayItems(_ w: WeekBalance) -> [PLTBarItem] {
        let today: Date = calendar.startOfDay(for: now)
        return (0..<7).map { (i: Int) -> PLTBarItem in
            let day: Date = ContractHoursBalance.addDays(i, to: w.weekStart, calendar: calendar)
            let done: Int = w.dayDone[i]
            let planned: Int = w.dayPlanned[i]
            let left: Int = day >= today ? max(0, planned - done) : 0
            var words: String = done > 0 || planned == 0 ? ContractHoursText.hours(done) : ""
            if planned > 0 { words += (words.isEmpty ? "" : ", ") + "prévu \(ContractHoursText.hours(planned))" }
            return PLTBarItem(id: i, label: BilansStats.weekdayInitials[i], done: Double(done), planned: Double(left),
                              isCurrent: calendar.isDate(day, inSameDayAs: now), summary: "\(BilansStats.weekdayNames[i]), \(words)")
        }
    }

    private func overText(_ d: HoursDistribution) -> String {
        if d.overCount == 0 {
            let count: String = DonneesText.plural(d.weeksCount, "semaine", "semaines")
            return "Contrat jamais dépassé sur \(count)."
        }
        return ContractHoursText.distributionSentence(d, quotaMinutes: weeklyMinutes)
    }

    // MARK: Répartir ou vérifier (106.3, 106.5, 106.7)

    /// Une seule phrase utile : comment répartir ce qui reste, ou ce qu'il faut vérifier au-delà du contrat.
    private func adviceText(_ w: WeekBalance) -> String? {
        guard let first = ContractHoursBalance.suggestions(for: w).first else { return nil }
        switch first {
        case .nothingToChange:
            return nil
        case .explainOver:
            return "Majoration à vérifier."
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
            if let first = rep.weeks.first(where: { (w: WeekBalance) -> Bool in w.status == .toConfirm }) {
                let count: Int = max(1, c.weeksSkippedPending)
                PLTListGroup {
                    NavigationLink {
                        WeeklyReviewView(week: first.weekStart)
                    } label: {
                        PLTRow(symbol: "checklist", tone: .neutral, title: "Confirmer tes sessions",
                               value: DonneesText.plural(count, "semaine non comptée", "semaines non comptées"),
                               showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.plain)
                }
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

    private func historyItems(_ weeks: [WeekBalance]) -> [PLTBarItem] {
        return weeks.map { (w: WeekBalance) -> PLTBarItem in
            return PLTBarItem(id: Int(w.weekStart.timeIntervalSince1970), label: "S\(w.isoWeek)", done: Double(w.doneMinutes),
                              summary: "\(rangeText(w)), \(historyDetail(w))")
        }
    }

    /// Une semaine sans rien de noté ou coupée par le contrat n'est pas comparée au quota.
    private func historyDetail(_ w: WeekBalance) -> String {
        if w.isUntracked { return isAway(w) ? "En congé" : "Rien de noté" }
        let done: String = ContractHoursText.hours(w.doneMinutes)
        return w.isPartial ? "\(done), semaine incomplète" : "\(done) sur \(ContractHoursText.hours(w.quotaMinutes))"
    }

    private func isAway(_ w: WeekBalance) -> Bool {
        return leaves.contains { (l: LeaveEntry) -> Bool in
            l.startDay < w.weekEnd && l.endDay >= w.weekStart && (l.employerUID == nil || l.employerUID == employer.uid)
        }
    }

    @ViewBuilder
    private func historyRow(_ w: WeekBalance, isLast: Bool) -> some View {
        let title: String = "S\(w.isoWeek), \(rangeText(w))"
        if w.isUntracked && !isAway(w) {
            NavigationLink {
                PlanningImportView(week: w.weekStart)
            } label: {
                PLTRow(title: title, subtitle: historyDetail(w), value: "Ajouter", showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.plain)
        } else if w.isUntracked || w.isPartial {
            PLTRow(title: title, subtitle: historyDetail(w), showsSeparator: !isLast)
        } else {
            PLTRow(title: title, subtitle: historyDetail(w), value: deltaText(w), showsSeparator: !isLast)
                .accessibilityLabel("Semaine \(w.isoWeek), \(rangeText(w)), \(historyDetail(w)), écart \(deltaText(w))")
        }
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
                if finished.contains(where: { (w: WeekBalance) -> Bool in !w.isUntracked }) {
                    historyChart(finished, distribution: rep.distribution)
                }
                PLTListGroup {
                    ForEach(Array(finished.reversed()), id: \.weekStart) { (w: WeekBalance) in
                        historyRow(w, isLast: w.weekStart == finished.first?.weekStart)
                    }
                }
            }
        }
    }

    private func historyChart(_ finished: [WeekBalance], distribution: HoursDistribution?) -> some View {
        BarresCarte(title: "Heures par semaine", items: historyItems(finished)) {
            if let d = distribution {
                PLTTwinFigures(left: (label: "Moyenne", value: ContractHoursText.hours(d.averageMinutes)),
                               right: (label: "Min et max",
                                       value: "\(ContractHoursText.shortHours(d.minMinutes)) à \(ContractHoursText.hours(d.maxMinutes))"))
                Text(overText(d))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                if finished.contains(where: { (w: WeekBalance) -> Bool in w.isPartial || w.isUntracked }) {
                    Text("Moyenne sans les semaines vides ou incomplètes.")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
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
                QuotaReminder.sessionChanged(context: context)
            }
        )
    }

    private var alertBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { return alertOn },
            set: { (on: Bool) in
                alertOn = on
                ContratHeuresSettings.setAlertEnabled(on, for: employer.uid)
                QuotaReminder.sessionChanged(context: context)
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
