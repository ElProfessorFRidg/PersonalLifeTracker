import SwiftUI
import SwiftData

/// Onglet Planning (section 91) : la semaine en grille, le jour choisi, puis le taf contre le contrat.
struct PlanningView: View {
    @Environment(ModuleStore.self) private var modules
    @State private var weekStart: Date = PlanningSupport.currentWeekStart()
    @State private var selectedDay: Date = PlanningSupport.calendar.startOfDay(for: Date())
    /// Faux : toute la semaine. Vrai : seulement le jour choisi.
    @State private var isDayOpen: Bool = false
    /// Heure du dernier calcul. Changée au retour sur l'onglet et quand un conflit est réglé (gardé hors de la base).
    @State private var now: Date = Date()

    var body: some View {
        let current: Date = max(now, Date())
        return FactsReader { (facts: AppFacts) in
            PlanningWeekScreen(data: PlanningWeekData(facts: facts, weekStart: weekStart, active: ecoleActiveIDs(modules),
                                                      now: current, calendar: PlanningSupport.calendar),
                               weekStart: $weekStart, selectedDay: $selectedDay, isDayOpen: $isDayOpen, refresh: { now = Date() })
        }
        .onAppear { now = Date() }
    }
}

private struct PlanningWeekScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(AppSettings.self) private var settings
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]

    let data: PlanningWeekData
    @Binding var weekStart: Date
    @Binding var selectedDay: Date
    @Binding var isDayOpen: Bool
    let refresh: () -> Void

    @State private var route: PlanningRoute = PlanningRoute()
    @State private var showsReview: Bool = false
    @State private var showsImport: Bool = false

    private var calendar: Calendar { return PlanningSupport.calendar }
    private var isCurrentWeek: Bool { return data.week.contains(data.now) && data.now < data.week.end }

    private var weekShifts: [PlannedShift] {
        return shifts.filter { $0.start >= data.week.start && $0.start < data.week.end }
    }

    var body: some View {
        let clash: PlanningClash? = isDayOpen ? data.clash(on: selectedDay) : nil
        return PLTHeroScreen(title: "Planning", isRoot: true) {
            header
        } content: {
            grid
            if isDayOpen {
                Button(action: { isDayOpen = false }) { Label("Toute la semaine", systemImage: "chevron.left") }
                    .buttonStyle(.pltText)
                dayCard
            } else {
                weekList
            }
            if let clash = clash {
                PlanningClashCard(clash: clash, moves: data.moves(for: clash),
                                  apply: { (move: PlanningMove) in PlanningActions.apply(move, to: clash, context: context, undo: undoCenter) },
                                  openAll: { route.sheet = .clash(clash) })
            }
            weekCard
            emptyWeek
        } bar: {
            actionBar(isCalm: clash == nil)
        }
        .modifier(PlanningSheetHost(route: $route, data: data, shifts: shifts, show: { (day: Date) in show(day: day) },
                                    showWeek: { (start: Date) in showWeek(start) }, refresh: refresh))
        .navigationDestination(isPresented: $showsReview) { WeeklyReviewView(week: weekStart) }
        .navigationDestination(isPresented: $showsImport) { PlanningImportView(week: weekStart) }
    }

    // MARK: Tête : la semaine

    private var header: some View {
        let stacked: Bool = typeSize.isAccessibilitySize
        let layout: AnyLayout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: Theme.Spacing.s))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            layout {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    PLTHeroCaption(eyebrow)
                    Text(PlanningWeekRules.shortTitle(weekStart: weekStart, calendar: calendar))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .foregroundStyle(palette.heroOn)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                }
                if !stacked { Spacer(minLength: 0) }
                HStack(spacing: Theme.Spacing.s) {
                    arrow("chevron.left", label: "Semaine précédente", by: -1)
                    arrow("chevron.right", label: "Semaine suivante", by: 1)
                }
            }
            if isCurrentWeek { nextWork }
            otherClash
        }
    }

    /// « Semaine 2, planning importé ».
    private var eyebrow: String {
        let number: Int = calendar.component(.weekOfYear, from: weekStart)
        let list: [PlannedShift] = weekShifts
        if list.isEmpty { return "Semaine \(number)" }
        let isImported: Bool = list.contains(where: { ["photo", "text", "calendar", "ics"].contains($0.sourceRaw) })
        return "Semaine \(number), planning \(isImported ? "importé" : "saisi")"
    }

    private func arrow(_ symbol: String, label: String, by delta: Int) -> some View {
        Button(action: { showWeek(PlanningRules.shiftWeek(weekStart, by: delta, calendar: calendar)) }) {
            PLTHeroIcon(systemName: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var nextWork: some View {
        if let next = data.facts.shifts.first(where: { (s: ShiftFact) -> Bool in
            s.activity == .work && s.start > data.now && !PlanningWeekRules.isOnLeave(s, leaves: data.facts.leaves, calendar: calendar)
        }) {
            let place: String = data.facts.place(next.placeID).map { ", \($0.name)" } ?? ""
            PLTHeroCaption("Prochain taf \(DonneesText.dayTitle(next.start, calendar: calendar)) à \(Formatting.clock(next.start, calendar: calendar))\(place)")
        }
    }

    /// Le conflit le plus proche, tant que son jour n'est pas ouvert.
    @ViewBuilder
    private var otherClash: some View {
        if let near = data.clashes.first ?? data.nearest, !(isDayOpen && calendar.isDate(near.shift.start, inSameDayAs: selectedDay)) {
            Button(action: { open(day: near.shift.start) }) {
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                    Text("\(DonneesText.capitalized(DonneesText.dayTitle(near.shift.start, calendar: calendar))), \(DonneesText.glued(Formatting.duration(minutes: near.minutes))) en double")
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.warning)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.xs)
                .frame(minHeight: 44)
                .background(palette.warningSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Ouvre ce jour")
        }
    }

    // MARK: Grille

    private var grid: some View {
        let days: [Date] = PlanningRules.days(ofWeekStarting: weekStart, calendar: calendar)
        let columns: [WeekColumn] = days.enumerated().map { (item: (offset: Int, element: Date)) -> WeekColumn in
            let name: String = PlanningText.weekday(item.element)
            return WeekColumn(id: item.offset, letter: String(name.prefix(1)),
                              number: "\(calendar.component(.day, from: item.element))",
                              isToday: calendar.isDate(item.element, inSameDayAs: data.now),
                              label: DonneesText.dayTitle(item.element, calendar: calendar))
        }
        let blocks: [WeekBlock] = data.pieces.enumerated().map { (item: (offset: Int, element: PlanningWeekPiece)) -> WeekBlock in
            block(item.element, index: item.offset, days: days)
        }
        return PLTWeekGrid(columns: columns, blocks: blocks, selectedDay: isDayOpen ? columnIndex(days) : nil, onSelectDay: { (index: Int) in
            guard days.indices.contains(index) else { return }
            // Retoucher le jour ouvert ramène la semaine.
            if isDayOpen && calendar.isDate(days[index], inSameDayAs: selectedDay) { isDayOpen = false } else { open(day: days[index]) }
        }, onSelectHour: { (index: Int, hour: Int) in
            guard days.indices.contains(index), let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: days[index]) else { return }
            route.sheet = .addAt(start)
        })
        .animation(reducesAnimations || reducesMotion ? nil : Animation.spring(duration: 0.3), value: selectedDay)
    }

    private func columnIndex(_ days: [Date]) -> Int? {
        return days.firstIndex(where: { calendar.isDate($0, inSameDayAs: selectedDay) })
    }

    /// Identifiant stable d'un rendu à l'autre : la grille n'est pas reconstruite pour rien.
    private func block(_ piece: PlanningWeekPiece, index: Int, days: [Date]) -> WeekBlock {
        let id: UUID = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index)) ?? UUID()
        let state: String = piece.isConflict ? ", en conflit" : (piece.isMissed ? ", rien de noté" : (piece.isPlanned ? ", prévu" : ", fait"))
        let day: String = PlanningText.weekday(days[piece.day]).lowercased()
        return WeekBlock(id: id, day: piece.day, startHour: piece.startHour, endHour: piece.endHour, tone: piece.activity.tone,
                         isPlanned: piece.isPlanned, isConflict: piece.isConflict, isMissed: piece.isMissed,
                         startText: Formatting.clock(piece.start, calendar: calendar), endText: Formatting.clock(piece.end, calendar: calendar),
                         label: "\(piece.activity.title), \(day), \(PlanningSupport.range(start: piece.start, end: piece.end))\(state)")
    }

    // MARK: Semaine ou jour choisi

    private var weekList: some View {
        PlanningWeekList(data: data, shifts: shifts, sessions: sessions,
                         actions: PlanningDayActions.standard(route: $route, day: selectedDay, hasSwaps: false, context: context, undo: undoCenter),
                         open: { (day: Date) in open(day: day) },
                         confirm: { (session: WorkSession) in tick([session.uid]) },
                         tickAll: { tick(nil) })
    }

    /// `only` : une seule session. Nil : tout ce qui attend dans la semaine.
    private func tick(_ only: [UUID]?) {
        let lines: [PlanningWeekLine] = data.days.flatMap { $0.lines }.filter { (l: PlanningWeekLine) -> Bool in
            guard let only = only else { return l.isWaiting }
            return l.sessionID.map { only.contains($0) } ?? false
        }
        PlanningActions.tickAll(lines, shifts: shifts, sessions: sessions, base: settings.calculationBase, context: context, undo: undoCenter)
    }

    private var dayCard: some View {
        PlanningDayCard(day: selectedDay, data: data, shifts: shifts, sessions: sessions, linksToDay: true,
                        actions: PlanningDayActions.standard(route: $route, day: selectedDay, hasSwaps: modules.isActive("shift_swaps"),
                                                             context: context, undo: undoCenter))
    }

    // MARK: Taf de la semaine

    private var weekCard: some View {
        let done: String = data.workDone == 0 ? hours(0) : DonneesText.glued(Formatting.duration(minutes: data.workDone))
        let contract: String? = data.balance.map { "/ \(hours($0.contractMinutes))" }
        return PLTCard {
            Text("Taf de la semaine")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text(done)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText())
                Text(contract ?? "fait")
                    .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
            PLTGauge(done: Double(data.workDone), planned: Double(data.workUpcoming),
                     target: data.balance.map { Double($0.contractMinutes) }, tone: .work, summary: gaugeSummary)
                .padding(.vertical, Theme.Spacing.xs)
            Text(gapText)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(isOver ? palette.warning : palette.textPrimary)
            if let expected = expectedText {
                Text(expected)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            if data.studyDone > 0 || data.studyPlanned > 0 {
                Text("Cours : \(DonneesText.glued(Formatting.duration(minutes: data.studyDone))) fait, \(DonneesText.glued(Formatting.duration(minutes: data.studyPlanned))) prévu")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    /// Le contrat tient souvent en heures rondes : « 13 h ».
    private func hours(_ minutes: Int) -> String {
        return DonneesText.glued(minutes % 60 == 0 ? "\(minutes / 60) h" : Formatting.duration(minutes: minutes))
    }

    private var isOver: Bool {
        guard let balance = data.balance, data.week.end > data.now else { return false }
        if case .over = balance.gap { return true }
        return false
    }

    /// Semaine finie : fait contre prévu. Sinon : prévu, puis « reste » ou « dépasse de », jamais les deux.
    private var gapText: String {
        let planned: String = DonneesText.glued(Formatting.duration(minutes: data.workPlanned))
        if data.week.end <= data.now {
            if data.workPlanned == 0 { return "Rien de prévu" }
            if data.workDone == 0 { return "\(planned) prévu, rien de noté" }
            return "\(planned) prévu, \(PlanningSupport.differenceText(minutes: data.workDone - data.workPlanned).lowercased())"
        }
        // Le même chiffre que la partie en pointillé de la barre.
        let upcoming: String = data.workUpcoming > 0 ? "Encore \(DonneesText.glued(Formatting.duration(minutes: data.workUpcoming))) prévu" : "Plus rien de prévu"
        guard let balance = data.balance else { return upcoming }
        switch balance.gap {
        case .over(let minutes):
            return "\(upcoming), dépasse de \(DonneesText.glued(Formatting.duration(minutes: minutes)))"
        case .remaining(let minutes):
            return "\(upcoming), reste \(DonneesText.glued(Formatting.duration(minutes: minutes)))"
        case nil:
            return upcoming
        }
    }

    /// Semaine en cours : ce qui était prévu jusqu'à maintenant, contre ce qui est fait.
    private var expectedText: String? {
        guard isCurrentWeek, data.workExpected > 0 else { return nil }
        let expected: String = DonneesText.glued(Formatting.duration(minutes: data.workExpected))
        return "\(expected) prévu jusqu'ici, \(PlanningSupport.differenceText(minutes: data.workDone - data.workExpected).lowercased())"
    }

    private var gaugeSummary: String {
        let done: String = Formatting.duration(minutes: data.workDone)
        let contract: String = data.balance.map { " sur \(Formatting.duration(minutes: $0.contractMinutes)) au contrat" } ?? ""
        return "\(done) de taf fait\(contract), encore \(Formatting.duration(minutes: data.workUpcoming)) prévu"
    }

    // MARK: Semaine vide

    /// Dernière semaine remplie avant celle-ci, à reprendre d'un toucher.
    private var reusableWeek: Date? {
        guard weekShifts.isEmpty else { return nil }
        return PlanningEditRules.lastFilledWeek(before: weekStart, slots: shifts.map { $0.planSlot }, calendar: calendar)
    }

    @ViewBuilder
    private var emptyWeek: some View {
        let next: Date = PlanningRules.shiftWeek(weekStart, by: 1, calendar: calendar)
        if weekShifts.isEmpty && data.week.end > data.now {
            if let source = reusableWeek {
                PLTListGroup {
                    PLTRow(symbol: "doc.on.doc", title: "Reprendre la semaine du \(PlanningWeekRules.shortTitle(weekStart: source, calendar: calendar))",
                           showsSeparator: false) {
                        reuse(source)
                    }
                }
            }
        } else if isCurrentWeek && !shifts.contains(where: { $0.start >= next && $0.start < PlanningRules.shiftWeek(next, by: 1, calendar: calendar) }) {
            PLTListGroup {
                PLTRow(symbol: "calendar", title: "Semaine prochaine vide", value: "La remplir", showsChevron: true, showsSeparator: false) {
                    showWeek(next)
                }
            }
        }
    }

    private func reuse(_ source: Date) {
        PlanningActions.copyWeek(shifts, from: source, to: [weekStart], context: context, undo: undoCenter)
        showWeek(weekStart)
    }

    // MARK: Barre du bas

    @ViewBuilder
    private func actionBar(isCalm: Bool) -> some View {
        let addDay: Date = selectedDay
        HStack(spacing: Theme.Spacing.s) {
            // Un jour en conflit porte déjà l'action principale dans sa carte.
            if isCalm {
                Button(action: { route.sheet = .add(addDay) }) { Label("Créneau", systemImage: "plus") }
                    .buttonStyle(.pltPrimary)
            } else {
                Button(action: { route.sheet = .add(addDay) }) { Label("Créneau", systemImage: "plus") }
                    .buttonStyle(.pltSecondary)
            }
            if modules.isActive("planning_ocr") {
                NavigationLink {
                    PlanningImportView(week: weekStart)
                } label: {
                    Label("Photo", systemImage: "camera.fill")
                }
                .buttonStyle(.pltSecondary)
                .accessibilityLabel("Importer un planning")
            }
            moreMenu
        }
    }

    private var moreMenu: some View {
        Menu {
            if !calendar.isDate(selectedDay, inSameDayAs: data.now) {
                Button("Aller à aujourd'hui") {
                    isDayOpen = false
                    show(day: data.now)
                }
            }
            if modules.isActive("weekly_review"), weekStart <= data.now {
                Button("Revoir la semaine") { showsReview = true }
            }
            if modules.isActive("planning_text") {
                Button("Ajouter par texte") { showsImport = true }
            }
            if !weekShifts.isEmpty {
                Button("Partager la semaine") { route.sheet = .share(weekStart) }
                Button("Copier la semaine") { route.sheet = .copy(weekStart) }
            } else if let source = reusableWeek {
                Button("Reprendre la dernière semaine") { reuse(source) }
            }
            Button("Poser un congé") { route.sheet = .leave(selectedDay) }
        } label: {
            PLTHeroIcon(systemName: "ellipsis")
        }
        .accessibilityLabel("Plus d'actions")
    }

    // MARK: Actions

    private func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
    }

    private func open(day: Date) {
        show(day: day)
        isDayOpen = true
    }

    private func show(day: Date) {
        weekStart = PlanningRules.weekStart(for: day, calendar: calendar)
        select(day)
    }

    /// Semaine en cours : aujourd'hui. Sinon : son premier jour occupé, ou le lundi.
    private func showWeek(_ start: Date) {
        isDayOpen = false
        let end: Date = PlanningRules.shiftWeek(start, by: 1, calendar: calendar)
        weekStart = start
        if data.now >= start && data.now < end {
            select(data.now)
        } else {
            select(shifts.first(where: { $0.start >= start && $0.start < end })?.start ?? start)
        }
    }
}
