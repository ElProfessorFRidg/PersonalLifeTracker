import SwiftUI
import SwiftData

/// « Ajouter » : tu touches les jours, les heures viennent de tes habitudes. Rien n'est enregistré avant le bouton du bas.
struct PlanningAddView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var contracts: [Contract]

    private static let weekCount: Int = 4

    let data: PlanningHorizonData
    /// Le formulaire complet reprend le créneau déjà choisi.
    let openFull: (Date, PlanningDraft?) -> Void
    let onSaved: (Date) -> Void

    @State private var firstWeek: Date
    /// Dans l'ordre où les jours ont été touchés.
    @State private var drafts: [PlanningDraft]
    /// Le créneau dont les autres horaires sont proposés.
    @State private var activeID: UUID?
    @State private var line: String = ""

    /// `isPicked` : ce jour est déjà choisi, ses heures aussi.
    init(data: PlanningHorizonData, day: Date, isPicked: Bool, openFull: @escaping (Date, PlanningDraft?) -> Void, onSaved: @escaping (Date) -> Void) {
        let calendar: Calendar = PlanningSupport.calendar
        self.data = data
        self.openFull = openFull
        self.onSaved = onSaved
        _firstWeek = State(initialValue: PlanningRules.weekStart(for: day, calendar: calendar))
        let first: PlanningDraft? = !isPicked ? nil : PlanningDrafts.make(
            on: day, drafts: [], shifts: data.habitShifts, defaultPlace: PlanningAddView.defaultPlace(data.facts), now: data.now, calendar: calendar)
        _drafts = State(initialValue: first.map { [$0] } ?? [])
        _activeID = State(initialValue: first?.id)
    }

    /// Le dernier lieu où tu as bossé, sinon ton seul lieu de taf.
    private static func defaultPlace(_ facts: AppFacts) -> UUID? {
        let taf: [PlaceFact] = facts.places.filter { $0.type == .taf }
        let last: UUID? = facts.shifts.last(where: { (s: ShiftFact) -> Bool in s.activity == .work && taf.contains(where: { $0.id == s.placeID }) })?.placeID
        let lived: UUID? = facts.sessions.last(where: { (s: SessionFact) -> Bool in s.activity == .work && taf.contains(where: { $0.id == s.placeID }) })?.placeID
        return last ?? lived ?? (taf.count == 1 ? taf[0].id : nil)
    }

    private var calendar: Calendar { return PlanningSupport.calendar }
    private var shifts: [ShiftFact] { return data.facts.shifts }
    private var workPlaces: [Place] { return places.filter { $0.type == .taf || $0.alsoWorksHere } }
    private var sorted: [PlanningDraft] { return drafts.sorted { $0.start < $1.start } }
    private var minutes: Int { return drafts.reduce(0) { $0 + $1.minutes } }
    private var hasProblem: Bool { return drafts.contains(where: { problem($0) != nil }) }

    private func problem(_ draft: PlanningDraft) -> String? {
        return PlanningDrafts.problem(draft, drafts: drafts, shifts: shifts, calendar: calendar)
    }

    private func picked(on day: Date) -> [PlanningDraft] {
        return sorted.filter { calendar.isDate($0.start, inSameDayAs: day) }
    }

    /// Ce que tu fais d'habitude ces jours-là, semaine A ou B comprise. Pas un jour férié.
    private var usual: [ShiftFact] {
        let from: Date = max(firstWeek, calendar.startOfDay(for: data.now))
        let end: Date = PlanningRules.shiftWeek(firstWeek, by: PlanningAddView.weekCount, calendar: calendar)
        let days: Int = calendar.dateComponents([.day], from: from, to: end).day ?? 0
        return PlanningHabits.upcoming(shifts: data.habitShifts, leaves: data.facts.leaves, from: from, days: days, now: data.now, calendar: calendar)
            .filter { !SchoolCalendar.isHoliday($0.start, calendar: calendar) && data.facts.isHired(on: $0.start, now: data.now, calendar: calendar) }
    }

    // MARK: Écran

    var body: some View {
        let habits: [ShiftFact] = usual
        return NavigationStack {
            PLTScreen(title: "Ajouter") {
                phrase
                calendarCard(habits)
                if drafts.isEmpty {
                    if !habits.isEmpty { usualButton(habits) }
                } else {
                    draftsCard
                }
                // Un seul créneau à la fois dans le formulaire complet : à plusieurs, rien ne doit se perdre.
                if drafts.count <= 1 {
                    Button("Autre activité ou note") { openFull(drafts.first?.start ?? max(firstWeek, data.now), drafts.first) }
                        .buttonStyle(.pltText)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PLTActionBar {
                    Button(actionTitle) { save() }
                        .buttonStyle(.pltPrimary)
                        .disabled(drafts.isEmpty || hasProblem)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .sensoryFeedback(.selection, trigger: drafts.count)
        }
        .interactiveDismissDisabled(drafts.count > 1 || drafts.contains(where: { $0.isEdited }))
    }

    private var actionTitle: String {
        if drafts.isEmpty { return "Choisis un jour" }
        let total: String = PlanningText.hours(minutes)
        return drafts.count == 1 ? "Ajouter \(total)" : "Ajouter \(drafts.count) créneaux, \(total)"
    }

    /// Un toucher pour tout remplir. Chaque jour se retire ensuite comme les autres.
    private func usualButton(_ habits: [ShiftFact]) -> some View {
        Button(habits.count == 1 ? "Comme d'habitude, 1 créneau" : "Comme d'habitude, \(habits.count) créneaux") {
            drafts = habits.map { PlanningDraft(start: $0.start, end: $0.end, placeID: $0.placeID ?? PlanningAddView.defaultPlace(data.facts)) }
            activeID = nil
        }
        .buttonStyle(.pltSecondary)
    }

    // MARK: En une phrase

    /// « Samedi 14h 18h » se pose sur le calendrier du dessous. Un rendez-vous ou un changement se note d'un toucher.
    @ViewBuilder
    private var phrase: some View {
        let wish: QuickWish? = QuickWish.forPlanning(line, facts: data.facts, now: data.now, calendar: calendar)
        let slots: [DateInterval] = wish.map { typedSlots($0) } ?? []
        HStack(spacing: Theme.Spacing.s) {
            PLTTextField("Samedi 14h 18h, dentiste jeudi 15h", text: $line)
                .textFieldStyle(.plt)
                .submitLabel(.done)
                .onSubmit { pose(slots) }
                .accessibilityLabel("En une phrase")
            if !slots.isEmpty {
                Button { pose(slots) } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Poser \(QuickWish.title(slots, calendar: calendar))")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .pltAnimation(.snappy, value: slots.isEmpty)
        if slots.isEmpty, let wish = wish { QuickWishCard(wish: wish, query: line, facts: data.facts) }
    }

    private func typedSlots(_ wish: QuickWish) -> [DateInterval] {
        if case .slots(let slots) = wish { return slots }
        return []
    }

    /// Les jours touchés gardent leurs heures : celles de la phrase s'ajoutent, et le calendrier va les montrer.
    private func pose(_ slots: [DateInterval]) {
        let new: [PlanningDraft] = slots.filter { (slot: DateInterval) -> Bool in !drafts.contains(where: { $0.start == slot.start && $0.end == slot.end }) }
            .map { PlanningDraft(start: $0.start, end: $0.end, placeID: PlanningAddView.defaultPlace(data.facts)) }
        guard let first = new.first else { return }
        let week: Date = PlanningRules.weekStart(for: first.start, calendar: calendar)
        let last: Date = PlanningRules.shiftWeek(firstWeek, by: PlanningAddView.weekCount, calendar: calendar)
        withAnimation(.snappy) {
            if week < firstWeek || week >= last { firstWeek = week }
            drafts += new
            activeID = first.id
            line = ""
        }
    }

    // MARK: Calendrier

    private func calendarCard(_ habits: [ShiftFact]) -> some View {
        let weeks: [PlanningWeekSummary] = data.weeks(from: firstWeek, count: PlanningAddView.weekCount)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Text(periodTitle)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                arrow("chevron.left", label: "Semaines d'avant", by: -PlanningAddView.weekCount)
                arrow("chevron.right", label: "Semaines d'après", by: PlanningAddView.weekCount)
            }
            HStack(spacing: Theme.Spacing.xs) {
                PlanningWeekdayHeader()
                Color.clear.frame(width: 40, height: 1)
            }
            ForEach(weeks) { (summary: PlanningWeekSummary) in
                HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(data.cells(summary, month: nil)) { (cell: PlanningDayCell) in
                            dayButton(cell, habit: habits.first(where: { calendar.isDate($0.start, inSameDayAs: cell.day) }))
                        }
                    }
                    weekTotal(summary)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.s + Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.s)
        .modifier(PLTGroupBackground(color: palette.surface))
    }

    /// « 21 déc. au 17 janv. »
    private var periodTitle: String {
        let last: Date = calendar.date(byAdding: .day, value: PlanningAddView.weekCount * 7 - 1, to: firstWeek) ?? firstWeek
        let format: DateFormatter = Formatting.formatter("d MMM", calendar: calendar)
        return DonneesText.ordinal("\(format.string(from: firstWeek)) au \(format.string(from: last))")
    }

    private func arrow(_ symbol: String, label: String, by delta: Int) -> some View {
        Button(action: { firstWeek = PlanningRules.shiftWeek(firstWeek, by: delta, calendar: calendar) }) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(label)
    }

    private func dayButton(_ cell: PlanningDayCell, habit: ShiftFact?) -> some View {
        let mine: [DateInterval] = picked(on: cell.day).map { $0.interval }
        // Un jour déjà au planning montre les deux créneaux.
        let shown: [DateInterval] = mine.isEmpty ? [] : ((cell.state == .away ? [] : cell.hours) + mine).sorted { $0.start < $1.start }
        let ghost: [DateInterval] = habit.map { [DateInterval(start: $0.start, end: $0.end)] } ?? []
        let spoken: String = PlanningRows.spoken(cell, calendar: calendar)
        return Button(action: { toggle(cell.day) }) {
            PlanningCellView(cell: cell, ghost: PlanningRows.cellLines(ghost, calendar: calendar),
                             picked: mine.isEmpty ? nil : PlanningRows.cellLines(shown, calendar: calendar))
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(mine.isEmpty && habit != nil ? "\(spoken), d'habitude \(PlanningSupport.range(start: ghost[0].start, end: ghost[0].end))" : spoken)
        .accessibilityAddTraits(mine.isEmpty ? [] : [.isSelected])
    }

    /// Les heures de la semaine, avec ce que tu ajoutes, face au contrat.
    private func weekTotal(_ summary: PlanningWeekSummary) -> some View {
        let added: Int = drafts.filter { $0.start >= summary.week.start && $0.start < summary.week.end }.reduce(0) { $0 + $1.minutes }
        let total: Int = summary.workMinutes + added
        let contract: Int = summary.contractMinutes ?? 0
        let gap: HoursGap? = total == 0 ? nil : HoursGap.of(done: summary.doneMinutes, waiting: summary.waitingMinutes, planned: summary.upcomingMinutes + added,
                                                            contract: contract, isFinished: false, isLackExcused: summary.isLackExcused)
        let isOver: Bool = gap?.isMore ?? false
        return VStack(alignment: .trailing, spacing: 0) {
            Text(total == 0 ? "0 h" : PlanningText.hours(total))
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(isOver ? palette.warning : (added > 0 ? palette.textPrimary : palette.textSecondary))
            if contract > 0 {
                Text("sur \(contract % 60 == 0 ? "\(contract / 60)" : PlanningText.hours(contract))")
                    .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 40, alignment: .trailing)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Semaine : \(PlanningText.hours(total))\(contract > 0 ? " sur \(PlanningText.hours(contract))" : "")\(gap.map { ", \($0.text)" } ?? "")")
    }

    private func toggle(_ day: Date) {
        let mine: [PlanningDraft] = picked(on: day)
        if !mine.isEmpty {
            drafts.removeAll(where: { (d: PlanningDraft) -> Bool in mine.contains(where: { $0.id == d.id }) })
            if !drafts.contains(where: { $0.id == activeID }) { activeID = drafts.last?.id }
            return
        }
        let draft: PlanningDraft = PlanningDrafts.make(on: day, drafts: drafts, shifts: data.habitShifts, defaultPlace: PlanningAddView.defaultPlace(data.facts),
                                                       now: data.now, calendar: calendar)
        drafts.append(draft)
        activeID = draft.id
    }

    // MARK: Créneaux choisis

    private var draftsCard: some View {
        let list: [PlanningDraft] = sorted
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(list) { (draft: PlanningDraft) in
                draftRow(draft)
                if draft.id != list.last?.id { DODivider() }
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .modifier(PLTGroupBackground(color: palette.surface))
    }

    private func draftRow(_ draft: PlanningDraft) -> some View {
        let isActive: Bool = draft.id == activeID || drafts.count == 1
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xs))
        let times: PlanningTimes = PlanningTimes(start: binding(draft, \.start, isTime: true), end: binding(draft, \.end, isTime: true))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            layout {
                Button(action: { activeID = draft.id }) {
                    Text(DonneesText.capitalized(PlanningSupport.dayShort(draft.start)))
                        .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityHint("Montre les autres horaires")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                DatePicker("Début", selection: times.startBinding, displayedComponents: [.hourAndMinute]).labelsHidden()
                DatePicker("Fin", selection: times.endBinding, displayedComponents: [.hourAndMinute]).labelsHidden()
                Button(action: { toggle(draft.start) }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Retirer \(DonneesText.dayTitle(draft.start, calendar: calendar))")
            }
            note(draft)
            if isActive { choices(draft) }
        }
        .padding(.leading, 20)
        .padding(.trailing, Theme.Spacing.s)
        .padding(.vertical, Theme.Spacing.xs)
    }

    @ViewBuilder
    private func note(_ draft: PlanningDraft) -> some View {
        if let problem = problem(draft) {
            Label(problem, systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.danger)
        } else if let warning = PlanningDrafts.warning(draft, lines: lines(around: draft.start), leaves: data.facts.leaves, calendar: calendar) {
            Label(warning, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(palette.warning)
        }
    }

    private func lines(around date: Date) -> [PlanningWeekLine] {
        return data.week(PlanningRules.weekStart(for: date, calendar: calendar))?.lines ?? []
    }

    /// Tes autres horaires, à un toucher, puis le lieu quand tu en as plusieurs.
    @ViewBuilder
    private func choices(_ draft: PlanningDraft) -> some View {
        let others: [PlanningHabitHours] = Array(PlanningDrafts.others(for: draft, drafts: drafts, shifts: data.habitShifts, now: data.now, calendar: calendar).prefix(4))
        if !others.isEmpty {
            DOFlowLayout {
                ForEach(others) { (hours: PlanningHabitHours) in
                    if let slot = PlanningHabits.interval(hours, on: draft.start, calendar: calendar) {
                        DOPill(title: PlanningSupport.range(start: slot.start, end: slot.end)) { use(slot, place: hours.placeID, for: draft) }
                    }
                }
            }
            .padding(.trailing, Theme.Spacing.s)
        }
        if workPlaces.count > 1 {
            PLTPickerRow("Lieu", selection: binding(draft, \.placeID)) {
                Text("Aucun").tag(Optional<UUID>.none)
                ForEach(workPlaces) { (p: Place) in
                    Text(p.name).tag(Optional<UUID>(p.uid))
                }
            }
            .padding(.trailing, Theme.Spacing.s)
        }
    }

    private func use(_ slot: DateInterval, place: UUID?, for draft: PlanningDraft) {
        guard let index = drafts.firstIndex(where: { $0.id == draft.id }) else { return }
        drafts[index].start = slot.start
        drafts[index].end = slot.end
        drafts[index].placeID = place ?? drafts[index].placeID
        drafts[index].isEdited = false
    }

    /// Une heure réglée à la main suit les jours touchés ensuite.
    private func binding<Value>(_ draft: PlanningDraft, _ path: WritableKeyPath<PlanningDraft, Value>, isTime: Bool = false) -> Binding<Value> {
        return Binding<Value>(get: { return (drafts.first(where: { $0.id == draft.id }) ?? draft)[keyPath: path] }, set: { (value: Value) in
            guard let index = drafts.firstIndex(where: { $0.id == draft.id }) else { return }
            drafts[index][keyPath: path] = value
            if isTime { drafts[index].isEdited = true }
        })
    }

    private func save() {
        if drafts.isEmpty || hasProblem { return }
        let list: [PlanningDraft] = sorted
        let created: [PlannedShift] = list.map { (d: PlanningDraft) -> PlannedShift in
            PlannedShift(start: d.start, end: d.end, activity: .work, placeUID: d.placeID,
                         employerUID: PlanningActions.employerUID(place: d.placeID, start: d.start, end: d.end, contracts: contracts))
        }
        PlanningActions.add(created, message: created.count == 1 ? "Créneau ajouté" : "\(created.count) créneaux ajoutés", context: context, undo: undoCenter)
        onSaved(list[0].start)
        dismiss()
    }
}
