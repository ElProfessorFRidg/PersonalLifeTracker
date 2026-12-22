import SwiftUI
import SwiftData

/// Feuilles ouvertes depuis le Planning. Une seule à la fois.
enum PlanningSheet: Identifiable {
    case add(Date)
    case edit(PlannedShift)
    case leave(Date)
    case copy(Date)
    case clash(PlanningClash)

    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let shift): return "edit-\(shift.uid.uuidString)"
        case .leave: return "leave"
        case .copy: return "copy"
        case .clash(let clash): return "clash-\(clash.id.uuidString)"
        }
    }
}

/// Onglet Planning (section 91) : la semaine en grille, le jour choisi, puis le taf contre le contrat.
struct PlanningView: View {
    @Environment(ModuleStore.self) private var modules
    @State private var weekStart: Date = PlanningSupport.currentWeekStart()
    @State private var selectedDay: Date = PlanningSupport.calendar.startOfDay(for: Date())
    /// Heure du dernier calcul. Changée au retour sur l'onglet et quand un conflit est réglé (gardé hors de la base).
    @State private var now: Date = Date()

    var body: some View {
        let current: Date = max(now, Date())
        return FactsReader { (facts: AppFacts) in
            PlanningWeekScreen(data: PlanningWeekData(facts: facts, weekStart: weekStart, active: ecoleActiveIDs(modules),
                                                      now: current, calendar: PlanningSupport.calendar),
                               weekStart: $weekStart, selectedDay: $selectedDay, refresh: { now = Date() })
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
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]

    let data: PlanningWeekData
    @Binding var weekStart: Date
    @Binding var selectedDay: Date
    let refresh: () -> Void

    @State private var sheet: PlanningSheet? = nil
    @State private var deleted: PlannedShift? = nil
    @State private var deletedLeave: LeaveFact? = nil
    @State private var showsSwaps: Bool = false
    @State private var showsReview: Bool = false
    @State private var showsImport: Bool = false

    private var calendar: Calendar { return PlanningSupport.calendar }
    private var isCurrentWeek: Bool { return data.week.contains(data.now) && data.now < data.week.end }

    private var weekShifts: [PlannedShift] {
        return shifts.filter { $0.start >= data.week.start && $0.start < data.week.end }
    }

    var body: some View {
        let clash: PlanningClash? = data.clash(on: selectedDay)
        return PLTHeroScreen(title: "Planning", isRoot: true) {
            header
        } content: {
            grid
            dayCard
            if let clash = clash {
                PlanningClashCard(clash: clash, moves: data.moves(for: clash),
                                  apply: { (move: PlanningMove) in apply(move, to: clash) },
                                  openAll: { sheet = .clash(clash) })
            }
            weekCard
            PlannedWorkReviewSection(week: weekStart)
            emptyWeek
        } bar: {
            actionBar(isCalm: clash == nil)
        }
        .sheet(item: $sheet) { (item: PlanningSheet) in
            sheetContent(item)
        }
        .confirmationDialog("Supprimer ce créneau ?", isPresented: Binding<Bool>(
            get: { return deleted != nil },
            set: { (shown: Bool) in if !shown { deleted = nil } }
        ), titleVisibility: .visible, presenting: deleted) { (shift: PlannedShift) in
            Button("Supprimer", role: .destructive) { PlanningActions.delete(shift, context: context, undo: undoCenter) }
            Button("Annuler", role: .cancel) { }
        }
        .confirmationDialog("Supprimer ce congé ?", isPresented: Binding<Bool>(
            get: { return deletedLeave != nil },
            set: { (shown: Bool) in if !shown { deletedLeave = nil } }
        ), titleVisibility: .visible, presenting: deletedLeave) { (leave: LeaveFact) in
            Button("Supprimer", role: .destructive) { PlanningActions.deleteLeave(leave.id, context: context, undo: undoCenter) }
            Button("Annuler", role: .cancel) { }
        }
        .navigationDestination(isPresented: $showsSwaps) { EchSwapView() }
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
        let isImported: Bool = list.contains(where: { $0.sourceRaw == "photo" || $0.sourceRaw == "text" })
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
        if let near = data.clashes.first ?? data.nearest, !calendar.isDate(near.shift.start, inSameDayAs: selectedDay) {
            Button(action: { show(day: near.shift.start) }) {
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
        return PLTWeekGrid(columns: columns, blocks: blocks, selectedDay: columnIndex(days)) { (index: Int) in
            guard days.indices.contains(index) else { return }
            select(days[index])
        }
        .animation(reducesAnimations || reducesMotion ? nil : Animation.spring(duration: 0.3), value: selectedDay)
    }

    private func columnIndex(_ days: [Date]) -> Int? {
        return days.firstIndex(where: { calendar.isDate($0, inSameDayAs: selectedDay) })
    }

    /// Identifiant stable d'un rendu à l'autre : la grille n'est pas reconstruite pour rien.
    private func block(_ piece: PlanningWeekPiece, index: Int, days: [Date]) -> WeekBlock {
        let id: UUID = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index)) ?? UUID()
        let state: String = piece.isConflict ? ", en conflit" : (piece.isPlanned ? ", prévu" : ", fait")
        let day: String = PlanningText.weekday(days[piece.day]).lowercased()
        return WeekBlock(id: id, day: piece.day, startHour: piece.startHour, endHour: piece.endHour, tone: piece.activity.tone,
                         isPlanned: piece.isPlanned, isConflict: piece.isConflict,
                         label: "\(piece.activity.title), \(day), \(PlanningSupport.range(start: piece.start, end: piece.end))\(state)")
    }

    // MARK: Jour choisi

    private var dayCard: some View {
        PlanningDayCard(day: selectedDay, data: data, shifts: shifts, sessions: sessions, linksToDay: true,
                        actions: PlanningDayActions(
                            edit: { (shift: PlannedShift) in sheet = .edit(shift) },
                            delete: { (shift: PlannedShift) in deleted = shift },
                            leave: { sheet = .leave(selectedDay) },
                            swap: swapAction,
                            deleteLeave: { (leave: LeaveFact) in deletedLeave = leave }))
    }

    private var swapAction: (() -> Void)? {
        if !modules.isActive("shift_swaps") { return nil }
        return {
            sheet = nil
            showsSwaps = true
        }
    }

    // MARK: Taf de la semaine

    private var weekCard: some View {
        let done: String = DonneesText.glued(Formatting.duration(minutes: data.workDone))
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
        }
    }

    private var gaugeSummary: String {
        let done: String = Formatting.duration(minutes: data.workDone)
        let contract: String = data.balance.map { " sur \(Formatting.duration(minutes: $0.contractMinutes)) au contrat" } ?? ""
        return "\(done) de taf fait\(contract), encore \(Formatting.duration(minutes: data.workUpcoming)) prévu"
    }

    // MARK: Semaine vide

    @ViewBuilder
    private var emptyWeek: some View {
        let next: Date = PlanningRules.shiftWeek(weekStart, by: 1, calendar: calendar)
        if weekShifts.isEmpty && data.week.end > data.now {
            PLTListGroup {
                PLTRow(symbol: "doc.on.doc", title: "Semaine vide", value: "Copier la précédente", showsSeparator: false) {
                    sheet = .copy(PlanningRules.shiftWeek(weekStart, by: -1, calendar: calendar))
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

    // MARK: Barre du bas

    @ViewBuilder
    private func actionBar(isCalm: Bool) -> some View {
        let addDay: Date = selectedDay
        HStack(spacing: Theme.Spacing.s) {
            // Un jour en conflit porte déjà l'action principale dans sa carte.
            if isCalm {
                Button(action: { sheet = .add(addDay) }) { Label("Créneau", systemImage: "plus") }
                    .buttonStyle(.pltPrimary)
            } else {
                Button(action: { sheet = .add(addDay) }) { Label("Créneau", systemImage: "plus") }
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
            Button("Aller à aujourd'hui") { show(day: data.now) }
            if modules.isActive("weekly_review"), weekStart <= data.now {
                Button("Revoir la semaine") { showsReview = true }
            }
            if modules.isActive("planning_text") {
                Button("Ajouter par texte") { showsImport = true }
            }
            Button("Copier la semaine") { sheet = .copy(weekStart) }
            Button("Poser un congé") { sheet = .leave(selectedDay) }
        } label: {
            PLTHeroIcon(systemName: "ellipsis")
        }
        .accessibilityLabel("Plus d'actions")
    }

    // MARK: Actions

    private func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
    }

    private func show(day: Date) {
        weekStart = PlanningRules.weekStart(for: day, calendar: calendar)
        select(day)
    }

    /// Semaine en cours : aujourd'hui. Sinon : son premier jour occupé, ou le lundi.
    private func showWeek(_ start: Date) {
        let end: Date = PlanningRules.shiftWeek(start, by: 1, calendar: calendar)
        weekStart = start
        if data.now >= start && data.now < end {
            select(data.now)
        } else {
            select(shifts.first(where: { $0.start >= start && $0.start < end })?.start ?? start)
        }
    }

    private func apply(_ move: PlanningMove, to clash: PlanningClash) {
        sheet = nil
        PlanningActions.move(clash.shift.id, start: move.start, end: move.end,
                             message: "Taf de \(Formatting.clock(move.start, calendar: calendar)) à \(Formatting.clock(move.end, calendar: calendar))",
                             context: context, undo: undoCenter)
    }

    @ViewBuilder
    private func sheetContent(_ item: PlanningSheet) -> some View {
        switch item {
        case .add(let day):
            PlanningShiftEditView(shift: nil, defaultDay: day)
        case .edit(let shift):
            PlanningShiftEditView(shift: shift, defaultDay: shift.start)
        case .leave(let day):
            PlanningLeaveView(defaultDay: day)
        case .copy(let start):
            PlanningCopyView(sourceWeekStart: start)
        case .clash(let clash):
            PlanningClashSheet(clash: clash, moves: data.moves(for: clash),
                               apply: { (move: PlanningMove) in apply(move, to: clash) },
                               edit: { openEdit(clash.shift.id) },
                               swap: swapAction,
                               leave: { sheet = .leave(clash.shift.start) },
                               settle: settleAction(clash))
        }
    }

    private func openEdit(_ id: UUID) {
        if let shift = shifts.first(where: { $0.uid == id }) {
            sheet = .edit(shift)
        } else {
            sheet = nil
        }
    }

    private func settleAction(_ clash: PlanningClash) -> (() -> Void)? {
        if !clash.withClass { return nil }
        return {
            sheet = nil
            PlanningActions.setSettled(clash, true)
            refresh()
            undoCenter?.register(message: "Conflit réglé") {
                PlanningActions.setSettled(clash, false)
                refresh()
            }
        }
    }
}
