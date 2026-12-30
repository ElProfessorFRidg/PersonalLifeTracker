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
            PLTScreen(title: "Heures du contrat") { disabledContent }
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
            PLTScreen(title: "Heures du contrat") { noContractContent }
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
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context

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

    private func report(_ all: AppFacts) -> ContractHoursReport {
        // Deux jobs : ce contrat ne compte que ses heures.
        let facts: AppFacts = all.contracts.first(where: { $0.id == contract.uid }).map { all.only($0, on: now, calendar: calendar) } ?? all
        let inputs: [HoursSessionInput] = ContractHoursInputs.sessions(facts.sessions, base: settings.calculationBase, now: now, calendar: calendar)
        let c: HoursContractInput = all.contracts.first(where: { $0.id == contract.uid }).map { ContractHoursInputs.contract($0, among: all.contracts, calendar: calendar) }
            ?? HoursContractInput(weeklyMinutes: weeklyMinutes, start: contract.startDate, end: contract.endDate)
        let parts = ContractHoursInputs.split(shifts: facts.shifts, leaves: facts.leaves, employerID: employer.uid, calendar: calendar)
        return ContractHoursBalance.report(contract: c, sessions: inputs, planned: parts.planned, leave: parts.leave,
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

    /// Le taf passé sans réponse, sur les semaines affichées : le même que dans Planning.
    private func waitingByWeek(_ rep: ContractHoursReport, _ facts: AppFacts) -> [Date: Int] {
        guard let first = rep.weeks.suffix(HoursTally.weeksShown + 1).first?.weekStart else { return [:] }
        return HoursWaiting.byWeek(facts: facts, from: first, count: HoursTally.weeksShown + 1, now: now, calendar: calendar)
    }

    /// Nil pour une semaine vide ou à confirmer, ou dont le manque s'explique (congé, contrat qui commence ou finit là).
    private func gap(_ w: WeekBalance, _ waiting: [Date: Int]) -> HoursGap? {
        if w.isComplete && !w.isComparable { return nil }
        return HoursGap.of(done: w.doneMinutes, waiting: waiting[w.weekStart] ?? 0, planned: w.plannedRemainingMinutes, contract: w.quotaMinutes,
                           isFinished: w.isComplete, isLackExcused: w.isLackExcused)
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in page(facts) }
    }

    private func page(_ facts: AppFacts) -> some View {
        let rep: ContractHoursReport = report(facts)
        let waiting: [Date: Int] = waitingByWeek(rep, facts)
        return FonctionPage(title: "Heures du contrat", hero: {
            hero(rep, waiting, facts)
        }, content: {
            if let picker = picker { picker }
            if weeklyMinutes <= 0 {
                Button("Compléter le contrat") { editsContract = true }
                    .buttonStyle(.pltPrimary)
            } else if rep.state != .notStarted {
                if let mine = facts.contracts.first(where: { $0.id == contract.uid }),
                   let raise = HoursRaise.of(facts, contract: mine, now: now, calendar: calendar) { HoursRaiseCard(raise: raise) }
                mainContent(rep, waiting, facts)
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
    private func hero(_ rep: ContractHoursReport, _ waiting: [Date: Int], _ facts: AppFacts) -> some View {
        if weeklyMinutes <= 0 {
            if let mine = facts.contracts.first(where: { $0.id == contract.uid }), let found = LivedWeek.usual(facts: facts, contract: mine, now: now, calendar: calendar) {
                ReponseHero(label: employer.name, value: "≈ \(Formatting.duration(minutes: found.minutes)) par semaine",
                            note: "D'après \(found.weeks) semaines travaillées")
            } else {
                ReponseHero(label: employer.name, value: "Heures par semaine à renseigner")
            }
        } else if rep.state == .notStarted {
            ReponseHero(label: employer.name, value: "Pas commencé", note: "Début le \(EmploiFormat.date(contract.startDate))")
        } else if let w = rep.current {
            PLTHeroCaption(weekLine(w))
            SemaineCadran(plan: StatsWeekPlan(doneSeconds: w.doneMinutes * 60, remainingByDay: [w.plannedRemainingMinutes * 60],
                                              targetSeconds: w.quotaMinutes > 0 ? w.quotaMinutes * 60 : nil, isLackExcused: w.isLackExcused,
                                              waitingSeconds: (waiting[w.weekStart] ?? 0) * 60),
                          isFinished: w.isComplete)
            if let advice = adviceText(w, usualDayMinutes: rep.usualDayMinutes, facts: facts) { PLTHeroCaption(advice).multilineTextAlignment(.center).frame(maxWidth: .infinity) }
        } else {
            ReponseHero(label: employer.name, value: "Contrat terminé", note: contract.endDate.map { "Le \(EmploiFormat.date($0))" })
        }
    }

    @ViewBuilder
    private func mainContent(_ rep: ContractHoursReport, _ waiting: [Date: Int], _ facts: AppFacts) -> some View {
        alertBanner(rep)
        if let w = rep.current { extraCard(w, facts) }
        if let w = rep.current {
            BarresCarte(title: "Par jour", items: dayItems(w, facts)) {
                if let note = weekNote(w) {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        tallySection(rep, waiting)
        historySection(rep, waiting)
        countersSection(rep)
        DOMention(text: "À vérifier avec ton contrat",
                  detail: "Heures complémentaires, majorations et repos compensateur dépendent de ton contrat et de ta convention.")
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
        if w.leaveMinutes > 0 { parts.append("\(ContractHoursText.hours(w.leaveMinutes)) de congé, retirées du contrat.") }
        if w.isPartial, let end = contract.endDate, end < w.weekEnd { parts.append("Contrat jusqu'au \(EmploiFormat.date(end)).") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Fait en plein, ce qui reste prévu en pointillé (seulement aujourd'hui et après).
    private func dayItems(_ w: WeekBalance, _ facts: AppFacts) -> [PLTBarItem] {
        let unsure: [Date: Int] = HoursWaiting.byDay(facts: facts, in: DateInterval(start: w.weekStart, end: w.weekEnd), now: now, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        return (0..<7).map { (i: Int) -> PLTBarItem in
            let day: Date = ContractHoursBalance.addDays(i, to: w.weekStart, calendar: calendar)
            let done: Int = w.dayDone[i]
            let planned: Int = w.dayPlanned[i]
            let left: Int = day >= today ? max(0, planned - done) : 0
            let waiting: Int = unsure[calendar.startOfDay(for: day)] ?? 0
            var words: String = done > 0 || planned + waiting == 0 ? ContractHoursText.hours(done) : ""
            if waiting > 0 { words += (words.isEmpty ? "" : ", ") + "\(ContractHoursText.hours(waiting)) à confirmer" }
            if planned > 0 && waiting == 0 { words += (words.isEmpty ? "" : ", ") + "prévu \(ContractHoursText.hours(planned))" }
            return PLTBarItem(id: i, label: BilansStats.weekdayInitials[i], done: Double(done), planned: Double(left), waiting: Double(waiting),
                              isCurrent: calendar.isDate(day, inSameDayAs: now), summary: "\(DonneesText.capitalized(BilansStats.weekdayNames[i])), \(words)")
        }
    }

    private func overText(_ d: HoursDistribution) -> String {
        if d.overCount == 0 {
            let count: String = DonneesText.plural(d.weeksCount, "semaine", "semaines")
            return "Contrat jamais dépassé sur \(count)."
        }
        return ContractHoursText.distributionSentence(d, quotaMinutes: d.isSameQuota ? weeklyMinutes : nil)
    }

    // MARK: Répartir ou vérifier (106.3, 106.5, 106.7)

    /// Une seule phrase utile : les créneaux qui manquent, ou ce qu'il faut vérifier au-delà du contrat.
    private func adviceText(_ w: WeekBalance, usualDayMinutes: Int?, facts: AppFacts) -> String? {
        guard let first = ContractHoursBalance.suggestions(for: w).first else { return nil }
        switch first {
        case .nothingToChange:
            return nil
        case .explainOver:
            return ExtraHoursRules.summary(extraParts(w, facts)) ?? "Majoration à vérifier"
        case .placeMissing(let minutes, let days):
            return ContractHoursText.placeMissing(minutes: minutes, days: days, hasPlanning: w.plannedRemainingMinutes > 0,
                                                  usualDayMinutes: usualDayMinutes)
        }
    }

    // MARK: Heures en plus (106.5)

    private func job(_ facts: AppFacts) -> ArgentJob {
        return ArgentJob.from(facts: facts, now: now, calendar: calendar, followed: facts.contracts.first(where: { $0.id == contract.uid }))
    }

    private func extraParts(_ w: WeekBalance, _ facts: AppFacts) -> [ExtraHoursPart] {
        if w.status == .toConfirm { return [] }
        return ExtraHoursRules.parts(worked: w.projectedMinutes, quota: w.quotaMinutes,
                                     rule: ArgentConfig.load(facts: facts, job: job(facts)).rules.overtime(on: w.weekStart))
    }

    /// Les heures au-dessus du contrat, au taux de ta convention, et ce qu'elles rapportent.
    @ViewBuilder
    private func extraCard(_ w: WeekBalance, _ facts: AppFacts) -> some View {
        let parts: [ExtraHoursPart] = extraParts(w, facts)
        if !parts.isEmpty {
            let mine: ArgentJob = job(facts)
            let config: ArgentConfig = ArgentConfig.load(facts: facts, job: mine)
            let hourly: Double? = modules.isActive("pay") ? mine.rate(on: w.weekStart, calendar: calendar).map { NSDecimalNumber(decimal: $0).doubleValue } : nil
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Tes heures en plus")
                PLTListGroup {
                    ForEach(parts.indices, id: \.self) { (i: Int) in
                        PLTRow(title: DonneesText.capitalized(ExtraHoursRules.rate(parts[i].percent)), value: ContractHoursText.hours(parts[i].minutes))
                    }
                    if let rate = hourly {
                        PLTRow(title: "Brut estimé", value: "≈ " + settings.privateMoney(ExtraHoursRules.gross(parts, hourly: rate)))
                    }
                    NavigationLink { PaieConventionView(employer: employer) } label: {
                        PLTRow(title: "Ta convention", subtitle: config.packName + ", à vérifier", showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.pltRow)
                }
                if let limit = ExtraHoursRules.limit(worked: w.projectedMinutes, contract: weeklyMinutes, maxShare: config.rules.complementary?.maxShare) {
                    limitNote(limit)
                }
            }
        }
    }

    @ViewBuilder
    private func limitNote(_ limit: ExtraHoursLimit) -> some View {
        switch limit {
        case .fullTime:
            PLTBanner(kind: .warning, title: "35 h avec un temps partiel",
                      message: "Il faut un avenant signé. Ses heures peuvent être payées sans majoration. À vérifier")
            CTSourceLink(source: ExtraHoursRules.fullTimeSource)
        case .share(let minutes):
            PLTBanner(kind: .warning, title: "Plus de \(ContractHoursText.hours(minutes)) en plus",
                      message: "Ta convention demande un avenant au-delà. Ses heures peuvent être payées sans majoration. À vérifier")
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
                        SessionsView(week: first.weekStart)
                    } label: {
                        PLTRow(symbol: "checklist", tone: .neutral, title: "Confirmer tes sessions",
                               value: DonneesText.plural(count, "semaine non comptée", "semaines non comptées"),
                               showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    // MARK: Historique (106.6)

    /// Tes heures en plus et en moins, semaine par semaine, puis le total.
    @ViewBuilder
    private func tallySection(_ rep: ContractHoursReport, _ waiting: [Date: Int]) -> some View {
        let finished: [WeekBalance] = Array(rep.weeks.filter { (w: WeekBalance) -> Bool in w.isComplete }.suffix(HoursTally.weeksShown))
        if let tally = HoursTally.of(finished.map { (w: WeekBalance) -> HoursGap? in gap(w, waiting) }) {
            PLTCard {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text("\(tally.weeks) dernières semaines")
                        .font(.system(.headline, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Text(tally.net.text)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(tally.net.isMore ? palette.warning : palette.textSecondary)
                }
                PLTTwinFigures(left: (label: "En plus", value: ContractHoursText.hours(tally.more)),
                               right: (label: "En moins", value: ContractHoursText.hours(tally.less)))
            }
        }
    }

    private func deltaText(_ w: WeekBalance, _ waiting: [Date: Int]) -> String {
        if w.status == .toConfirm || (waiting[w.weekStart] ?? 0) > 0 { return "À confirmer" }
        return gap(w, waiting)?.text ?? ""
    }

    private func historyItems(_ weeks: [WeekBalance]) -> [PLTBarItem] {
        return weeks.map { (w: WeekBalance) -> PLTBarItem in
            return PLTBarItem(id: Int(w.weekStart.timeIntervalSince1970), label: "S\(w.isoWeek)", done: Double(w.doneMinutes),
                              summary: "\(rangeText(w)), \(historyDetail(w))")
        }
    }

    /// Une semaine sans rien de noté, ou dont le manque s'explique, n'est pas comparée au quota.
    private func historyDetail(_ w: WeekBalance) -> String {
        if w.isUntracked { return w.leaveDays > 0 ? "En congé" : "Rien de noté" }
        let done: String = ContractHoursText.hours(w.doneMinutes)
        if w.isLackExcused { return w.isPartial ? "\(done), semaine incomplète" : "\(done), semaine avec congé" }
        let total: String = "\(done) sur \(ContractHoursText.hours(w.quotaMinutes))"
        return w.leaveMinutes > 0 ? "\(total), \(ContractHoursText.hours(w.leaveMinutes)) de congé" : total
    }

    @ViewBuilder
    private func historyRow(_ w: WeekBalance, _ waiting: [Date: Int], isLast: Bool) -> some View {
        let title: String = "S\(w.isoWeek), \(rangeText(w))"
        let isWaiting: Bool = (waiting[w.weekStart] ?? 0) > 0
        if w.isUntracked && w.leaveDays == 0 && !isWaiting {
            NavigationLink {
                PlanningImportView(week: w.weekStart)
            } label: {
                PLTRow(title: title, subtitle: historyDetail(w), value: "Ajouter", showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.pltRow)
        } else if !isWaiting && (w.isUntracked || w.isLackExcused) {
            NavigationLink { SessionsView(week: w.weekStart) } label: {
                PLTRow(title: title, subtitle: historyDetail(w), showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.pltRow)
        } else {
            NavigationLink { SessionsView(week: w.weekStart) } label: {
                PLTRow(title: title, subtitle: historyDetail(w), value: deltaText(w, waiting), showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.pltRow)
                .accessibilityLabel("Semaine \(w.isoWeek), \(rangeText(w)), \(historyDetail(w)), \(deltaText(w, waiting))")
        }
    }

    private func historySection(_ rep: ContractHoursReport, _ waiting: [Date: Int]) -> some View {
        let finished: [WeekBalance] = Array(rep.weeks.filter { (w: WeekBalance) -> Bool in w.isComplete }.suffix(HoursTally.weeksShown))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Tes dernières semaines")
            if finished.isEmpty {
                PLTCard {
                    Text("Pas encore de semaine terminée")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                // Une seule semaine : la ligne dessous dit déjà tout.
                if finished.filter({ (w: WeekBalance) -> Bool in !w.isUntracked }).count > 1 {
                    historyChart(finished, distribution: rep.distribution)
                }
                PLTListGroup {
                    ForEach(Array(finished.reversed()), id: \.weekStart) { (w: WeekBalance) in
                        historyRow(w, waiting, isLast: w.weekStart == finished.first?.weekStart)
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
                                       value: "\(ContractHoursText.hours(d.minMinutes)) à \(ContractHoursText.hours(d.maxMinutes))"))
                Text(overText(d))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                if finished.contains(where: { (w: WeekBalance) -> Bool in w.isLackExcused || w.isUntracked || w.leaveDays > 0 }) {
                    Text("Moyenne sans les semaines vides, incomplètes ou en congé.")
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
