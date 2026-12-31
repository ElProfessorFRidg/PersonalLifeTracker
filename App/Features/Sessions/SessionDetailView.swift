import SwiftUI
import SwiftData

/// Borne d'une session en cours de correction.
private enum EditedBound: Int, Identifiable {
    case start
    case end

    var id: Int { return rawValue }
    var kind: SessionBoundKind { return self == .start ? .start : .end }
}

/// Le détail d'une session connue par son identifiant : cherchée à l'ouverture, pas à chaque ligne d'une liste.
struct SessionByID: View {
    @Environment(\.modelContext) private var context
    let id: UUID

    var body: some View {
        if let session = SessionControls.find(id, in: context) { SessionDetailView(session: session) }
    }
}

/// Ce que l'écran d'une session dit de sa paie.
private struct SessionNet {
    let cents: Int
    let extras: [SessionPayExtra]?
    let missing: [SessionPayExtra.Reason]
    let employer: Employer?
}

/// Écran `session` : la durée comptée en grand, puis de quoi la corriger. Poussé dans une NavigationStack existante.
/// Aucun arrondi n'est jamais écrit dans startDate ou endDate : le choix va dans chosenStart et chosenEnd.
struct SessionDetailView: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var employers: [Employer]
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidesMoney: Bool = false

    let session: WorkSession

    @State private var editedBound: EditedBound? = nil
    @State private var showDeleteDialog: Bool = false
    @State private var showStopDialog: Bool = false
    /// Heure de fin demandée avant la confirmation, nil pour maintenant.
    @State private var stopDate: Date? = nil
    @State private var isDeleted: Bool = false
    @State private var errorMessage: String? = nil
    @State private var addRequest: SessionAddRequest? = nil
    @State private var ticket: ShiftTicket? = nil
    @State private var team: [EchMember] = []

    private var base: CalculationBase { return settings.calculationBase }
    private var calendar: Calendar { return session.calendar }

    var body: some View {
        // « Annuler » sur un démarrage peut supprimer la session pendant qu'elle est affichée.
        let isGone: Bool = isDeleted || session.isDeleted || session.modelContext == nil
        Group {
            if isGone {
                PLTScreen(title: "Session") {
                    EmptyView()
                }
            } else {
                content
            }
        }
        .closesScreen(when: isGone)
        .onAppear { team = TeamImport.known(modules) }
    }

    private var content: some View {
        FactsReader { (facts: AppFacts) in
            // Un départ fixe : « maintenant » changerait l'horloge à chaque dessin, et la relancerait.
            TimelineView(.periodic(from: session.startDate, by: 30)) { timeline in
                page(facts: facts, now: max(timeline.date, Date()))
            }
        }
        .sheet(item: $editedBound) { (bound: EditedBound) in
            FactsReader { (facts: AppFacts) in boundSheet(bound, facts: facts) }
        }
        .sheet(item: $addRequest) { (request: SessionAddRequest) in
            SessionAjoutView(copying: request.copied)
        }
        .sheet(item: $ticket) { (shown: ShiftTicket) in
            ShiftTicketSheet(ticket: shown, money: shown.netCents.map { hidesMoney ? "••••" : "≈ \(settings.formatMoney(PayMath.units(fromCents: $0)))" })
        }
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Supprimer cette session ?", isPresented: $showDeleteDialog, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deleteSession() }
            Button("Annuler", role: .cancel) { }
        } message: {
            Text(undoCenter?.isEnabled == true
                 ? "Elle sort de tes totaux."
                 : "Tu ne pourras pas la récupérer.")
        }
        .confirmationDialog("Arrêter la session ?", isPresented: $showStopDialog, titleVisibility: .visible) {
            Button("Arrêter") { stopNow(at: stopDate) }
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
                bar(facts: facts, now: now)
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
                PLTHeroFigure(Formatting.duration(seconds: session.worked(base: base, now: now).seconds), size: .timer)
                if let drawn = trace(facts) { SessionTraceView(trace: drawn, tone: session.activity.tone) }
            }
            SessionReliabilityBadge(session: session, others: facts.sessions)
        }
    }

    private func trace(_ facts: AppFacts) -> SessionTrace? {
        guard let end = session.endDate else { return nil }
        let pauses: [BreakInterval] = facts.sessions.first(where: { $0.id == session.uid })?.unpaid ?? []
        return SessionTrace.make(start: session.startDate, end: end, activity: session.activity, pauses: pauses, shifts: planned(facts))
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
        if let end = DaySummary.plannedEnd(sessionStart: session.startDate, activity: session.activity, shifts: planned(facts), now: now) {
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
    private func bar(facts: AppFacts, now: Date) -> some View {
        if session.endDate == nil {
            SessionRunningButtons(session: session, overdueEnd: DaySummary.overdueEnd(start: session.startDate, activity: session.activity,
                                                                                         shifts: planned(facts), now: now),
                                  onStop: { stop(at: $0) },
                                  report: { errorMessage = $0 }) {
                Button("Corriger") { editedBound = .start }
            }
        } else if keepsChosenHours {
            // Heures choisies borne par borne : on les garde telles quelles.
            Button("Confirmer \(Formatting.duration(seconds: session.worked(base: base, now: now).seconds))") {
                guard SessionControls.acceptsTap() else { return }
                SessionControls.confirm(session, context: context, undo: undoCenter, report: { errorMessage = $0 })
            }
            .buttonStyle(.pltPrimary)
        } else {
            SessionAnswerButtons(session: session, base: base, report: { errorMessage = $0 })
        }
    }

    private var keepsChosenHours: Bool {
        let hasChoice: Bool = session.chosenStart != nil || session.chosenEnd != nil
        return hasChoice && !session.hasUnresolvedDoubt && session.activity != .unknown
    }

    // MARK: Contenu

    @ViewBuilder
    private func sections(facts: AppFacts, now: Date) -> some View {
        if let message = errorMessage {
            PLTBanner(kind: .error, title: message)
        }
        if !needsAnswer && choices.count > 1 { choiceSection }
        boundTiles(facts: facts, now: now)
        detailSection(facts: facts, now: now)
        if session.activity == .work {
            TeamDayCard(team: team, date: session.startDate, mine: [ShiftFact(start: session.startDate, end: max(session.startDate, session.endDate ?? now))])
        }
        SessionPausesSection(session: session)
        SessionReplacementRow(session: session, facts: facts)
        noteSection
        if session.activity == .work {
            let day: Date = session.startDate
            ToolGroup(spot: session.endDate == nil ? .runningWork : .endedWork, screens: ["day_replay": { AnyView(BLReplayView(day: day)) }])
        }
        actionsSection(facts: facts)
    }

    // MARK: Heures à compter

    private var choices: [SessionChoice] {
        return session.answerChoices(base: base)
    }

    /// Ce qui est compté maintenant, pour une session déjà confirmée.
    private var selection: SessionChoice? {
        guard let end = session.endDate else { return nil }
        return SessionChoiceRules.current(in: choices, start: session.startDate, end: end, chosenStart: session.chosenStart,
                                          chosenEnd: session.chosenEnd, base: base, calendar: calendar)
    }

    private var choiceSection: some View {
        let selected: SessionChoice? = selection
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Heures à compter")
            SessionButtonPair {
                ForEach(choices) { (choice: SessionChoice) in
                    PLTChoiceButton(title: choice.durationText, detail: choice.answer.title, isProminent: false,
                                    isSelected: choice.id == selected?.id) {
                        if choice.id != selected?.id { apply(choice) }
                    }
                }
            }
        }
    }

    private func apply(_ choice: SessionChoice) {
        SessionControls.answer(choice, isRealChoice: choices.count > 1, for: session, base: base, context: context,
                               undo: undoCenter, report: { errorMessage = $0 })
    }

    // MARK: Arrivée et départ

    private func boundTiles(facts: AppFacts, now: Date) -> some View {
        SessionButtonPair {
            Button {
                editedBound = .start
            } label: {
                tile("Arrivée", value: retained(exact: session.startDate, chosen: session.chosenStart),
                     origin: "\(originText(isEnd: false)) \(Formatting.clock(session.startDate, calendar: calendar))")
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Corriger l'arrivée")
            Button {
                editedBound = .end
            } label: {
                if let end = session.endDate {
                    tile("Départ", value: retained(exact: end, chosen: session.chosenEnd),
                         origin: "\(originText(isEnd: true)) \(Formatting.clock(end, calendar: calendar))")
                } else {
                    tile("Départ", value: "En cours", origin: plannedEndText(facts: facts))
                }
            }
            .buttonStyle(.pltTap)
            .accessibilityHint(session.endDate == nil ? "Arrêter à une autre heure" : "Corriger le départ")
        }
    }

    private func planned(_ facts: AppFacts) -> [ShiftFact] {
        if session.activity != .education { return facts.shifts }
        return ClassDayReader.planned(facts: facts, from: session.startDate, days: 1, calendar: calendar)
    }

    private func plannedEndText(facts: AppFacts) -> String {
        let end: Date? = DaySummary.plannedEnd(sessionStart: session.startDate, activity: session.activity, shifts: planned(facts), now: Date())
        return end.map { (date: Date) -> String in "prévu \(Formatting.clock(date, calendar: calendar))" } ?? "pas encore noté"
    }

    private func tile(_ label: String, value: String, origin: String) -> some View {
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
            Text(origin)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// L'heure d'origine reste toujours lisible à côté de l'heure comptée.
    private func originText(isEnd: Bool) -> String {
        switch session.source {
        case .gps: return isEnd ? "détecté" : "détectée"
        case .manual: return isEnd ? "saisi" : "saisie"
        case .planning: return isEnd ? "prévu" : "prévue"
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
        let net: SessionNet? = net(facts: facts, now: now)
        let week: String? = weekText(facts: facts, now: now)
        let exact: String? = exactDuration(now: now)
        let usual: String? = usualText(now: now)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Détails")
            PLTListGroup {
                // Ce qui se lit d'abord, ce qui se règle ensuite.
                if let net = net { netRows(net) }
                if let total = week { PLTRow(title: "Cette semaine", value: total) }
                if let exact = exact { PLTRow(title: "Durée exacte", value: exact) }
                if let usual = usual { PLTRow(title: "D'habitude ici", value: usual) }
                PLTPickerRow("Type", selection: activityBinding) {
                    ForEach(ActivityType.allCases) { (type: ActivityType) in
                        Text(type.title).tag(type)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                .overlay(alignment: .bottom) { DODivider() }
                PLTPickerRow("Lieu", selection: placeBinding) {
                    Text("Aucun lieu").tag(Optional<UUID>.none)
                    ForEach(places) { (place: Place) in
                        Text(place.name).tag(Optional<UUID>.some(place.uid))
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
            }
        }
    }

    /// Nil quand le grand chiffre du haut dit déjà la même chose, ou que le chrono tourne.
    private func exactDuration(now: Date) -> String? {
        if session.endDate == nil { return nil }
        let seconds: Int = session.exactSeconds(now: now)
        let shown: String = seconds % 60 == 0 ? Formatting.duration(seconds: seconds) : SessionRules.durationWithSeconds(seconds)
        return shown == Formatting.duration(seconds: session.worked(base: base, now: now).seconds) ? nil : shown
    }

    /// Pour situer cette session : la durée courante des autres dans ce lieu.
    private func usualText(now: Date) -> String? {
        guard session.endDate != nil, session.activity == .work || session.activity == .education, let place = session.place else { return nil }
        let items: [PlaceHistoryItem] = place.sessions.map { $0.historyItem(base: base, now: now) }
        return PlaceHistory.usualSeconds(items, besides: session.uid).map { Formatting.duration(seconds: $0) }
    }

    /// Le net, puis ce qu'il contient en plus du taux normal. Une majoration inconnue se dit, et s'ouvre là où elle se règle.
    @ViewBuilder
    private func netRows(_ net: SessionNet) -> some View {
        if session.endDate == nil && session.isConfirmed {
            NavigationLink { ModuleScreenHost(moduleID: "live_earnings").modifier(ToolOpening(id: "live_earnings")) } label: {
                PLTRow(title: "Net estimé", value: moneyText(net.cents), showsChevron: true)
            }
            .buttonStyle(.pltRow)
        } else {
            PLTRow(title: "Net estimé", value: moneyText(net.cents))
        }
        if let extras = net.extras {
            ForEach(extras) { (extra: SessionPayExtra) in
                PLTRow(title: "Dont " + extra.reason.title.lowercased() + (extra.percent.map { " " + PaieRuleText.signedPercent($0) } ?? ""),
                       value: moneyText(extra.netCents))
            }
            ForEach(net.missing, id: \.self) { (reason: SessionPayExtra.Reason) in
                if let employer = net.employer {
                    NavigationLink { PaieConventionView(employer: employer) } label: {
                        PLTRow(title: "Majoration " + reason.title.lowercased(), value: "À renseigner", showsChevron: true, isValuePlaceholder: true)
                    }
                    .buttonStyle(.pltRow)
                } else {
                    PLTRow(title: "Majoration " + reason.title.lowercased(), value: "À renseigner", isValuePlaceholder: true)
                }
            }
            if extras.isEmpty && net.missing.isEmpty { PLTRow(title: "Majorations", value: "Aucune") }
        }
    }

    private func moneyText(_ cents: Int) -> String {
        return hidesMoney ? "••••" : "≈ \(settings.formatMoney(PayMath.units(fromCents: cents)))"
    }

    private func net(facts: AppFacts, now: Date) -> SessionNet? {
        guard modules.isActive("pay"), session.activity == .work else { return nil }
        let job: ArgentJob = ArgentJob.at(session.place?.uid, on: session.startDate, facts: facts, now: now, calendar: calendar)
        guard job.hasRate else { return nil }
        let config: ArgentConfig = ArgentConfig.load(facts: facts, job: job)
        guard let cents = SessionPayRules.netCents(sessionID: session.uid, chosenStart: session.chosenStart, chosenEnd: session.chosenEnd,
                                                   job: job, config: config, base: base, now: now, calendar: calendar) else { return nil }
        let extras: [SessionPayExtra]? = SessionPayRules.extras(sessionID: session.uid, chosenStart: session.chosenStart, chosenEnd: session.chosenEnd,
                                                                job: job, config: config, base: base, now: now, calendar: calendar)
        let missing: [SessionPayExtra.Reason] = session.endDate.map { (end: Date) -> [SessionPayExtra.Reason] in
            // Les heures retenues : arrivé à 5 h 54 et compté à 6 h, ce n'est pas la nuit.
            let from: Date = base == .fullHours ? SessionDurations.resolvedBound(exact: session.startDate, chosen: session.chosenStart, calendar: calendar) ?? session.startDate : session.startDate
            let to: Date = base == .fullHours ? SessionDurations.resolvedBound(exact: end, chosen: session.chosenEnd, calendar: calendar) ?? end : end
            return SessionPayRules.missing(start: from, end: to, rules: config.rules, calendar: calendar)
        } ?? []
        return SessionNet(cents: cents, extras: extras, missing: missing, employer: employers.first { $0.uid == job.contract?.employerID })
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
                SessionControls.setActivity(newValue, of: session, context: context, undo: undoCenter, report: { errorMessage = $0 })
            }
        )
    }

    private var placeBinding: Binding<UUID?> {
        return Binding<UUID?>(
            get: { return session.place?.uid },
            set: { (newValue: UUID?) in
                let place: Place? = places.first(where: { (p: Place) -> Bool in p.uid == newValue })
                SessionControls.setPlace(place, of: session, context: context, undo: undoCenter, report: { errorMessage = $0 })
            }
        )
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Notes")
            PLTTextField("Sur cette session", text: noteBinding, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plt)
                .accessibilityLabel("Note de la session")
            SessionNotesRow(session: session)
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

    private func actionsSection(facts: AppFacts) -> some View {
        PLTListGroup {
            if let done = facts.sessions.first(where: { $0.id == session.uid }), ShiftTicket.isPrintable(done, calendar: calendar) {
                PLTRow(symbol: "printer.fill", title: "Imprimer le ticket", action: {
                    ticket = ShiftTicket.make(done, facts: facts, isPayActive: modules.isActive("pay"), now: Date(), calendar: calendar)
                })
            }
            if canResume(facts) {
                PLTRow(symbol: "play.fill", title: "Reprendre cette session", action: { resume() })
            }
            if session.endDate != nil {
                PLTRow(symbol: "plus.square.on.square", title: "Dupliquer",
                       action: { addRequest = SessionAddRequest(copied: session) })
            }
            PLTRow(symbol: "trash",
                   tone: .danger,
                   title: "Supprimer cette session",
                   showsSeparator: false,
                   action: { showDeleteDialog = true })
        }
    }

    // MARK: Actions

    /// Arrêtée par erreur il y a moins d'une heure, et rien d'autre ne tourne.
    private func canResume(_ facts: AppFacts) -> Bool {
        guard let end = session.endDate, Date().timeIntervalSince(end) < SessionControls.resumeWindow else { return false }
        return !facts.sessions.contains(where: { (s: SessionFact) -> Bool in s.end == nil || s.start >= end })
    }

    private func resume() {
        guard SessionControls.acceptsTap() else { return }
        SessionControls.resume(session, context: context, undo: undoCenter, report: { errorMessage = $0 })
    }

    /// Même règle que l'Accueil : immédiat quand ça s'annule, sinon une confirmation.
    private func stop(at date: Date?) {
        guard SessionControls.acceptsTap() else { return }
        if undoCenter?.isEnabled == true {
            stopNow(at: date)
        } else {
            stopDate = date
            showStopDialog = true
        }
    }

    private func stopNow(at date: Date?) {
        guard session.endDate == nil else { return }
        SessionControls.stop(session, at: date, context: context, undo: undoCenter, report: { errorMessage = $0 })
    }

    private func persist() {
        context.saveOrReport()
    }

    private func deleteSession() {
        isDeleted = true
        SessionControls.delete(session, context: context, undo: undoCenter)
    }

    // MARK: Correction d'une borne

    private func boundSheet(_ bound: EditedBound, facts: AppFacts) -> some View {
        let isStart: Bool = bound == .start
        return BoundEditSheet(title: isStart ? "Heure d'arrivée" : "Heure de départ",
                              initial: isStart ? session.startDate : (session.endDate ?? Date()),
                              initialHour: isStart ? session.chosenStart : session.chosenEnd,
                              calendar: calendar,
                              validate: { (date: Date) -> [SessionValidationError] in return validate(bound, date, facts: facts) },
                              hours: { (date: Date) -> [DoubtOption] in return hours(bound, date) },
                              onSave: { (date: Date, hour: Date?) in applyBound(bound, date, hour: hour) })
    }

    private func otherIntervals(_ facts: AppFacts, now: Date) -> [SessionInterval] {
        var result: [SessionInterval] = []
        for other in facts.sessions where other.id != session.uid {
            let end: Date = other.end ?? now
            if end > other.start {
                result.append(SessionInterval(start: other.start, end: end))
            }
        }
        return result
    }

    private func validate(_ bound: EditedBound, _ date: Date, facts: AppFacts) -> [SessionValidationError] {
        let now = Date()
        let newStart: Date = (bound == .start) ? date : session.startDate
        let newEnd: Date = (bound == .end) ? date : (session.endDate ?? now)
        return SessionRules.validate(start: newStart, end: newEnd, now: now, others: otherIntervals(facts, now: now))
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
        if bound == .end && session.endDate == nil {
            SessionControls.stop(session, at: date, context: context, undo: undoCenter, report: { errorMessage = $0 })
            return
        }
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
        let isSame: Bool = session.startDate == before.start && session.endDate == before.end
            && session.chosenStart == before.chosenStart && session.chosenEnd == before.chosenEnd
        if isSame { return }
        let uid: UUID = session.uid
        // Une vraie correction de l'heure vue : la fiabilité en tient compte.
        let gap: TimeInterval = max(abs(session.startDate.timeIntervalSince(before.start)), abs((session.endDate ?? Date.distantPast).timeIntervalSince(before.end ?? Date.distantPast)))
        var fixedID: UUID? = nil
        if session.source == .gps && gap >= 300 {
            let event: DetectionEvent = DetectionEvent(kind: .userCorrected, placeName: session.place?.name, placeUID: session.place?.uid,
                                                       detail: "Heure corrigée dans l'app (session \(uid.uuidString))")
            context.insert(event)
            fixedID = event.uid
        }
        persist()
        LiveActivityService.sessionDidChange()
        let ctx: ModelContext = context
        undoCenter?.register(message: "Heure corrigée") {
            guard let edited = SessionControls.find(uid, in: ctx) else { return }
            edited.startDate = before.start
            // Une session arrêtée depuis garde sa fin.
            if before.end != nil { edited.endDate = before.end }
            edited.chosenStart = before.chosenStart
            edited.chosenEnd = before.chosenEnd
            if let id = fixedID {
                for old in (try? ctx.fetch(FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.uid == id }))) ?? [] { ctx.delete(old) }
            }
            ctx.saveOrReport()
            LiveActivityService.sessionDidChange()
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
            PLTHeroScreen(title: title) {
                PLTHeroFigure(Formatting.clock(value, calendar: calendar))
                PLTHeroCaption(Formatting.dayTitle(value, calendar: calendar))
            } content: {
                if !errors.isEmpty {
                    PLTBanner(kind: .error,
                              title: errors.map { (e: SessionValidationError) -> String in e.message }.joined(separator: " "))
                }
                pickers
                if !options.isEmpty {
                    PLTSectionHeader(title: "Heure à compter")
                    PLTListGroup {
                        ForEach(options, id: \.hour) { (option: DoubtOption) in
                            hourRow(option, isLast: option.hour == options.last?.hour)
                        }
                    }
                }
            } bar: {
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

    /// Heures rondes autour de l'heure d'origine, puis la roue et le jour.
    private var pickers: some View {
        let rounds: [Date] = SessionRules.roundTimes(around: initial, calendar: calendar)
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if !rounds.isEmpty {
                DOFlowLayout {
                    ForEach(rounds, id: \.self) { (date: Date) in
                        DOPill(title: Formatting.clock(date, calendar: calendar), isOn: value == date) { value = date }
                    }
                }
            }
            PLTCard {
                DatePicker(title, selection: $value, displayedComponents: [.hourAndMinute])
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(title)
                DatePicker("Jour", selection: $value, displayedComponents: [.date])
                    .frame(minHeight: 44)
            }
            .environment(\.timeZone, calendar.timeZone)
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
