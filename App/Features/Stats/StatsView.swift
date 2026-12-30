import SwiftUI
import SwiftData

/// Les pages de Stats.
enum StatsSection: String, CaseIterable, Identifiable {
    case week
    case month
    case year
    case pay

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .week: return "Semaine"
        case .month: return "Mois"
        case .year: return "Année"
        case .pay: return "Paie"
        }
    }

    /// Période du calcul d'heures (la paie se calcule au mois).
    var period: StatsPeriod { return self == .week ? .week : .month }
}

/// Tout ce dont dépend la paie du mois affiché.
private struct StatsPayKey: Equatable {
    let facts: AppFacts
    let month: Date
    let netRatio: Double
    let revision: Int
    let minute: Int
}

/// Onglet Statistiques : la semaine en cadran, le mois en net cumulé, et la paie. Les calculs sont dans StatsAggregator,
/// StatsWeekPlan et PayCalculator.
struct StatsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Query(sort: \Contract.startDate, order: .reverse) private var contracts: [Contract]
    @Query(sort: \PayRate.effectiveDate) private var payRates: [PayRate]
    /// Ce qui tourne en ce moment : la couleur de la page.
    @Query(filter: #Predicate<WorkSession> { $0.endDate == nil }, sort: \WorkSession.startDate) private var underway: [WorkSession]
    @AppStorage(PayPreferences.Key.netRatio) private var netRatio: Double = PayPreferences.defaultNetRatio
    @AppStorage(PayPreferences.Key.hideAmounts) private var hideAmounts: Bool = false

    @State private var chosen: StatsSection
    /// 0 = la période en cours, -1 = la précédente, etc.
    @State private var offset: Int = 0
    /// Activité du graphique, quand il y a du taf et des cours.
    @State private var charted: ActivityType = .work
    @State private var revealed: Bool = false
    @State private var showAdd: Bool = false
    /// La paie du mois affiché, refaite seulement quand quelque chose change.
    @State private var payMemo: Memo<StatsPayKey, PaieMois?> = Memo()

    private let isRoot: Bool

    /// `isRoot` faux : ouvert depuis Outils ou un widget, avec sa barre et son retour.
    init(isRoot: Bool = true, opening: StatsSection = .week) {
        self.isRoot = isRoot
        _chosen = State(initialValue: opening)
    }

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        if section == .pay {
            PaiePage(isRoot: isRoot, tone: tone) { header([]) }
        } else if section == .year {
            YearPage(isRoot: isRoot, tone: tone) { header([]) }
        } else {
            // Une session en cours fait avancer les heures : la page suit, minute par minute.
            TimelineView(.periodic(from: Date(), by: 60)) { timeline in
                let now: Date = max(timeline.date, Date())
                FactsReader { (facts: AppFacts) in hoursPage(now: now, facts: facts) }
            }
            .sheet(isPresented: $showAdd) {
                SessionAjoutView()
            }
        }
    }

    // MARK: Données

    private func isShown(_ page: StatsSection) -> Bool {
        switch page {
        case .week, .month: return true
        case .year: return modules.isActive("recaps")
        case .pay: return modules.isActive("pay")
        }
    }

    /// Paie ou bilans éteints entre-temps : retour au mois.
    private var section: StatsSection { return isShown(chosen) ? chosen : .month }

    private var period: StatsPeriod { return section.period }

    /// Couleur de la session en cours, neutre sinon.
    private var tone: PLTTone {
        return underway.last?.activity.tone ?? .neutral
    }

    private func inputs(_ facts: AppFacts) -> [DaySessionInput] {
        return facts.sessions.filter { $0.isConfirmed }.map { (s: SessionFact) -> DaySessionInput in
            DaySessionInput(id: s.id, start: s.start, end: s.end, activity: s.activity, chosenStart: s.chosenStart, chosenEnd: s.chosenEnd,
                            unpaid: s.unpaid)
        }
    }

    private var reference: Date {
        return StatsAggregator.shifted(reference: Date(), period: period, by: offset, calendar: calendar)
    }

    private func aggregate(_ day: Date, _ inputs: [DaySessionInput], now: Date) -> StatsResult {
        return StatsAggregator.aggregate(period: period, reference: day, inputs: inputs,
                                         base: settings.calculationBase, now: now, calendar: calendar)
    }

    private func unconfirmedCount(_ r: StatsResult, facts: AppFacts) -> Int {
        return facts.sessions.filter { (s: SessionFact) -> Bool in
            !s.isConfirmed && s.start < r.end && (s.end ?? Date()) > r.start
        }.count
    }

    /// Contrat du jour regardé : aujourd'hui, ou le dernier jour d'une semaine passée.
    private func plan(_ r: StatsResult, activity: ActivityType, facts all: AppFacts, now: Date) -> StatsWeekPlan {
        let lastDay: Date = calendar.date(byAdding: .day, value: -1, to: r.end) ?? now
        let day: Date = min(now, lastDay)
        let current: ContractFact? = activity == .work ? all.weekContract(on: day, calendar: calendar) : nil
        let away: [LeaveFact] = all.leaves
        let facts: [ShiftFact] = all.shifts
            .filter { (s: ShiftFact) -> Bool in s.end > r.start && s.start < r.end }
            .filter { (s: ShiftFact) -> Bool in
                // Taf d'un autre employeur : pas dans ce contrat.
                return activity != .work || current?.isSum != false || s.employerID == nil || s.employerID == current?.employerID
            }
        let coming: [ShiftFact] = facts.filter { !PlanningWeekRules.isOnLeave($0, leaves: away, calendar: calendar) }
        let remaining: [Int] = StatsWeekPlan.remaining(days: r.days.map { $0.day }, shifts: coming, activity: activity, now: now, calendar: calendar)
        let done: Int = activity == .work ? r.workSeconds : r.studySeconds
        guard activity == .work, let contract = current, contract.weeklyHours > 0 else {
            return StatsWeekPlan(doneSeconds: done, remainingByDay: remaining, targetSeconds: nil, waitingByDay: activity == .work ? waitingDays(r, facts: all, now: now) : [])
        }
        // Même quota que Mon contrat.
        let input: HoursContractInput = ContractHoursInputs.contract(contract, among: all.contracts, calendar: calendar)
        let days: [HoursSessionInput] = r.days.filter { $0.workSeconds > 0 }.map { (d: StatsDay) -> HoursSessionInput in
            HoursSessionInput(start: d.day, end: d.day.addingTimeInterval(60), minutes: d.workSeconds / 60, seconds: d.workSeconds)
        }
        let leave: HoursLeave = ContractHoursInputs.split(shifts: facts, leaves: away, contract: contract, calendar: calendar).leave
        let target: HoursWeekTarget? = ContractHoursBalance.target(contract: input, week: DateInterval(start: r.start, end: r.end), sessions: days,
                                                                   leave: leave, now: now, calendar: calendar)
        // Ce qui est prévu compte aussi : la semaine n'est courte que s'il manque encore des heures une fois le planning fait.
        let waiting: [Int] = waitingDays(r, facts: all, now: now)
        return StatsWeekPlan(doneSeconds: done, remainingByDay: remaining, targetSeconds: target.map { $0.minutes * 60 },
                             isLackExcused: target?.isLackExcused ?? false, waitingSeconds: period == .week ? waiting.reduce(0, +) : 0, waitingByDay: waiting)
    }

    /// Secondes à confirmer, jour par jour.
    private func waitingDays(_ r: StatsResult, facts: AppFacts, now: Date) -> [Int] {
        let known: [Date: Int] = HoursWaiting.byDay(facts: facts, in: DateInterval(start: r.start, end: r.end), now: now, calendar: calendar)
        return known.isEmpty ? [] : r.days.map { (known[$0.day] ?? 0) * 60 }
    }

    /// Le mois de paie, nil sans module, contrat ou taux.
    private func pay(_ monthStart: Date, now: Date) -> PaieMois? {
        guard modules.isActive("pay"), let contract = PaieMois.defaultContract(contracts, today: now),
              !PaieData.rateEntries(contract: contract, payRates: payRates).isEmpty else { return nil }
        let near = PaieMois.near(monthStart, context: context, calendar: calendar)
        return PaieMois.compute(contract: contract, sessions: near.sessions, payRates: payRates, shifts: near.shifts, monthStart: monthStart,
                                base: settings.calculationBase, netRatio: netRatio, now: now, calendar: calendar)
    }

    // MARK: Page des heures

    private func hoursPage(now: Date, facts: AppFacts) -> some View {
        let confirmed: [DaySessionInput] = inputs(facts)
        let r: StatsResult = aggregate(reference, confirmed, now: now)
        // Semaine en cours : on la compare au même moment de la semaine d'avant, pas à la semaine entière.
        let sameMoment: Date = StatsAggregator.shifted(reference: now, period: period, by: -1, calendar: calendar)
        let earlier: [DaySessionInput] = offset == 0 ? confirmed.filter { $0.start < sameMoment } : confirmed
        let before: StatsResult = aggregate(StatsAggregator.shifted(reference: reference, period: period, by: -1, calendar: calendar), earlier, now: now)
        let work: StatsWeekPlan = plan(r, activity: .work, facts: facts, now: now)
        let study: StatsWeekPlan = plan(r, activity: .education, facts: facts, now: now)
        let monthStart: Date = PaieView.firstOfMonth(r.start < now && now < r.end ? now : r.start)
        let mois: PaieMois? = payMemo(StatsPayKey(facts: facts, month: monthStart, netRatio: netRatio, revision: DataRevision.shared.current,
                                                  minute: Int(now.timeIntervalSinceReferenceDate / 60))) { pay(monthStart, now: now) }
        return PLTHeroScreen(title: "Statistiques", isRoot: isRoot, tone: tone, hero: {
            header(confirmed)
            periodNav
            Group {
                if section == .week {
                    weekHero(r, work: work, study: study)
                } else {
                    monthHero(r, mois: mois)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .pltPeriodSwipe(canGoForward: offset < 0, move: step)
        }, content: {
            if r.isEmpty && work.remainingSeconds == 0 && study.remainingSeconds == 0 {
                emptyPeriod
            } else {
                chart(r, work: work, study: study, now: now)
            }
            if modules.isActive("recaps") && !r.isEmpty { recap(facts) }
            if offset == 0 { SmartStrip(spot: .stats) }
            if let mois = mois, mois.hasPay { payCard(mois) }
            if !r.isEmpty { details(r, before: before, now: now, inputs: confirmed, facts: facts) }
            if modules.isActive("recaps") && !r.isEmpty {
                if section == .week {
                    FreeTimeSection(facts: facts, offset: offset).id("weekly_balance")
                } else {
                    monthReport(r, facts: facts)
                }
            }
            notes(r, facts: facts)
            basePicker
            if !r.isEmpty { ToolGroup(spot: section == .week ? .weekStats : .monthStats) }
        })
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !isRoot { pageIcons(confirmed) }
            }
        }
    }

    /// Le récap plein écran de la période affichée.
    private func recap(_ facts: AppFacts) -> some View {
        let interval: DateInterval = period == .week ? FactPeriods.week(reference, calendar: calendar) : FactPeriods.month(reference, calendar: calendar)
        return RetroEntry(kind: period == .week ? .week : .month, interval: interval, facts: facts)
    }

    private func monthReport(_ r: StatsResult, facts: AppFacts) -> some View {
        BilanSection(interval: DateInterval(start: r.start, end: r.end), previous: FactPeriods.month(r.start, calendar: calendar, offset: -1), title: periodTitle,
                     isFinished: offset < 0, facts: facts.confirmed)
    }

    private var emptyPeriod: some View {
        PLTEmptyState(symbol: "chart.bar", title: "Aucune session confirmée",
                      actionTitle: "Ajouter une session", action: { showAdd = true })
    }

    // MARK: Tête

    private func header(_ inputs: [DaySessionInput]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if isRoot {
                PLTRootHeader(title: "Statistiques") {
                    headerIcons(inputs)
                }
            }
            Picker("Page", selection: sectionBinding) {
                ForEach(StatsSection.allCases.filter { isShown($0) }) { (s: StatsSection) in
                    Text(s.title).tag(s)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private func headerIcons(_ inputs: [DaySessionInput]) -> some View {
        pageIcons(inputs)
        NavigationLink {
            PLTLazyScreen { ReglagesView() }
        } label: {
            PLTHeroIcon(systemName: "gearshape")
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel("Réglages")
    }

    @ViewBuilder
    private func pageIcons(_ inputs: [DaySessionInput]) -> some View {
        if modules.isActive("pay") && (section == .month || section == .pay) {
            Button {
                hideAmounts.toggle()
                revealed = false
            } label: {
                PLTHeroIcon(systemName: hideAmounts ? "eye.slash.fill" : "eye.fill")
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel(hideAmounts ? "Afficher les montants" : "Masquer les montants")
        }
        if modules.isActive("share_summary") && (section == .week || section == .month) {
            ShareLink(item: shareText(inputs)) {
                PLTHeroIcon(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Partager mes heures")
        }
    }

    private var sectionBinding: Binding<StatsSection> {
        return Binding<StatsSection>(get: { section }, set: { (value: StatsSection) in
            chosen = value
            offset = 0
            revealed = false
        })
    }

    private var periodNav: some View {
        VStack(spacing: Theme.Spacing.xs) {
            periodArrows
            // À une période près, la flèche suffit.
            if offset < -1 {
                Button(period == .week ? "Cette semaine" : "Ce mois-ci") {
                    offset = 0
                    revealed = false
                }
                .buttonStyle(.pltText)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var periodArrows: some View {
        DOPeriodNav(title: periodTitle,
                    previousLabel: period == .week ? "Semaine précédente" : "Mois précédent",
                    nextLabel: period == .week ? "Semaine suivante" : "Mois suivant",
                    canGoForward: offset < 0, move: step)
    }

    private func step(_ delta: Int) {
        offset = min(0, offset + delta)
        revealed = false
    }

    private var periodTitle: String {
        let r: (start: Date, end: Date) = StatsAggregator.range(period: period, reference: reference, calendar: calendar)
        switch period {
        case .month:
            return PaieFormat.monthTitle(r.start, calendar: calendar)
        case .week:
            if offset == 0 { return "Cette semaine" }
            let last: Date = calendar.date(byAdding: .day, value: -1, to: r.end) ?? r.end
            let sameMonth: Bool = calendar.component(.month, from: r.start) == calendar.component(.month, from: last)
            let from: String = Formatting.formatter(sameMonth ? "d" : "d MMM", calendar: calendar).string(from: r.start)
            let to: String = Formatting.formatter(sameMonth ? "d MMMM" : "d MMM", calendar: calendar).string(from: last)
            return DonneesText.ordinal("Du \(from) au \(to)")
        }
    }

    /// Le cadran du taf, ou celui des cours quand il n'y a pas de taf du tout.
    @ViewBuilder
    private func weekHero(_ r: StatsResult, work: StatsWeekPlan, study: StatsWeekPlan) -> some View {
        let showsStudy: Bool = work.plannedSeconds == 0 && work.targetSeconds == nil && study.plannedSeconds > 0
        SemaineCadran(plan: showsStudy ? study : work, tone: showsStudy ? .study : .work, isFinished: offset < 0)
        if r.studySeconds > 0 && !showsStudy {
            PLTHeroCaption(DonneesText.glued("Cours \(Formatting.duration(seconds: r.studySeconds))"))
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func monthHero(_ r: StatsResult, mois: PaieMois?) -> some View {
        if let mois = mois, mois.hasPay {
            PaieNetHero(revealed: $revealed, mois: mois, settings: settings, monthTitle: periodTitle)
        } else {
            ReponseHero(label: "Taf", value: Formatting.duration(seconds: r.workSeconds),
                        note: r.studySeconds > 0 ? DonneesText.glued("Cours \(Formatting.duration(seconds: r.studySeconds))") : nil)
        }
    }

    // MARK: Jour par jour

    private func items(_ r: StatsResult, plan: StatsWeekPlan, activity: ActivityType, now: Date) -> [PLTBarItem] {
        let isWeek: Bool = period == .week
        return r.days.indices.map { (index: Int) -> PLTBarItem in
            let day: StatsDay = r.days[index]
            let done: Int = activity == .work ? day.workSeconds : day.studySeconds
            let left: Int = plan.remainingByDay.indices.contains(index) ? plan.remainingByDay[index] : 0
            let weekday: String = BilansStats.weekdayNames[BilansStats.weekdayIndex(day.day, calendar: calendar) - 1]
            let name: String = isWeek ? DonneesText.capitalized(weekday) : Formatting.dayTitle(day.day, calendar: calendar)
            let waiting: Int = plan.waitingByDay.indices.contains(index) ? plan.waitingByDay[index] : 0
            var text: String = done > 0 || left + waiting == 0 ? DonneesText.glued(Formatting.duration(seconds: done)) : ""
            if waiting > 0 { text += (text.isEmpty ? "" : ", ") + DonneesText.glued(Formatting.duration(seconds: waiting)) + " à confirmer" }
            if left > 0 { text += (text.isEmpty ? "" : ", ") + "prévu " + DonneesText.glued(Formatting.duration(seconds: left)) }
            return PLTBarItem(id: index, label: isWeek ? String(weekday.prefix(3)).capitalized : "", done: Double(done), planned: Double(left), waiting: Double(waiting),
                              isCurrent: calendar.isDate(day.day, inSameDayAs: now), summary: "\(name), \(text)")
        }
    }

    private func chart(_ r: StatsResult, work: StatsWeekPlan, study: StatsWeekPlan, now: Date) -> some View {
        let hasStudy: Bool = study.plannedSeconds > 0
        let hasWork: Bool = work.plannedSeconds > 0
        let activity: ActivityType = hasStudy && (charted == .education || !hasWork) ? .education : .work
        let list: [PLTBarItem] = items(r, plan: activity == .work ? work : study, activity: activity, now: now)
        return BarresCarte(title: "Par jour", items: list, tone: activity.tone) {
            if period == .month {
                HStack {
                    Text("1er")
                    Spacer()
                    Text("\(list.count)")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            }
            if hasStudy && hasWork {
                Picker("Activité", selection: $charted) {
                    Text("Taf").tag(ActivityType.work)
                    Text("Cours").tag(ActivityType.education)
                }
                .pickerStyle(.segmented)
            }
        }
        // Une autre période repart du jour par défaut.
        .id("\(section.rawValue)\(offset)")
    }

    // MARK: Argent

    /// Semaine : le net du mois, qui ouvre la page Mois. Mois : le ticket court.
    @ViewBuilder
    private func payCard(_ mois: PaieMois) -> some View {
        let money: PaieMontants = PaieMontants(settings: settings, isMasked: hideAmounts && !revealed)
        let d: PayDetailResult = mois.detail
        if section == .week {
            Button { openMonth(d.month) } label: {
                PLTCard {
                    HStack(spacing: Theme.Spacing.s) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            Text(PaieFormat.monthTitle(monthDate(d.month), calendar: calendar))
                                .font(.system(.headline, design: .rounded))
                            Text("net estimé")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                            // En très grand texte, le montant passe dessous.
                            if typeSize.isAccessibilitySize { GrandChiffre(money.about(mois.netCents), size: 30) }
                        }
                        Spacer(minLength: Theme.Spacing.s)
                        if !typeSize.isAccessibilitySize { GrandChiffre(money.about(mois.netCents), size: 30) }
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(palette.textTertiary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Ouvre le mois")
        } else {
            PLTTicket(resultLabel: "Net estimé", result: money.about(mois.netCents)) {
                if mois.monthly == nil {
                    PLTTicketLine(label: "Heures comptées", value: Formatting.duration(seconds: d.month.retainedSeconds))
                } else {
                    PaieMoisLignes(mois: mois)
                }
                PLTTicketLine(label: "Brut estimé", value: money.about(mois.grossCents))
                PLTTicketLine(label: "Net sur brut", value: "× " + PaieFormat.ratioText(PayPreferences.clampedRatio(netRatio)))
            }
        }
    }

    /// Le mois affiché sur la carte, pas forcément celui d'aujourd'hui.
    private func openMonth(_ month: PayMonthResult) {
        let gap: Int = calendar.dateComponents([.month], from: PaieView.firstOfMonth(Date()), to: monthDate(month)).month ?? 0
        chosen = .month
        offset = min(0, gap)
        revealed = false
    }

    private func monthDate(_ month: PayMonthResult) -> Date {
        return calendar.date(from: DateComponents(year: month.year, month: month.month, day: 1)) ?? Date()
    }

    // MARK: Détails

    /// Total, exact, moyenne et écart, une ligne par activité.
    private func details(_ r: StatsResult, before: StatsResult, now: Date, inputs: [DaySessionInput], facts: AppFacts) -> some View {
        let earlier: Date = StatsAggregator.shifted(reference: r.start, period: .month, by: -1, calendar: calendar)
        let months: [StatsMonthPace] = period == .week ? [] : [r.start, earlier].map { (day: Date) -> StatsMonthPace in
            StatsMonthPace.of(month: day, inputs: inputs, leaves: facts.leaves, base: settings.calculationBase, now: now, calendar: calendar)
        }
        let hasPace: Bool = months.first.map { $0.workSeconds != nil || $0.studySeconds != nil } ?? false
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Détails")
            PLTListGroup {
                PLTRow(symbol: ActivityType.work.symbolName, tone: .work, title: "Taf",
                       subtitle: average(total: r.workSeconds, exact: r.workExactSeconds, days: r.workDayCount),
                       value: Formatting.duration(seconds: r.workSeconds))
                PLTRow(symbol: ActivityType.education.symbolName, tone: .study, title: "Cours",
                       subtitle: average(total: r.studySeconds, exact: r.studyExactSeconds, days: r.studyDayCount),
                       value: Formatting.duration(seconds: r.studySeconds), showsSeparator: period == .week ? before.workSeconds + before.studySeconds > 0 : hasPace)
                if period == .week {
                    let then: String = offset == 0 ? "la semaine d'avant, au même moment" : "la semaine d'avant"
                    // Face à une semaine vide, l'écart ne dirait que le total déjà écrit au-dessus.
                    if before.workSeconds > 0 {
                        PLTRow(title: "Écart de taf", subtitle: "\(DonneesText.glued(Formatting.duration(seconds: before.workSeconds))) \(then)",
                               value: StatsAggregator.signedDuration(seconds: r.workSeconds - before.workSeconds), showsSeparator: before.studySeconds > 0)
                    }
                    if before.studySeconds > 0 {
                        PLTRow(title: "Écart de cours", subtitle: "\(DonneesText.glued(Formatting.duration(seconds: before.studySeconds))) \(then)",
                               value: StatsAggregator.signedDuration(seconds: r.studySeconds - before.studySeconds), showsSeparator: false)
                    }
                } else if hasPace {
                    paceRows(months[0], before: months[1], month: Formatting.formatter("LLLL", calendar: calendar).string(from: earlier))
                }
            }
        }
    }

    /// Mois : le rythme par semaine entière, face à celui du mois d'avant.
    @ViewBuilder
    private func paceRows(_ pace: StatsMonthPace, before: StatsMonthPace, month name: String) -> some View {
        if let work = pace.workSeconds {
            PLTRow(title: "Taf par semaine", subtitle: StatsMonthPace.gapText(work, before: before.workSeconds, month: name),
                   value: Formatting.duration(seconds: work), showsSeparator: pace.studySeconds != nil)
        }
        if let study = pace.studySeconds {
            PLTRow(title: "Cours par semaine", subtitle: StatsMonthPace.gapText(study, before: before.studySeconds, month: name),
                   value: Formatting.duration(seconds: study), showsSeparator: false)
        }
    }

    /// « 5 h 24 par jour, sur 2 jours. Exact 10 h 41 » : l'exact seulement quand la base arrondit.
    private func average(total: Int, exact: Int, days: Int) -> String? {
        if days == 0 { return nil }
        let mean: Int = StatsAggregator.averagePerActiveDay(totalSeconds: total, activeDays: days)
        let text: String = "\(DonneesText.glued(Formatting.duration(seconds: mean))) par jour, sur \(DonneesText.plural(days, "jour", "jours"))"
        if settings.calculationBase != .fullHours { return text }
        return text + ". Exact " + DonneesText.glued(Formatting.duration(seconds: exact))
    }

    @ViewBuilder
    private func notes(_ r: StatsResult, facts: AppFacts) -> some View {
        let waiting: Int = unconfirmedCount(r, facts: facts)
        let asks: Bool = waiting > 0 || r.hasProvisional
        PLTListGroup {
            NavigationLink {
                if asks { SessionsView(filter: .toConfirm) } else if section == .week { SessionsView(week: reference) } else { SessionsView() }
            } label: {
                PLTRow(title: "Sessions", value: waiting > 0 ? "\(waiting) à confirmer" : (r.hasProvisional ? "Une heure à choisir" : nil),
                       showsChevron: true, showsSeparator: false)
            }
            .buttonStyle(.pltRow)
        }
        if r.hasLive {
            DOMention(text: "Session en cours comprise.")
        }
    }

    private var basePicker: some View {
        PLTCard {
            PLTPickerRow("Compter en", selection: Binding<CalculationBase>(get: { settings.calculationBase },
                                                                              set: { (base: CalculationBase) in
                                                                                  settings.calculationBase = base
                                                                                  LiveActivityService.sessionDidChange()
                                                                              })) {
                ForEach(CalculationBase.allCases) { (b: CalculationBase) in
                    Text(b.title).tag(b)
                }
            }
        }
    }

    /// Texte partageable de la période affichée (module share_summary).
    private func shareText(_ inputs: [DaySessionInput]) -> String {
        return HoursSummaryText.build(period: period, reference: reference, inputs: inputs,
                                      base: settings.calculationBase, now: Date(), calendar: calendar)
    }
}
