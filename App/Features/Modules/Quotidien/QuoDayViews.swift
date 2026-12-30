import SwiftUI
import SwiftData

/// Ouvre le détail d'une session à partir de son identifiant.
struct QuoSessionLink: View {
    @Query private var sessions: [WorkSession]
    let title: String

    init(sessionID: UUID, title: String) {
        self.title = title
        _sessions = Query(filter: #Predicate<WorkSession> { $0.uid == sessionID })
    }

    var body: some View {
        if let session = sessions.first {
            NavigationLink {
                SessionDetailView(session: session)
            } label: {
                Text(title)
            }
            .buttonStyle(.pltText)
        }
    }
}

/// Module morning_brief (section 87).
struct MorningBriefView: View {
    @State private var settings: QuoBriefSettings = QuoStores.brief.load(defaultValue: QuoBriefSettings())

    var body: some View {
        FactsReader { facts in
            MorningBriefContent(facts: facts, settings: $settings)
        }
    }
}

private struct MorningBriefContent: View {
    let facts: AppFacts
    @Binding var settings: QuoBriefSettings

    private var next: ModuleReminder? {
        return QuotidienReminders.brief(facts: facts, settings: settings, now: Date(), calendar: Calendar.current).first
    }

    var body: some View {
        PLTHeroScreen(title: "Brief du matin") {
            preview
        } content: {
            if next != nil {
                NotificationAccessBanner(title: "Le brief ne sonnera pas",
                                         onGranted: { Task { await QuotidienReminders.sync("morning_brief", facts: facts) } })
            }
            if next == nil {
                NavigationLink {
                    PlanningImportView(week: Date())
                } label: {
                    Text("Importer un planning")
                }
                .buttonStyle(.pltPrimary)
            }
            timeCard
            PLTCard {
                Toggle("Sessions à confirmer", isOn: $settings.showsPending)
                    .frame(minHeight: 44)
                Toggle("Taf prévu dans la semaine", isOn: $settings.showsWeekTotal)
                    .frame(minHeight: 44)
            }
        }
        .onChange(of: settings) { (_: QuoBriefSettings, value: QuoBriefSettings) in
            QuoStores.brief.save(value)
            Task { await QuotidienReminders.sync("morning_brief", facts: facts) }
        }
    }

    /// Le prochain brief tel qu'il arrivera.
    @ViewBuilder
    private var preview: some View {
        if let reminder = next {
            let cal: Calendar = Calendar.current
            PLTHeroCaption(QuoText.sentenceCase(DonneesText.nearDay(reminder.date, calendar: cal)))
            PLTHeroFigure(Formatting.clock(reminder.date, calendar: cal))
            Text(reminder.body)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        } else {
            ToolHeadline("Rien de prévu ces 7 jours")
        }
    }

    private var timeCard: some View {
        PLTCard {
            Toggle("Heure automatique", isOn: $settings.isAutomatic)
                .font(.headline)
                .frame(minHeight: 44)
            if settings.isAutomatic {
                PLTStepperRow("Avant ton premier créneau", valueText: Formatting.duration(minutes: settings.leadMinutes),
                              value: $settings.leadMinutes, in: 15...180, step: 15)
                PLTStepperRow("Jamais avant", valueText: Formatting.clock(minutesFromMidnight: settings.earliestMinutes),
                              value: $settings.earliestMinutes, in: 300...600, step: 30)
            } else {
                PLTStepperRow("Tous les jours à", valueText: Formatting.clock(minutesFromMidnight: settings.fixedMinutes),
                              value: $settings.fixedMinutes, in: 300...720, step: 15)
            }
        }
    }
}

/// Module day_assistant (section 153).
struct DayAssistantView: View {
    /// Écart minimal en minutes avant de signaler : 60 faible, 30 normal, 15 fort.
    @AppStorage(DayAssistantView.thresholdKey) private var threshold: Int = 30
    @AppStorage(DayAssistantView.normalKey) private var normalRaw: String = ""
    @AppStorage(PlannedWorkDismissals.key) private var dismissedData: Data = Data()
    @State private var dayOffset: Int = 0

    static let thresholdKey: String = "plt.day_assistant.threshold"
    static let normalKey: String = "plt.day_assistant.normal"

    static func accepted(_ raw: String) -> Set<String> {
        return Set(raw.split(separator: "\n").map { String($0) })
    }

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .toolSettings { sensitivityCard }
    }

    private func content(_ facts: AppFacts) -> some View {
        let cal: Calendar = Calendar.current
        let now: Date = Date()
        let day: Date = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
        let answered: [String: PlannedWorkDismissals.Entry] = PlannedWorkDismissals.decode(dismissedData)
        let odd: [QuoDayFact] = QuoDayStory.unusual(day: day, facts: facts.withTrackedClassDay(day, calendar: cal), thresholdMinutes: threshold, now: now, calendar: cal)
            .filter { !DayAssistantView.accepted(normalRaw).contains($0.id) && !DayAssistantView.isAnswered($0, answered) }
        let rows: [QuoDayRow] = QuoDayStory.agenda(day: day, facts: facts.withTrackedClassDay(day, calendar: cal), now: now, calendar: cal)
        let title: String = DonneesText.capitalized(DonneesText.nearDay(day, now: now, calendar: cal))
        return PLTHeroScreen(title: "Assistant du jour") {
            DOPeriodNav(title: title, previousLabel: "Jour précédent", nextLabel: "Jour suivant",
                        canGoForward: dayOffset < 0, move: { dayOffset += $0 })
            // La liste dessous dit déjà la journée : ici, seulement ce qui mérite un regard.
            if odd.isEmpty {
                ToolHeadline(rows.isEmpty ? "Rien de noté" : "Rien d'inhabituel")
            } else {
                PLTHeroFigure("\(odd.count)", suffix: odd.count > 1 ? "choses à regarder" : "chose à regarder")
            }
        } content: {
            ForEach(odd) { fact in
                factCard(fact, day: day)
            }
            if rows.isEmpty && odd.isEmpty { BLAddSessionButton() }
            if !rows.isEmpty {
                PLTListGroup {
                    ForEach(rows) { (row: QuoDayRow) in
                        QuoDayRowView(row: row, isLast: row.id == rows.last?.id)
                    }
                }
            }
        }
    }

    /// Déjà répondu « J'y étais pas » sur l'Accueil ou au planning.
    static func isAnswered(_ fact: QuoDayFact, _ answered: [String: PlannedWorkDismissals.Entry]) -> Bool {
        guard let missed = fact.missed else { return false }
        return answered[PlannedWorkDismissals.id(shift: missed.shiftID, start: missed.hours.start, end: missed.hours.end)] != nil
    }

    private func factCard(_ fact: QuoDayFact, day: Date) -> some View {
        PLTCard {
            Text(fact.title)
                .font(.headline)
            Text(fact.reason)
                .font(.subheadline)
            if let missed = fact.missed {
                QuoMissedAnswers(missed: missed) { accept(fact.id) }
            } else {
                HStack(spacing: Theme.Spacing.l) {
                    Button("C'est normal") { accept(fact.id) }
                    if let id = fact.sessionID {
                        QuoSessionLink(sessionID: id, title: "Corriger")
                    } else {
                        NavigationLink("Revoir la semaine") {
                            WeeklyReviewView(week: day)
                        }
                    }
                }
            }
        }
    }

    private func accept(_ id: String) {
        var kept: [String] = normalRaw.split(separator: "\n").map { String($0) }
        kept.append(id)
        normalRaw = Array(kept.suffix(200)).joined(separator: "\n")
    }

    private var sensitivityCard: some View {
        PLTCard {
            Text("Je signale à partir de")
                .font(.headline)
            Picker("Sensibilité", selection: $threshold) {
                Text("15 min").tag(15)
                Text("30 min").tag(30)
                Text("1 h").tag(60)
            }
            .pickerStyle(.segmented)
        }
    }
}

/// « Tu y étais ? » : les mêmes réponses qu'au planning, sans quitter la journée.
private struct QuoMissedAnswers: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var shifts: [PlannedShift]
    @State private var isEditing: Bool = false
    @State private var asksReason: Bool = false
    let missed: QuoMissedShift
    let onNormal: () -> Void

    init(missed: QuoMissedShift, onNormal: @escaping () -> Void) {
        self.missed = missed
        self.onNormal = onNormal
        let id: UUID = missed.shiftID
        _shifts = Query(filter: #Predicate<PlannedShift> { $0.uid == id })
    }

    var body: some View {
        if let shift = shifts.first {
            DOFlowLayout {
                PlanningTick(label: PlanningSupport.range(start: missed.hours.start, end: missed.hours.end)) { log(shift) }
                DOPill(title: "Autres heures") { isEditing = true }
                // Deux créneaux collés : une absence n'en effacerait qu'un.
                if shift.end == missed.hours.end {
                    DOPill(title: "J'y étais pas") { asksReason = true }
                } else {
                    DOPill(title: "C'est normal", action: onNormal)
                }
            }
            .sheet(isPresented: $isEditing) {
                SessionAjoutView(plannedShift: shift, suggestedInterval: missed.hours)
            }
            .confirmationDialog("Pourquoi pas ?", isPresented: $asksReason, titleVisibility: .visible) {
                ForEach(PlanningAbsence.choices(on: shift.start)) { (reason: PlanningAbsence) in
                    Button(reason.rawValue) { PlanningActions.markAbsent(shift, reason: reason, context: context, undo: undoCenter) }
                }
                Button("Annuler", role: .cancel) {}
            }
        } else {
            // Un cours de l'emploi du temps : rien à noter à la main.
            Button("C'est normal", action: onNormal)
        }
    }

    private func log(_ shift: PlannedShift) {
        if !PlanningActions.logSession(shift, interval: missed.hours, context: context, undo: undoCenter) { isEditing = true }
    }
}

/// Un moment de la journée. Une session notée ouvre son détail.
private struct QuoDayRowView: View {
    @Query private var sessions: [WorkSession]
    let row: QuoDayRow
    let isLast: Bool

    init(row: QuoDayRow, isLast: Bool) {
        self.row = row
        self.isLast = isLast
        let id: UUID = row.sessionID ?? row.id
        _sessions = Query(filter: #Predicate<WorkSession> { $0.uid == id })
    }

    var body: some View {
        if let session = sessions.first {
            NavigationLink {
                SessionDetailView(session: session)
            } label: {
                line(showsChevron: true)
            }
            .buttonStyle(.pltTap)
        } else {
            line(showsChevron: false)
        }
    }

    private func line(showsChevron: Bool) -> some View {
        PLTRow(symbol: row.activity.symbolName, tone: row.activity.tone, title: row.place ?? row.activity.title, subtitle: row.status,
               value: row.hours, showsChevron: showsChevron, showsSeparator: !isLast)
    }
}

/// Module end_of_day_countdown (section 82).
struct EndOfDayCountdownView: View {
    @State private var enabled: Set<Int> = QuoStores.countdownThresholds()

    var body: some View {
        FactsReader { facts in
            EndOfDayCountdownContent(facts: facts, enabled: $enabled)
        }
    }
}

private struct EndOfDayCountdownContent: View {
    let facts: AppFacts
    @Binding var enabled: Set<Int>
    @State private var isTurned: Bool = false
    @State private var flip: PhoneFlip = PhoneFlip()
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    var body: some View {
        PLTHeroScreen(title: "Fin de journée", tone: HoursWaiting.asClocked(facts, now: Date(), calendar: Calendar.current).running?.activity.tone ?? .neutral) {
            TimelineView(.periodic(from: Date(), by: 30)) { timeline in
                remaining(now: timeline.date)
            }
        } content: {
            if isEndUnknown, let session = facts.running {
                DOFlowLayout {
                    ForEach(QuoCountdownRules.endChoices(start: session.start, now: Date(), calendar: Calendar.current), id: \.self) { (end: Date) in
                        DOPill(title: Formatting.clock(end, calendar: Calendar.current)) { plan(session, until: end) }
                    }
                }
            }
            if !enabled.isEmpty {
                NotificationAccessBanner(isOptional: true, onGranted: { Task { await QuotidienReminders.sync("end_of_day_countdown", facts: facts) } })
            }
            PLTCard {
                Text("Me prévenir")
                    .font(.headline)
                ForEach(QuoCountdownRules.thresholds, id: \.self) { (minutes: Int) in
                    Toggle(minutes == 60 ? "1 h avant" : "\(minutes) min avant", isOn: binding(minutes))
                        .frame(minHeight: 44)
                }
            }
            LikelyEndsSection(facts: facts).id("end_prediction")
        }
        .toolSettings { LikelyEndsSettings() }
        .onChange(of: enabled) { (_: Set<Int>, value: Set<Int>) in
            QuoStores.setCountdownThresholds(value)
            Task { await QuotidienReminders.sync("end_of_day_countdown", facts: facts) }
        }
    }

    private func binding(_ minutes: Int) -> Binding<Bool> {
        return Binding<Bool>(get: { enabled.contains(minutes) },
                             set: { (isOn: Bool) in if isOn { enabled.insert(minutes) } else { enabled.remove(minutes) } })
    }

    /// L'heure touchée devient un créneau du planning : compte à rebours, retard et bilan s'en servent.
    private func plan(_ session: SessionFact, until end: Date) {
        let start: Date = min(QuoCountdownRules.shiftStart(arrival: session.start, calendar: Calendar.current), end.addingTimeInterval(-900))
        let contracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        let shift: PlannedShift = PlannedShift(start: start, end: end, activity: session.activity, placeUID: session.placeID,
                                               employerUID: session.activity == .work
                                                ? PlanningActions.employerUID(place: session.placeID, start: start, end: end, contracts: contracts) : nil)
        PlanningActions.add([shift], message: "Fin prévue à \(Formatting.clock(end, calendar: Calendar.current))", context: context, undo: undoCenter)
    }

    private var isEndUnknown: Bool {
        guard let session = facts.running else { return false }
        return QuoCountdownRules.expectedEnd(for: session, facts: facts.withClassDays(calendar: Calendar.current), calendar: Calendar.current, now: Date()) == nil
    }

    /// Avec les journées de cours : sans pointer, elles ont une fin aussi.
    private var known: AppFacts { return facts.withClassDays(from: Date(), days: 1, calendar: Calendar.current) }

    @ViewBuilder
    private func remaining(now: Date) -> some View {
        if let session = facts.running {
            if let end = QuoCountdownRules.expectedEnd(for: session, facts: facts.withClassDays(calendar: Calendar.current), calendar: Calendar.current, now: Date()) {
                gauge(session, end: end, now: now)
            } else {
                ToolHeadline("Tu finis à quelle heure ?")
            }
        } else if let session = HoursWaiting.asClocked(known, now: now, calendar: Calendar.current).running,
                  let end = QuoCountdownRules.expectedEnd(for: session, facts: known, calendar: Calendar.current, now: now) {
            // Pas pointé, mais le créneau tourne.
            gauge(session, end: end, now: now)
        } else if let next = facts.nextShift(after: now) {
            PLTHeroCaption(next.activity == .work ? "Ton prochain taf finit à" : (next.activity == .education ? "Tes prochains cours finissent à" : "Prochaine fin à"))
            PLTHeroFigure(Formatting.clock(next.end, calendar: Calendar.current))
            PLTHeroCaption(DonneesText.capitalized(DonneesText.nearDay(next.end, calendar: Calendar.current)))
        } else {
            ToolHeadline("Aucune session en cours")
        }
    }

    /// Le temps qui reste, en chiffres et en sable. Retourné (d'un toucher, ou le téléphone la tête en bas) : le temps fait.
    private func gauge(_ session: SessionFact, end: QuoExpectedEnd, now: Date) -> some View {
        let left: Int = Int((end.date.timeIntervalSince(now) / 60).rounded(.up))
        let clock: String = Formatting.clock(end.date, calendar: Calendar.current)
        let done: Int = max(0, Int(now.timeIntervalSince(session.start) / 60))
        let showsDone: Bool = isTurned != flip.isUpsideDown
        return VStack(spacing: Theme.Spacing.m) {
            VStack(spacing: Theme.Spacing.xs) {
                if showsDone {
                    PLTHeroCaption("Déjà fait")
                    PLTHeroFigure(Formatting.duration(minutes: done))
                    PLTHeroCaption("Depuis \(Formatting.clock(session.start, calendar: Calendar.current))")
                } else {
                    if left > 0 { PLTHeroCaption("Encore") }
                    PLTHeroFigure(left > 0 ? Formatting.duration(minutes: left) : "Fini ?")
                    PLTHeroCaption(end.isPlanned ? "Fin prévue \(clock)" : "D'habitude vers \(clock)")
                }
            }
            .transaction { $0.animation = nil }
            Button { isTurned.toggle() } label: {
                PLTHourglass(start: session.start, end: end.date, tone: session.activity.tone, isTurned: showsDone, turnsOnScreen: !flip.isUpsideDown)
                    .frame(height: 260)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .sensoryFeedback(.impact(weight: .medium), trigger: showsDone)
            .accessibilityLabel(showsDone ? "Voir le temps restant" : "Voir le temps fait")
        }
        .frame(maxWidth: .infinity)
        .rotationEffect(.degrees(flip.isUpsideDown ? 180 : 0))
        .onAppear { flip.listen(true) }
        .onDisappear { flip.listen(false) }
    }
}

/// Module departure_checklist (section 76).
struct DepartureChecklistView: View {
    @State private var list: QuoChecklist = QuoStores.checklist.load(defaultValue: QuoChecklist())
    @State private var picked: ActivityType? = nil

    var body: some View {
        FactsReader { facts in
            DepartureChecklistContent(facts: facts, list: $list, picked: $picked)
        }
    }
}

private struct DepartureChecklistContent: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts
    @Binding var list: QuoChecklist
    @Binding var picked: ActivityType?
    @State private var newItem: String = ""
    /// Le sac était vide en arrivant : les idées restent autour pendant qu'il se remplit.
    @State private var isFilling: Bool = false

    private var nextShift: ShiftFact? {
        return facts.withoutLeaveShifts(calendar: Calendar.current).shifts.first(where: { $0.start > Date() && ($0.activity == .work || $0.activity == .education) })
    }

    /// Choix de l'utilisateur, sinon l'activité du prochain créneau.
    private var activity: ActivityType { return picked ?? nextShift?.activity ?? .work }

    /// Les coches valent pour le jour du prochain créneau de cette activité, sinon pour aujourd'hui.
    private var day: String {
        let next: Date = facts.nextShift(after: Date(), activity: activity)?.start ?? Date()
        return QuoText.dayKey(next, calendar: Calendar.current)
    }

    private var selection: Binding<ActivityType> {
        return Binding<ActivityType>(get: { activity }, set: { (a: ActivityType) in picked = a })
    }

    var body: some View {
        let items: [String] = list.items(for: activity)
        let checked: Int = items.filter { list.isChecked($0, day: day) }.count
        let ideas: [String] = items.isEmpty || isFilling ? Array(missing.prefix(max(0, 5 - items.count))) : []
        return PLTHeroScreen(title: "Avant de partir") {
            Picker("Pour", selection: selection) {
                Text("Taf").tag(ActivityType.work)
                Text("Cours").tag(ActivityType.education)
            }
            .pickerStyle(.segmented)
            DepartureBag(items: items, packed: Set(items.filter { list.isChecked($0, day: day) }), ideas: ideas,
                         tint: activity == .education ? palette.study : palette.work, onToggle: { (item: String) in list.toggle(item, day: day) },
                         onAdd: { (item: String) in add(item) })
            if items.isEmpty {
                ToolHeadline("Tu prends quoi ?")
            } else if checked == items.count {
                ToolHeadline("Tout est bon")
            } else {
                PLTHeroFigure("\(checked)", suffix: "/ \(items.count) prêts")
            }
        } content: {
            if list.remindersOn && !items.isEmpty { NotificationAccessBanner(onGranted: { syncReminders() }) }
            if !items.isEmpty {
                PLTCard {
                    ForEach(items, id: \.self) { (item: String) in
                        itemRow(item)
                    }
                }
            }
            addCard
        } bar: {
            if items.isEmpty && !ideas.isEmpty {
                Button("Mettre les \(ideas.count) dans ma liste") { list.setItems(ideas, for: activity) }
                    .buttonStyle(.pltPrimary)
            } else {
                Button("Tout est bon") { list.checkAll(activity, day: day) }
                    .buttonStyle(.pltPrimary)
                    .disabled(items.isEmpty || checked == items.count)
            }
        }
        .toolSettings("Rappel") { reminderCard }
        .onChange(of: activity) { _, _ in isFilling = false }
        .onChange(of: list) { (_: QuoChecklist, value: QuoChecklist) in
            QuoStores.checklist.save(value)
            Task { await QuotidienReminders.sync("departure_checklist", facts: facts) }
        }
    }

    private func itemRow(_ item: String) -> some View {
        let isOn: Bool = list.isChecked(item, day: day)
        return HStack {
            Button { list.toggle(item, day: day) } label: {
                QuoCheckLabel(title: item, isOn: isOn)
            }
            .buttonStyle(.pltTap)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            Button { remove(item) } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Retirer \(item)")
        }
    }

    private var missing: [String] {
        let items: [String] = list.items(for: activity)
        return QuoChecklistRules.examples(for: activity).filter { !items.contains($0) }
    }

    private var addCard: some View {
        let missing: [String] = self.missing
        return PLTCard {
            HStack {
                PLTTextField("Ajouter un objet", text: $newItem)
                    .textFieldStyle(.plt)
                    .submitLabel(.done)
                    .onSubmit { add(newItem) }
                Button("Ajouter") { add(newItem) }
                    .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !missing.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(missing, id: \.self) { (item: String) in
                            Button { add(item) } label: {
                                PLTChip("+ \(item)")
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.pltTap)
                            .accessibilityLabel("Ajouter \(item)")
                        }
                    }
                }
            }
        }
    }

    private func syncReminders() {
        Task { await QuotidienReminders.sync("departure_checklist", facts: facts) }
    }

    private var reminderCard: some View {
        PLTCard {
            ReminderToggle("Me le rappeler avant mes créneaux", isOn: $list.remindersOn, onGranted: { syncReminders() })
            if list.remindersOn {
                PLTStepperRow("Avant le début", valueText: Formatting.duration(minutes: list.leadMinutes),
                              value: $list.leadMinutes, in: 15...180, step: 15)
            }
        }
    }

    private func add(_ text: String) {
        let clean: String = text.trimmingCharacters(in: .whitespaces)
        newItem = ""
        let items: [String] = list.items(for: activity)
        if clean.isEmpty || items.contains(clean) { return }
        if items.isEmpty { isFilling = true }
        list.setItems(items + [clean], for: activity)
    }

    private func remove(_ item: String) {
        let kind: ActivityType = activity
        let before: [String] = list.items(for: kind)
        list.setItems(before.filter { $0 != item }, for: kind)
        undoCenter?.register(message: "\(item) retiré de la liste.") {
            $list.undo(in: QuoStores.checklist) { $0.setItems(before, for: kind) }
        }
    }
}
