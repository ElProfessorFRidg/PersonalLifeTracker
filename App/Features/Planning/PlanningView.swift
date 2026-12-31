import SwiftUI
import SwiftData

/// Tout ce dont dépendent les semaines du planning.
private struct PlanningKey: Equatable {
    let facts: AppFacts
    let active: Set<String>
    let revision: Int
    let minute: Int
}

/// Onglet Planning (section 91) : le prochain taf, ce qui attend une réponse, puis les semaines à la suite. Le titre ouvre le mois.
struct PlanningView: View {
    @Environment(ModuleStore.self) private var modules
    /// Ouvre directement le mois en cours (captures).
    var startsOnMonth: Bool = false
    /// Heure du dernier calcul. Changée au retour sur l'onglet et après une réponse gardée hors de la base.
    @State private var now: Date = Date()
    /// Un an et demi de semaines : refait seulement quand quelque chose change, pas à chaque passage sur l'onglet.
    @State private var memo: Memo<PlanningKey, PlanningHorizonData> = Memo()

    var body: some View {
        let current: Date = max(now, Date())
        let active: Set<String> = planningActiveIDs(modules)
        return FactsReader { (facts: AppFacts) in
            let key: PlanningKey = PlanningKey(facts: facts, active: active, revision: DataRevision.shared.current,
                                               minute: Int(current.timeIntervalSinceReferenceDate / 60))
            PlanningScreen(data: memo(key) { PlanningHorizonData(facts: facts, active: active, now: current, calendar: PlanningSupport.calendar) },
                           month: startsOnMonth ? current : nil, refresh: { now = Date() })
        }
        .onAppear { now = Date() }
    }
}

private struct PlanningScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(AppSettings.self) private var settings
    let data: PlanningHorizonData
    let refresh: () -> Void

    @State private var route: PlanningRoute = PlanningRoute()
    /// Nil : à partir de maintenant. Sinon : ce mois-là, en entier.
    @State private var month: Date?
    @State private var showsImport: Bool = false
    @State private var team: [EchMember] = []
    @State private var showsAllWaiting: Bool = false
    @State private var openedDay: Date? = nil
    @Namespace private var zoom
    @State private var reviewedWeek: Date? = nil
    @State private var comparedWeek: Date? = nil
    @State private var openedTool: String? = nil
    /// Réveil et départ du prochain créneau, quand il est dans la journée qui vient.
    @State private var prep: ShiftPrep = ShiftPrep()

    init(data: PlanningHorizonData, month: Date?, refresh: @escaping () -> Void) {
        self.data = data
        self.refresh = refresh
        _month = State(initialValue: month)
    }

    private var calendar: Calendar { return PlanningSupport.calendar }

    /// Lus au moment d'agir : ouvrir l'écran n'a pas besoin de deux ans de créneaux.
    private var shifts: [PlannedShift] {
        return (try? context.fetch(FetchDescriptor<PlannedShift>(sortBy: [SortDescriptor(\.start)]))) ?? []
    }

    var body: some View {
        PLTHeroScreen(title: "Planning", isRoot: true) {
            header
        } content: {
            if let month = month {
                monthContent(month)
            } else {
                comingContent
            }
        }
        .modifier(PlanningSheetHost(route: $route, facts: data.facts, now: data.now, horizon: { data },
                                    moves: { (clash: PlanningClash) in data.moves(for: clash) },
                                    show: { (_: Date) in }, openDay: { (day: Date) in openedDay = day }, refresh: refresh))
        .onAppear { team = TeamImport.known(modules) }
        .navigationDestination(isPresented: $showsImport) { PlanningImportView(week: data.currentWeek) }
        .navigationDestination(item: $openedDay) { (day: Date) in
            // Depuis le mois, la case touchée grandit. Une ligne de liste ouvre l'écran comme d'habitude.
            if month == nil { PlanningJourView(day: day) } else { PlanningJourView(day: day).pltZoomTarget(PlanningMonthView.zoomID(day), in: zoom) }
        }
        .navigationDestination(item: $openedTool) { (id: String) in ModuleScreenHost(moduleID: id).modifier(ToolOpening(id: id)) }
        .navigationDestination(isPresented: Binding<Bool>(
            get: { return reviewedWeek != nil },
            set: { (shown: Bool) in if !shown { reviewedWeek = nil } }
        )) { SessionsView(week: reviewedWeek ?? data.now) }
        .navigationDestination(isPresented: Binding<Bool>(
            get: { return comparedWeek != nil },
            set: { (shown: Bool) in if !shown { comparedWeek = nil } }
        )) { HorArchiveView(week: comparedWeek) }
        // Ce que la position a vu passe en « Fait » sans attendre un tour par l'Accueil.
        .task(id: data.facts) {
            SeenShifts.settle(facts: data.facts, in: context)
            prep = nextPrep
        }
        .sensoryFeedback(.success, trigger: data.waiting.count) { (old: Int, new: Int) in new < old }
    }

    // MARK: Tête : le mois

    private var header: some View {
        let shown: Date = month ?? data.now
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.s))
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            layout {
                Button(action: toggleMonth) {
                    HStack(spacing: Theme.Spacing.s) {
                        Text(PlanningText.month(shown, now: data.now))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .foregroundStyle(palette.heroOn)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Image(systemName: "chevron.down")
                            .font(.headline)
                            .foregroundStyle(palette.textSecondary)
                            .rotationEffect(.degrees(month == nil ? 0 : 180))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint(month == nil ? "Ouvre le mois" : "Ferme le mois")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: Theme.Spacing.s) {
                    if month == nil {
                        importButton
                    } else {
                        icon("chevron.left", label: "Mois précédent") { step(-1) }
                        icon("chevron.right", label: "Mois suivant") { step(1) }
                    }
                    icon("plus", label: "Ajouter un créneau") { route.sheet = .add(addDay, isPicked: false) }
                }
            }
            totals(shown)
        }
    }

    /// L'ajout s'ouvre sur ce qui est affiché.
    private var addDay: Date {
        guard let month = month, !calendar.isDate(month, equalTo: data.now, toGranularity: .month) else { return data.now }
        return StatsAggregator.range(period: .month, reference: month, calendar: calendar).start
    }

    @ViewBuilder
    private var importButton: some View {
        if modules.isActive("planning_ocr") {
            icon("camera.fill", label: "Importer un planning") { showsImport = true }
        }
    }

    private func icon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { PLTHeroIcon(systemName: symbol) }
            .buttonStyle(.pltTap)
            .accessibilityLabel(label)
    }

    private func animate(_ change: () -> Void) {
        withAnimation(reducesAnimations || reducesMotion ? nil : Animation.spring(duration: 0.3), change)
    }

    private func toggleMonth() {
        animate { month = month == nil ? data.now : nil }
    }

    private func step(_ delta: Int) {
        guard let month = month else { return }
        let first: Date = StatsAggregator.range(period: .month, reference: month, calendar: calendar).start
        animate { self.month = calendar.date(byAdding: .month, value: delta, to: first) ?? month }
    }

    /// « 8 h faites, 14 h prévues, 9 h à confirmer ».
    @ViewBuilder
    private func totals(_ shown: Date) -> some View {
        let monthWeeks: [PlanningWeekSummary] = PlanningRows.monthWeeks(of: shown, calendar: calendar).compactMap { data.week($0) }
        let sum: PlanningMonthSummary = data.month(of: shown, weeks: monthWeeks)
        let texts: [String?] = [
            sum.doneMinutes > 0 ? "\(PlanningText.hours(sum.doneMinutes)) faites" : nil,
            sum.upcomingMinutes > 0 ? "\(PlanningText.hours(sum.upcomingMinutes)) prévues" : nil,
            // À l'ouverture, la carte « À confirmer » le dit déjà.
            sum.waitingMinutes > 0 && month != nil ? "\(PlanningText.hours(sum.waitingMinutes)) à confirmer" : nil
        ]
        let parts: [String] = texts.compactMap { $0 }
        if !parts.isEmpty {
            PLTHeroCaption(parts.joined(separator: ", "))
        } else if month != nil {
            PLTHeroCaption("Aucun taf ce mois-ci")
        }
    }

    // MARK: À partir de maintenant

    /// Rien pendant une session de taf : la carte parle de maintenant, pas du créneau d'après.
    private var nextPrep: ShiftPrep {
        let isWorking: Bool = data.weeks.contains(where: { (week: PlanningWeekSummary) -> Bool in
            return week.lines.contains(where: { (line: PlanningWeekLine) -> Bool in return line.state == .running && line.activity == .work })
        })
        guard !isWorking, let next = PlanningHorizon.next(in: data.weeks, now: data.now), let id = next.shiftID,
              next.start.timeIntervalSince(data.now) < 24 * 3600 else { return ShiftPrep() }
        return ShiftPrep.of(id, facts: data.facts, now: data.now, calendar: calendar)
    }

    @ViewBuilder
    private var comingContent: some View {
        nextCard
        ShiftPrepGroup(prep: prep, calendar: calendar)
        waitingCard(data.waiting, limit: 3)
        // Les semaines encore sous l'écran ne se dessinent qu'en arrivant dessus.
        LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(comingWeeks) { (summary: PlanningWeekSummary) in
                weekCard(summary, hidesWaiting: true)
                if summary.week.start == data.currentWeek {
                    tallyRow
                    // Les fériés sont déjà dans les semaines juste au-dessus.
                    SmartStrip(spot: .planning, saidModules: ["holiday_outlook"])
                }
            }
        }
    }

    private var nextCard: PlanningNextCard {
        let ready: [PlanningCycleItem] = readyItems
        return PlanningNextCard(data: data, open: { (line: PlanningWeekLine) in open(line) },
                                add: { route.sheet = .add(data.now, isPicked: false) },
                                ready: ready, fill: { PlanningActions.fill(ready, context: context, undo: undoCenter) },
                                scan: modules.isActive("planning_ocr") ? { showsImport = true } : nil)
    }

    private var nextWeek: Date { return PlanningRules.shiftWeek(data.currentWeek, by: 1, calendar: calendar) }

    /// La semaine prochaine d'après le rythme habituel, quand plus rien n'est prévu.
    private var readyItems: [PlanningCycleItem] { return data.headline == nil ? data.fill([nextWeek]) : [] }

    /// En plus ou en moins au total, sur les dernières semaines finies.
    @ViewBuilder
    private var tallyRow: some View {
        if let tally = PlanningHorizon.tally(data.weeks) {
            let opens: Bool = modules.isActive("contract_hours")
            let label: PLTRow = PLTRow(title: "Sur \(tally.weeks) semaines", value: tally.net.text, showsChevron: opens, showsSeparator: false)
            PLTListGroup {
                if opens {
                    NavigationLink { ContratHeuresView() } label: { label }
                        .buttonStyle(.pltRow)
                } else {
                    label
                }
            }
        }
    }

    /// Cette semaine, la suivante, puis toutes celles où il y a quelque chose.
    private var comingWeeks: [PlanningWeekSummary] {
        let current: Date = data.currentWeek
        let next: Date = PlanningRules.shiftWeek(current, by: 1, calendar: calendar)
        return data.weeks.filter { (w: PlanningWeekSummary) -> Bool in
            if w.week.start < current { return false }
            return w.week.start <= next || w.lines.contains(where: { $0.activity != .education }) || !w.away.isEmpty
        }
    }

    // MARK: Un mois

    @ViewBuilder
    private func monthContent(_ month: Date) -> some View {
        let list: [PlanningWeekSummary] = PlanningRows.monthWeeks(of: month, calendar: calendar).compactMap { data.week($0) }
        let waiting: [PlanningWeekLine] = list.flatMap { $0.waiting }.filter { calendar.isDate($0.start, equalTo: month, toGranularity: .month) }
        PlanningMonthView(weeks: list.map { data.cells($0, month: month) }, open: { (day: Date) in openedDay = day }, step: { (delta: Int) in step(delta) },
                          move: { (from: Date, to: Date) -> Bool in
                              let isMoved: Bool = PlanningActions.moveDay(from, to: to, shifts: shifts, context: context, undo: undoCenter)
                              if isMoved { refresh() }
                              return isMoved
                          }, zoom: zoom)
        if waiting.count > 1 { tickAllButton(waiting) }
        LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(list.filter { !data.rows($0).isEmpty }) { (summary: PlanningWeekSummary) in
                weekCard(summary, hidesWaiting: false)
            }
        }
    }

    // MARK: À confirmer

    @ViewBuilder
    private func waitingCard(_ all: [PlanningWeekLine], limit: Int) -> some View {
        if !all.isEmpty {
            let shown: [PlanningWeekLine] = showsAllWaiting ? all : Array(all.prefix(limit))
            let minutes: String = PlanningText.hours(all.reduce(0) { $0 + $1.minutes })
            VStack(alignment: .leading, spacing: 0) {
                PlanningCardHeader(title: "À confirmer", detail: all.count > limit ? "\(all.count) créneaux, \(minutes)" : minutes)
                    .padding(.bottom, Theme.Spacing.xs)
                ForEach(shown) { (line: PlanningWeekLine) in
                    row(.line(line))
                    if line.id != shown.last?.id { DODivider() }
                }
                if all.count > shown.count {
                    Button("Voir les \(all.count - shown.count) autres") { animate { showsAllWaiting = true } }
                        .buttonStyle(.pltText)
                        .padding(.horizontal, 20)
                        .padding(.vertical, Theme.Spacing.s)
                } else if all.count > 1 {
                    tickAllButton(all)
                        .padding(.horizontal, Theme.Spacing.m)
                        .padding(.vertical, Theme.Spacing.s)
                }
            }
            .padding(.vertical, Theme.Spacing.s)
            .modifier(PLTGroupBackground(color: palette.surface))
        }
    }

    /// Un seul « Annuler » remet tout.
    private func tickAllButton(_ lines: [PlanningWeekLine]) -> some View {
        Button(lines.count == 2 ? "Fait pour les deux" : "Fait pour les \(lines.count)") { tick(lines) }
            .buttonStyle(.pltPrimary)
    }

    private func tick(_ lines: [PlanningWeekLine]) {
        PlanningActions.tickAll(lines, base: settings.calculationBase, context: context, undo: undoCenter)
        refresh()
    }

    // MARK: Une semaine

    private func weekCard(_ summary: PlanningWeekSummary, hidesWaiting: Bool) -> some View {
        let all: [PlanningRow] = data.rows(summary)
        let rows: [PlanningRow] = all.filter { (r: PlanningRow) -> Bool in
            if case .line(let line) = r { return !(hidesWaiting && line.isWaiting) }
            return true
        }
        let following: Set<String> = PlanningRows.following(rows, calendar: calendar)
        let classes: (days: Int, minutes: Int) = PlanningRows.classDays(summary, shown: all)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Spacing.xs) {
                PlanningCardHeader(title: data.title(summary.week.start, short: month != nil),
                                   detail: weekDetail(summary), isAlert: summary.gap?.isMore ?? false)
                weekMenu(summary)
            }
            if let contract = summary.contractMinutes, contract > 0 {
                PlanningWeekBar(summary: summary, contract: contract)
                    .padding(.horizontal, 20)
                HoursSplit(done: summary.doneMinutes, waiting: summary.waitingMinutes, planned: summary.upcomingMinutes, contract: contract)
                    .padding(.horizontal, 20)
                    .padding(.vertical, Theme.Spacing.s)
            }
            ForEach(rows) { (item: PlanningRow) in
                // Un trait sépare les jours, pas les créneaux d'un même jour.
                if item.id != rows.first?.id && !following.contains(item.id) { DODivider() }
                row(item, isFollowing: following.contains(item.id))
            }
            if PlanningRows.isWorkless(all) { fillRows(summary, rows: all) }
            if classes.days > 0 {
                Text("Cours : \(DonneesText.plural(classes.days, "jour", "jours")), \(PlanningText.hours(classes.minutes))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, Theme.Spacing.s)
            }
        }
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(PLTGroupBackground(color: palette.surface))
    }

    /// « 4 h en moins ». Une semaine finie attend tes réponses avant de conclure. Sans contrat, ou en congé : les heures.
    private func weekDetail(_ summary: PlanningWeekSummary) -> String {
        if let gap = summary.gap { return gap.text }
        if summary.isFinished && summary.waitingMinutes > 0 { return "\(PlanningText.hours(summary.waitingMinutes)) à confirmer" }
        return summary.workMinutes > 0 ? PlanningText.hours(summary.workMinutes) : ""
    }

    /// Pas de taf prévu : le rythme habituel, sinon la dernière semaine remplie, se pose d'un toucher, sous le férié ou les cours.
    @ViewBuilder
    private func fillRows(_ summary: PlanningWeekSummary, rows: [PlanningRow]) -> some View {
        let week: Date = summary.week.start
        let items: [PlanningCycleItem] = week > data.now ? data.fill([week]) : []
        let source: Date? = summary.week.end <= data.now || PlanningRows.hasLeave(rows) ? nil
            : PlanningEditRules.lastFilledWeek(before: week, slots: data.facts.shifts.filter { $0.activity == .work }.map { PlanSlot(id: $0.id, start: $0.start, end: $0.end, activity: $0.activity) }, calendar: calendar)
        if !rows.isEmpty && (!items.isEmpty || source != nil) { DODivider() }
        if !items.isEmpty {
            cycleRows(week, items: items)
        } else if let source = source {
            PLTRow(symbol: "doc.on.doc", title: "Reprendre le \(PlanningWeekRules.shortTitle(weekStart: source, calendar: calendar))",
                   showsSeparator: false) {
                PlanningActions.copyWeek(shifts, from: source, to: [week], context: context, undo: undoCenter)
            }
        } else if rows.isEmpty {
            Text("Rien de prévu")
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
        }
    }

    @ViewBuilder
    private func cycleRows(_ week: Date, items: [PlanningCycleItem]) -> some View {
        let letter: String? = data.cycle?.letter(week, calendar: calendar)
        let weeks: [Date] = PlanningCycle.emptyWeeks(from: week, shifts: data.facts.shifts, now: data.now, calendar: calendar)
        let all: [PlanningCycleItem] = weeks.count > 1 ? data.fill(weeks) : []
        // Après ton dernier jour, une semaine n'a plus rien à remplir.
        let filled: Int = Set(all.map { PlanningRules.weekStart(for: $0.start, calendar: calendar) }).count
        // Déjà proposé en grand en haut de l'écran.
        let isOnTop: Bool = month == nil && week == nextWeek && data.headline == nil
        if !isOnTop {
            PLTRow(symbol: "calendar.badge.plus", title: letter.map { "Remplir en semaine \($0)" } ?? "Remplir comme d'habitude",
                   value: PlanningText.hours(minutes(items)), showsSeparator: all.count > items.count) {
                PlanningActions.fill(items, context: context, undo: undoCenter)
            }
        }
        if all.count > items.count {
            PLTRow(symbol: "calendar", title: "Remplir \(DonneesText.plural(filled, "semaine", "semaines"))", value: PlanningText.hours(minutes(all)), showsSeparator: false) {
                PlanningActions.fill(all, context: context, undo: undoCenter)
            }
        }
    }

    private func minutes(_ items: [PlanningCycleItem]) -> Int {
        return items.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start)) / 60 }
    }

    private func weekMenu(_ summary: PlanningWeekSummary) -> some View {
        let start: Date = summary.week.start
        let hasShifts: Bool = data.facts.shifts.contains(where: { $0.start >= summary.week.start && $0.start < summary.week.end })
        let name: String = "Actions, \(PlanningHorizon.title(start, now: data.now, calendar: calendar).lowercased())"
        return Menu {
            Button("Ajouter un créneau") { route.sheet = .add(max(start, min(data.now, summary.week.end.addingTimeInterval(-1))), isPicked: false) }
            if hasShifts {
                Button("Copier la semaine") { route.sheet = .copy(start) }
                Button("Partager la semaine") { route.sheet = .share(start) }
            }
            if modules.isActive("weekly_review"), start <= data.now {
                Button("Sessions de la semaine") { reviewedWeek = start }
            }
            if summary.week.end <= data.now {
                Button("Comparer à une autre semaine") { comparedWeek = start }
            }
            Button("Poser un congé") { route.sheet = .leave(start <= data.now && summary.week.end > data.now ? data.now : start) }
            if summary.week.end > data.now {
                Section {
                    ForEach(ToolSpot.week.toolIDs, id: \.self) { (id: String) in
                        if let module = ModuleRegistry.definition(for: id) {
                            Button(ModuleIcons.shortTitle(for: module)) { openedTool = id }
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .accessibilityLabel(name)
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(name)
        .padding(.trailing, Theme.Spacing.xs)
    }

    // MARK: Lignes

    private func row(_ item: PlanningRow, isFollowing: Bool = false) -> some View {
        PlanningRowView(row: item, data: data, isFollowing: isFollowing, company: company(item),
                        open: { open(item) },
                        tick: { (line: PlanningWeekLine) in tick([line]) })
            .pltSwipeActions(rowActions(item))
    }

    /// Avec qui, tant que le créneau n'est pas fini. Tout le monde est dans sa feuille.
    private func company(_ item: PlanningRow) -> String? {
        guard !team.isEmpty, case .line(let line) = item, line.activity == .work, line.state == .plain || line.state == .running else { return nil }
        guard let end = line.planned?.end ?? line.end, end > data.now else { return nil }
        return EchTeamRules.company(team, start: line.planned?.start ?? line.start, end: end)
    }

    /// Un créneau pas encore fait se retire sans ouvrir sa feuille.
    private func rowActions(_ item: PlanningRow) -> [PLTSwipeAction] {
        guard case .line(let line) = item, line.sessionID == nil, let id = line.shiftID else { return [] }
        let isPast: Bool = line.isWaiting || line.start <= data.now
        return [
            PLTSwipeAction(title: isPast ? "Pas venu" : "Absent", symbol: "calendar.badge.minus") { route.absent = PlanningActions.shift(id, context: context) },
            PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) {
                guard let shift = PlanningActions.shift(id, context: context) else { return }
                if undoCenter?.isEnabled == true {
                    PlanningActions.delete(shift, context: context, undo: undoCenter)
                } else {
                    route.deleted = shift
                }
            }
        ]
    }

    private func open(_ item: PlanningRow) {
        switch item {
        case .line(let line): open(line)
        case .away(let away): route.sheet = .editLeave(away.leave.id)
        case .leave(let leave, _, _): route.sheet = .editLeave(leave.id)
        case .holiday(let day, _): openedDay = day
        case .personal(let mine): openedTool = mine.moduleID
        }
    }

    /// Le créneau s'ouvre en feuille. Un cours de l'emploi du temps ouvre son jour.
    private func open(_ line: PlanningWeekLine) {
        if let shift = line.shiftID.flatMap({ PlanningActions.shift($0, context: context) }), line.activity != .education || line.state != .plain {
            route.sheet = .shift(shift, seen: line.seen, isWaiting: line.isWaiting || line.state == .skipped)
        } else {
            openedDay = calendar.startOfDay(for: line.start)
        }
    }
}
