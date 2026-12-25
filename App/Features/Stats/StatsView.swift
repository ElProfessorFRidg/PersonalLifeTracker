import SwiftUI
import SwiftData

/// Les trois pages de Stats.
enum StatsSection: String, CaseIterable, Identifiable {
    case week
    case month
    case pay

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .week: return "Semaine"
        case .month: return "Mois"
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
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]
    @Query(sort: \Contract.startDate, order: .reverse) private var contracts: [Contract]
    @Query(sort: \PayRate.effectiveDate) private var payRates: [PayRate]
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query(sort: \LeaveEntry.startDay) private var leaves: [LeaveEntry]
    @AppStorage(PayPreferences.Key.netRatio) private var netRatio: Double = PayPreferences.defaultNetRatio
    @AppStorage(PayPreferences.Key.hideAmounts) private var hideAmounts: Bool = false

    @State private var chosen: StatsSection = .week
    /// 0 = la période en cours, -1 = la précédente, etc.
    @State private var offset: Int = 0
    /// Activité du graphique, quand il y a du taf et des cours.
    @State private var charted: ActivityType = .work
    @State private var revealed: Bool = false
    @State private var showAdd: Bool = false
    /// La paie du mois affiché, refaite seulement quand quelque chose change.
    @State private var payMemo: Memo<StatsPayKey, PaieMois?> = Memo()

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        if section == .pay {
            PaiePage(isRoot: true, tone: tone) { header([]) }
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

    /// Paie éteinte entre-temps : retour au mois.
    private var section: StatsSection {
        return chosen == .pay && !modules.isActive("pay") ? .month : chosen
    }

    private var period: StatsPeriod { return section.period }

    /// Couleur de la session en cours, neutre sinon.
    private var tone: PLTTone {
        return sessions.last(where: { $0.endDate == nil })?.activity.tone ?? .neutral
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

    private func unconfirmedCount(_ r: StatsResult) -> Int {
        return sessions.filter { (s: WorkSession) -> Bool in
            !s.isConfirmed && s.startDate < r.end && (s.endDate ?? Date()) > r.start
        }.count
    }

    /// Contrat du jour regardé : aujourd'hui, ou le dernier jour d'une semaine passée.
    private func contract(on day: Date) -> Contract? {
        let start: Date = calendar.startOfDay(for: day)
        return contracts.first(where: { (c: Contract) -> Bool in
            if calendar.startOfDay(for: c.startDate) > start { return false }
            guard let end = c.endDate else { return true }
            return calendar.startOfDay(for: end) >= start
        })
    }

    private func plan(_ r: StatsResult, activity: ActivityType, now: Date) -> StatsWeekPlan {
        let lastDay: Date = calendar.date(byAdding: .day, value: -1, to: r.end) ?? now
        let day: Date = min(now, lastDay)
        let current: Contract? = activity == .work ? contract(on: day) : nil
        let employerUID: UUID? = current?.employer?.uid
        let away: [LeaveFact] = leaves.map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID)
        }
        let facts: [ShiftFact] = shifts
            .filter { (s: PlannedShift) -> Bool in s.end > r.start && s.start < r.end }
            .map { (s: PlannedShift) -> ShiftFact in
                ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, employerID: s.employerUID)
            }
            .filter { (s: ShiftFact) -> Bool in
                // Taf d'un autre employeur : pas dans ce contrat.
                return activity != .work || current == nil || s.employerID == nil || s.employerID == employerUID
            }
        let coming: [ShiftFact] = facts.filter { !PlanningWeekRules.isOnLeave($0, leaves: away, calendar: calendar) }
        let remaining: [Int] = StatsWeekPlan.remaining(days: r.days.map { $0.day }, shifts: coming, activity: activity, now: now, calendar: calendar)
        let done: Int = activity == .work ? r.workSeconds : r.studySeconds
        guard activity == .work, let contract = current, contract.weeklyHours > 0 else {
            return StatsWeekPlan(doneSeconds: done, remainingByDay: remaining, targetSeconds: nil)
        }
        // Même quota que Mon contrat.
        let input: HoursContractInput = HoursContractInput(weeklyMinutes: Int((contract.weeklyHours * 60).rounded()),
                                                           start: contract.startDate, end: contract.endDate)
        let days: [HoursSessionInput] = r.days.filter { $0.workSeconds > 0 }.map { (d: StatsDay) -> HoursSessionInput in
            HoursSessionInput(start: d.day, end: d.day.addingTimeInterval(60), minutes: d.workSeconds / 60)
        }
        let leave: HoursLeave = ContractHoursInputs.split(shifts: facts, leaves: away, employerID: employerUID, calendar: calendar).leave
        let target: HoursWeekTarget? = ContractHoursBalance.target(contract: input, week: DateInterval(start: r.start, end: r.end), sessions: days,
                                                                   leave: leave, now: now, calendar: calendar)
        // Ce qui est prévu compte aussi : la semaine n'est courte que s'il manque encore des heures une fois le planning fait.
        let waiting: Int = period != .week ? 0 : HoursWaiting.byWeek(sessions: sessions, shifts: shifts, leaves: leaves, base: settings.calculationBase,
                                                                     from: r.start, count: 1, now: now, calendar: calendar)[r.start] ?? 0
        return StatsWeekPlan(doneSeconds: done, remainingByDay: remaining, targetSeconds: target.map { $0.minutes * 60 },
                             isLackExcused: target?.isLackExcused ?? false, waitingSeconds: waiting * 60)
    }

    /// Le mois de paie, nil sans module, contrat ou taux.
    private func pay(_ monthStart: Date, now: Date) -> PaieMois? {
        guard modules.isActive("pay"), let contract = PaieMois.defaultContract(contracts, today: now),
              !PaieData.rateEntries(contract: contract, payRates: payRates).isEmpty else { return nil }
        return PaieMois.compute(contract: contract, sessions: sessions, payRates: payRates, shifts: shifts, monthStart: monthStart,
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
        let work: StatsWeekPlan = plan(r, activity: .work, now: now)
        let study: StatsWeekPlan = plan(r, activity: .education, now: now)
        let monthStart: Date = PaieView.firstOfMonth(r.start < now && now < r.end ? now : r.start)
        let mois: PaieMois? = payMemo(StatsPayKey(facts: facts, month: monthStart, netRatio: netRatio, revision: DataRevision.shared.current,
                                                  minute: Int(now.timeIntervalSinceReferenceDate / 60))) { pay(monthStart, now: now) }
        return PLTHeroScreen(title: "Statistiques", isRoot: true, tone: tone, hero: {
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
            if !r.isEmpty { details(r, before: before, now: now, inputs: confirmed) }
            notes(r)
            basePicker
            if !r.isEmpty { ToolGroup(spot: section == .week ? .weekStats : .monthStats) }
        })
    }

    /// Le récap plein écran de la période affichée.
    private func recap(_ facts: AppFacts) -> some View {
        let interval: DateInterval = period == .week ? FactPeriods.week(reference, calendar: calendar) : FactPeriods.month(reference, calendar: calendar)
        return RetroEntry(kind: period == .week ? .week : .month, interval: interval, facts: facts)
    }

    private var emptyPeriod: some View {
        PLTEmptyState(symbol: "chart.bar", title: "Aucune session confirmée",
                      actionTitle: "Ajouter une session", action: { showAdd = true })
    }

    // MARK: Tête

    private func header(_ inputs: [DaySessionInput]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PLTRootHeader(title: "Statistiques") {
                headerIcons(inputs)
            }
            Picker("Page", selection: sectionBinding) {
                ForEach(StatsSection.allCases.filter { $0 != .pay || modules.isActive("pay") }) { (s: StatsSection) in
                    Text(s.title).tag(s)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private func headerIcons(_ inputs: [DaySessionInput]) -> some View {
        if modules.isActive("pay") && section != .week {
            Button {
                hideAmounts.toggle()
                revealed = false
            } label: {
                PLTHeroIcon(systemName: hideAmounts ? "eye.slash.fill" : "eye.fill")
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel(hideAmounts ? "Afficher les montants" : "Masquer les montants")
        }
        if modules.isActive("share_summary") && section != .pay {
            ShareLink(item: shareText(inputs)) {
                PLTHeroIcon(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Partager mes heures")
        }
        NavigationLink {
            ReglagesView()
        } label: {
            PLTHeroIcon(systemName: "gearshape")
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel("Réglages")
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
            var text: String = done > 0 || left == 0 ? DonneesText.glued(Formatting.duration(seconds: done)) : ""
            if left > 0 { text += (text.isEmpty ? "" : ", ") + "prévu " + DonneesText.glued(Formatting.duration(seconds: left)) }
            return PLTBarItem(id: index, label: isWeek ? String(weekday.prefix(3)).capitalized : "", done: Double(done), planned: Double(left),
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
    private func details(_ r: StatsResult, before: StatsResult, now: Date, inputs: [DaySessionInput]) -> some View {
        let away: [LeaveFact] = leaves.map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID)
        }
        let earlier: Date = StatsAggregator.shifted(reference: r.start, period: .month, by: -1, calendar: calendar)
        let months: [StatsMonthPace] = period == .week ? [] : [r.start, earlier].map { (day: Date) -> StatsMonthPace in
            StatsMonthPace.of(month: day, inputs: inputs, leaves: away, base: settings.calculationBase, now: now, calendar: calendar)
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
    private func notes(_ r: StatsResult) -> some View {
        let waiting: Int = unconfirmedCount(r)
        if waiting > 0 || r.hasProvisional {
            NavigationLink {
                SessionsView(filter: .toConfirm)
            } label: {
                PLTListGroup {
                    if waiting > 0 {
                        PLTRow(title: "Pas comptées", value: "\(waiting) à confirmer", showsChevron: true, showsSeparator: r.hasProvisional)
                    }
                    if r.hasProvisional {
                        PLTRow(title: "Une heure reste à choisir", value: "Exacte", showsChevron: true, showsSeparator: false)
                    }
                }
            }
            .buttonStyle(.pltRow)
        }
        if r.hasLive {
            DOMention(text: "Session en cours comprise.")
        }
    }

    private var basePicker: some View {
        PLTCard {
            PLTPickerRow("Base de calcul", selection: Binding<CalculationBase>(get: { settings.calculationBase },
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
