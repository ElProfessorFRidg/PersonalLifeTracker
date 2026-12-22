import SwiftUI
import SwiftData

/// Borne d'une session en cours de correction.
private enum EditedBound: Int, Identifiable {
    case start
    case end

    var id: Int { return rawValue }
    var kind: SessionBoundKind { return self == .start ? .start : .end }
}

/// Écran `session` : la durée comptée en grand, puis de quoi la corriger. Poussé dans une NavigationStack existante.
/// Aucun arrondi n'est jamais écrit dans startDate ou endDate : le choix va dans chosenStart et chosenEnd.
struct SessionDetailView: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var allSessions: [WorkSession]
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidesMoney: Bool = false

    let session: WorkSession

    @State private var editedBound: EditedBound? = nil
    /// Réponse touchée, pas encore confirmée.
    @State private var picked: SessionQuickAnswer.Kind? = nil
    @State private var showDeleteDialog: Bool = false
    @State private var showStopDialog: Bool = false
    @State private var isDeleted: Bool = false
    @State private var errorMessage: String? = nil
    @State private var duplicateMessage: String? = nil

    private var base: CalculationBase { return settings.calculationBase }
    private var calendar: Calendar { return session.calendar }

    var body: some View {
        // « Annuler » sur un démarrage peut supprimer la session pendant qu'elle est affichée.
        if isDeleted || session.isDeleted || session.modelContext == nil {
            PLTScreen(title: "Session") {
                EmptyView()
            }
            .onAppear { if !isDeleted { dismiss() } }
        } else {
            content
        }
    }

    private var content: some View {
        FactsReader { (facts: AppFacts) in
            TimelineView(.periodic(from: Date(), by: 30)) { timeline in
                page(facts: facts, now: max(timeline.date, Date()))
            }
        }
        .sheet(item: $editedBound) { (bound: EditedBound) in
            boundSheet(bound)
        }
        .confirmationDialog("Supprimer cette session ?", isPresented: $showDeleteDialog, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deleteSession() }
            Button("Annuler", role: .cancel) { }
        } message: {
            Text(undoCenter?.isEnabled == true
                 ? "Elle sort de tes totaux."
                 : "Tu ne pourras pas la récupérer.")
        }
        .confirmationDialog("Arrêter la session ?", isPresented: $showStopDialog, titleVisibility: .visible) {
            Button("Arrêter") { stopNow() }
            Button("Annuler", role: .cancel) { }
        }
    }

    // MARK: Page

    private var pause: BreakRecord? {
        guard session.endDate == nil, modules.isActive("breaks") else { return nil }
        return BreakStore.shared.runningBreak(for: session.uid)
    }

    private var needsAnswer: Bool {
        return session.endDate != nil && SessionRules.needsConfirmation(session.listItem)
    }

    /// Deux écrans : la barre du bas n'est jamais vide.
    @ViewBuilder
    private func page(facts: AppFacts, now: Date) -> some View {
        let tone: PLTTone = pause == nil ? session.activity.tone : .neutral
        if session.endDate == nil || needsAnswer {
            PLTHeroScreen(title: "Session", tone: tone) {
                hero(facts: facts, now: now)
            } content: {
                sections(facts: facts, now: now)
            } bar: {
                bar
            }
        } else {
            PLTHeroScreen(title: "Session", tone: tone) {
                hero(facts: facts, now: now)
            } content: {
                sections(facts: facts, now: now)
            }
        }
    }

    // MARK: Tête

    private func hero(facts: AppFacts, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(SessionDisplay.title(session))
                .font(.system(.title, design: .rounded).weight(.bold))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.Spacing.s) {
                PLTChip(session.activity.title, kind: session.activity.chipKind)
                if SessionRules.needsConfirmation(session.listItem) {
                    PLTChip("À confirmer", kind: .doubt)
                }
            }
            PLTHeroCaption(SessionRules.dayLabel(day: calendar.startOfDay(for: session.startDate), now: now, calendar: calendar))
            if session.endDate == nil {
                runningHero(facts: facts, now: now)
            } else {
                PLTHeroFigure(shownDuration(now: now), size: .timer)
            }
            SessionReliabilityBadge(session: session, others: allSessions)
        }
    }

    /// Durée comptée, ou celle de la réponse touchée avant de confirmer.
    private func shownDuration(now: Date) -> String {
        if needsAnswer, let choice = selection { return choice.durationText }
        return Formatting.duration(seconds: session.worked(base: base, now: now).seconds)
    }

    @ViewBuilder
    private func runningHero(facts: AppFacts, now: Date) -> some View {
        if let current = pause {
            SessionChrono(label: "Durée de la pause", size: 80) { (date: Date) -> Int in
                return Int(date.timeIntervalSince(current.start))
            }
            PLTHeroCaption("En pause depuis \(Formatting.clock(current.start, calendar: calendar)), \(session.activity.title.lowercased()) \(Formatting.duration(seconds: session.worked(base: base, now: now).seconds))")
        } else {
            SessionChrono(label: "\(session.activity.title) en cours", size: 80) { (date: Date) -> Int in
                return session.worked(base: base, now: date).seconds
            }
        }
        if let end = DaySummary.plannedEnd(sessionStart: session.startDate, activity: session.activity, shifts: facts.shifts) {
            let endText: String = Formatting.clock(end, calendar: calendar)
            PLTProgressTrack(fraction: SessionChoiceRules.fraction(start: session.startDate, plannedEnd: end, now: now),
                             tone: session.activity.tone, summary: "Fin prévue à \(endText)")
            HStack {
                PLTHeroCaption("Arrivée \(Formatting.clock(session.startDate, calendar: calendar))")
                Spacer(minLength: Theme.Spacing.s)
                PLTHeroCaption(now.timeIntervalSince(end) >= 60
                               ? "Prévue \(endText), +\(Formatting.duration(seconds: Int(now.timeIntervalSince(end))))"
                               : "Fin prévue \(endText)")
            }
        }
    }

    // MARK: Barre du bas

    @ViewBuilder
    private var bar: some View {
        if session.endDate == nil {
            SessionRunningButtons(session: session, onStop: { stop() }, report: { errorMessage = $0 }) {
                Button("Corriger") { editedBound = .start }
            }
        } else if let choice = selection {
            Button("Confirmer \(choice.durationText)") { apply(choice) }
                .buttonStyle(.pltPrimary)
        } else if session.hasUnresolvedDoubt {
            Button("Confirmer") { }
                .buttonStyle(.pltPrimary)
                .disabled(true)
                .accessibilityHint("Choisis d'abord les heures à compter")
        } else {
            // Heures choisies borne par borne : on les garde telles quelles.
            Button("Confirmer \(Formatting.duration(seconds: session.worked(base: base, now: Date()).seconds))") {
                SessionControls.confirm(session, context: context, undo: undoCenter, report: { errorMessage = $0 })
            }
            .buttonStyle(.pltPrimary)
        }
    }

    // MARK: Contenu

    @ViewBuilder
    private func sections(facts: AppFacts, now: Date) -> some View {
        if let message = errorMessage {
            PLTBanner(kind: .error, title: message)
        }
        if choices.count > 1 { choiceSection }
        boundTiles(facts: facts, now: now)
        detailSection(facts: facts, now: now)
        SessionPausesSection(session: session)
        noteSection
        SessionNotesRow(session: session)
        actionsSection
    }

    // MARK: Heures à compter

    private var choices: [SessionChoice] {
        guard let end = session.endDate else { return [] }
        return SessionChoiceRules.choices(start: session.startDate, end: end, base: base,
                                          unpaid: UnpaidBreaks.intervals(for: session.uid), calendar: calendar)
    }

    /// Réponse touchée, sinon la seule possible, sinon la dernière donnée. Une zone de doute sans passé ne coche rien.
    private var selection: SessionChoice? {
        guard let end = session.endDate else { return nil }
        let all: [SessionChoice] = choices
        if let kind = picked { return all.first(where: { $0.answer.kind == kind }) }
        if all.count == 1 { return all.first }
        let current: SessionChoice? = SessionChoiceRules.current(in: all, start: session.startDate, end: end, chosenStart: session.chosenStart,
                                                                 chosenEnd: session.chosenEnd, base: base, calendar: calendar)
        if session.chosenStart != nil || session.chosenEnd != nil || !needsAnswer { return current }
        if let last = SessionAnswerMemory().last { return all.first(where: { $0.answer.kind == last }) }
        return current
    }

    private var choiceSection: some View {
        let selected: SessionChoice? = selection
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Heures à compter")
            SessionButtonPair {
                ForEach(choices) { (choice: SessionChoice) in
                    PLTChoiceButton(title: choice.durationText, detail: choice.answer.title, isProminent: false,
                                    isSelected: choice.id == selected?.id) {
                        pick(choice)
                    }
                }
            }
        }
    }

    /// Session à confirmer : on coche, « Confirmer » enregistre. Session déjà confirmée : un tap suffit, avec « Annuler ».
    private func pick(_ choice: SessionChoice) {
        if needsAnswer {
            picked = choice.answer.kind
        } else if choice.id != selection?.id {
            apply(choice)
        }
    }

    private func apply(_ choice: SessionChoice) {
        SessionControls.answer(choice, isRealChoice: choices.count > 1, for: session, base: base, context: context,
                               undo: undoCenter, report: { errorMessage = $0 })
        picked = nil
    }

    // MARK: Arrivée et départ

    private func boundTiles(facts: AppFacts, now: Date) -> some View {
        SessionButtonPair {
            Button {
                editedBound = .start
            } label: {
                tile("Arrivée", value: retained(exact: session.startDate, chosen: session.chosenStart), exact: session.startDate)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Corriger l'arrivée")
            if let end = session.endDate {
                Button {
                    editedBound = .end
                } label: {
                    tile("Départ", value: retained(exact: end, chosen: session.chosenEnd), exact: end)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Corriger le départ")
            }
        }
    }

    private func tile(_ label: String, value: String, exact: Date) -> some View {
        PLTCard {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: Theme.Spacing.xs)
                Image(systemName: "pencil")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            Text(value)
                .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(originText) \(Formatting.clock(exact, calendar: calendar))")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// L'heure d'origine reste toujours lisible à côté de l'heure comptée.
    private var originText: String {
        switch session.source {
        case .gps: return "détectée"
        case .manual: return "saisie"
        case .planning: return "prévue"
        }
    }

    /// Heure comptée. L'heure exacte quand elle fait foi : base exacte, session en cours, ou choix pas encore fait.
    private func retained(exact: Date, chosen: Date?) -> String {
        if base == .fullHours, session.endDate != nil, !session.hasUnresolvedDoubt,
           let hour = SessionDurations.resolvedBound(exact: exact, chosen: chosen, calendar: calendar) {
            return Formatting.clock(hour, calendar: calendar)
        }
        return Formatting.clock(exact, calendar: calendar)
    }

    // MARK: Détails

    private func detailSection(facts: AppFacts, now: Date) -> some View {
        let net: String? = netText(facts: facts, now: now)
        let week: String? = weekText(facts: facts, now: now)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Détails")
            PLTListGroup {
                PLTPickerRow("Type", selection: activityBinding) {
                    ForEach(ActivityType.allCases) { (type: ActivityType) in
                        Text(type.title).tag(type)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                if let money = net {
                    PLTRow(title: "Net estimé", value: money)
                }
                if let total = week {
                    PLTRow(title: "Cette semaine", value: total)
                }
                PLTRow(title: "Durée exacte", value: exactDuration(now: now), showsSeparator: false)
            }
        }
    }

    /// Une session en cours n'affiche pas de secondes ici : le chrono les a déjà.
    private func exactDuration(now: Date) -> String {
        let seconds: Int = session.exactSeconds(now: now)
        return session.endDate == nil ? Formatting.duration(seconds: seconds) : SessionRules.durationWithSeconds(seconds)
    }

    private func netText(facts: AppFacts, now: Date) -> String? {
        guard modules.isActive("pay"), session.activity == .work else { return nil }
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        guard job.hasRate else { return nil }
        let choice: SessionQuickAnswer? = needsAnswer ? selection?.answer : nil
        let cents: Int? = SessionPayRules.netCents(sessionID: session.uid,
                                                   chosenStart: choice.map { $0.chosenStart } ?? session.chosenStart,
                                                   chosenEnd: choice.map { $0.chosenEnd } ?? session.chosenEnd,
                                                   job: job, config: ArgentConfig.load(facts: facts, job: job),
                                                   base: base, now: now, calendar: calendar)
        guard let known = cents else { return nil }
        return hidesMoney ? "••••" : "≈ \(settings.formatMoney(PayMath.units(fromCents: known)))"
    }

    /// Seulement pendant le taf : où en est la semaine face au contrat.
    private func weekText(facts: AppFacts, now: Date) -> String? {
        guard session.endDate == nil, session.activity == .work else { return nil }
        let week: AccueilWeek = AccueilRules.week(facts: facts, confirmed: [], now: now, calendar: calendar)
        guard let quota = week.quotaMinutes else { return nil }
        return "\(ContractHoursText.hours(week.doneMinutes)) / \(ContractHoursText.hours(quota))"
    }

    private var activityBinding: Binding<ActivityType> {
        return Binding<ActivityType>(
            get: { return session.activity },
            set: { (newValue: ActivityType) in
                session.activity = newValue
                persist()
                // Section 11 : toute correction crée une règle locale limitée à son contexte (voir HabitLearning).
                HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
            }
        )
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Note de session")
            PLTTextField("Note", text: noteBinding, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plt)
                .accessibilityLabel("Note de la session")
        }
    }

    private var noteBinding: Binding<String> {
        return Binding<String>(
            get: { return session.note },
            set: { (newValue: String) in
                session.note = newValue
                persist()
            }
        )
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let message = duplicateMessage {
                PLTBanner(kind: .info, title: message)
            }
            PLTListGroup {
                PLTRow(symbol: "plus.square.on.square",
                       title: "Dupliquer sur aujourd'hui",
                       action: { duplicateToToday() })
                PLTRow(symbol: "trash",
                       tone: .danger,
                       title: "Supprimer cette session",
                       showsSeparator: false,
                       action: { showDeleteDialog = true })
            }
        }
    }

    // MARK: Actions

    /// Même règle que l'Accueil : immédiat quand ça s'annule, sinon une confirmation.
    private func stop() {
        if undoCenter?.isEnabled == true {
            stopNow()
        } else {
            showStopDialog = true
        }
    }

    private func stopNow() {
        guard session.endDate == nil else { return }
        SessionControls.stop(session, context: context, undo: undoCenter, report: { errorMessage = $0 })
    }

    private func duplicateToToday() {
        let failure: String? = SessionActions.duplicateToToday(session, all: allSessions, context: context, now: Date())
        errorMessage = failure
        duplicateMessage = failure == nil ? "Session dupliquée sur aujourd'hui, à confirmer." : nil
    }

    private func persist() {
        context.saveOrReport()
    }

    private func deleteSession() {
        let copy: ExportedSession = UndoSnapshots.exportedSession(session)
        let ctx: ModelContext = context
        isDeleted = true
        context.delete(session)
        context.saveOrReport()
        undoCenter?.register(message: "Session supprimée") {
            try? UndoSnapshots.restoreSession(copy, context: ctx)
        }
        dismiss()
    }

    // MARK: Correction d'une borne

    private func boundSheet(_ bound: EditedBound) -> some View {
        let isStart: Bool = bound == .start
        return BoundEditSheet(title: isStart ? "Heure d'arrivée" : "Heure de départ",
                              initial: isStart ? session.startDate : (session.endDate ?? Date()),
                              initialHour: isStart ? session.chosenStart : session.chosenEnd,
                              calendar: calendar,
                              validate: { (date: Date) -> [SessionValidationError] in return validate(bound, date) },
                              hours: { (date: Date) -> [DoubtOption] in return hours(bound, date) },
                              onSave: { (date: Date, hour: Date?) in applyBound(bound, date, hour: hour) })
    }

    private func otherIntervals(now: Date) -> [SessionInterval] {
        var result: [SessionInterval] = []
        for other in allSessions {
            if other.uid == session.uid { continue }
            let end: Date = other.endDate ?? now
            if end > other.startDate {
                result.append(SessionInterval(start: other.startDate, end: end))
            }
        }
        return result
    }

    private func validate(_ bound: EditedBound, _ date: Date) -> [SessionValidationError] {
        let now = Date()
        let newStart: Date = (bound == .start) ? date : session.startDate
        let newEnd: Date = (bound == .end) ? date : (session.endDate ?? now)
        return SessionRules.validate(start: newStart, end: newEnd, now: now, others: otherIntervals(now: now))
    }

    /// Les deux heures pleines possibles d'une borne en zone de doute. Vide en base exacte, ou tant que la session tourne.
    private func hours(_ bound: EditedBound, _ date: Date) -> [DoubtOption] {
        guard base == .fullHours, let end = session.endDate else { return [] }
        return SessionRules.doubtOptions(bound: bound.kind,
                                         start: bound == .start ? date : session.startDate,
                                         end: bound == .end ? date : end,
                                         chosenStart: bound == .start ? nil : session.chosenStart,
                                         chosenEnd: bound == .end ? nil : session.chosenEnd,
                                         calendar: calendar)
    }

    /// Corrige une borne. Un choix d'heure pleine fait pour l'ancienne heure ne vaut plus rien : il est effacé.
    private func applyBound(_ bound: EditedBound, _ date: Date, hour: Date?) {
        let before: (start: Date, end: Date?, chosenStart: Date?, chosenEnd: Date?) =
            (session.startDate, session.endDate, session.chosenStart, session.chosenEnd)
        switch bound {
        case .start:
            if date != session.startDate {
                session.startDate = date
                session.chosenStart = nil
            }
            if let kept = hour { session.chosenStart = kept }
        case .end:
            if date != session.endDate {
                session.endDate = date
                session.chosenEnd = nil
            }
            if let kept = hour { session.chosenEnd = kept }
        }
        picked = nil
        persist()
        if session.endDate == nil { LiveActivityService.sessionDidChange() }
        let uid: UUID = session.uid
        let ctx: ModelContext = context
        undoCenter?.register(message: "Heure corrigée") {
            guard let edited = SessionControls.find(uid, in: ctx) else { return }
            edited.startDate = before.start
            // Une session arrêtée depuis garde sa fin.
            if before.end != nil { edited.endDate = before.end }
            edited.chosenStart = before.chosenStart
            edited.chosenEnd = before.chosenEnd
            ctx.saveOrReport()
            if edited.endDate == nil { LiveActivityService.sessionDidChange() }
        }
    }
}

/// Date et heure d'une borne, avec les erreurs revérifiées à chaque changement et le choix d'heure pleine en zone de doute.
private struct BoundEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let initial: Date
    let calendar: Calendar
    let validate: (Date) -> [SessionValidationError]
    let hours: (Date) -> [DoubtOption]
    let onSave: (Date, Date?) -> Void
    @State private var value: Date
    @State private var hour: Date?

    init(title: String,
         initial: Date,
         initialHour: Date?,
         calendar: Calendar,
         validate: @escaping (Date) -> [SessionValidationError],
         hours: @escaping (Date) -> [DoubtOption],
         onSave: @escaping (Date, Date?) -> Void) {
        self.title = title
        self.initial = initial
        self.calendar = calendar
        self.validate = validate
        self.hours = hours
        self.onSave = onSave
        _value = State(initialValue: initial)
        _hour = State(initialValue: initialHour)
    }

    var body: some View {
        let errors: [SessionValidationError] = validate(value)
        let options: [DoubtOption] = errors.isEmpty ? hours(value) : []
        return NavigationStack {
            PLTScreen(title: title) {
                if !errors.isEmpty {
                    PLTBanner(kind: .error,
                              title: errors.map { (e: SessionValidationError) -> String in e.message }.joined(separator: " "))
                }
                PLTCard {
                    DatePicker(title, selection: $value, displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.graphical)
                        .environment(\.timeZone, calendar.timeZone)
                        .accessibilityLabel(title)
                }
                if !options.isEmpty {
                    PLTSectionHeader(title: "Heure à compter")
                    PLTListGroup {
                        ForEach(options, id: \.hour) { (option: DoubtOption) in
                            hourRow(option, isLast: option.hour == options.last?.hour)
                        }
                    }
                }
                Button("Enregistrer") {
                    onSave(value, options.first(where: { $0.hour == hour })?.hour)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(!errors.isEmpty)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
    }

    private func hourRow(_ option: DoubtOption, isLast: Bool) -> some View {
        let clock: String = Formatting.clock(option.hour, calendar: calendar)
        let duration: String = Formatting.duration(seconds: option.resultingSeconds)
        return PLTRadioRow(title: clock,
                           value: duration,
                           selected: hour == option.hour,
                           showsSeparator: !isLast,
                           accessibilityText: "\(clock), durée \(duration)",
                           action: { hour = option.hour })
    }
}
