import SwiftUI
import SwiftData

/// Onglet Accueil (écran `accueil`) : carte Maintenant, session en cours, chiffres du jour, ruban et sessions du jour.
/// En-tête compact (PLTRootHeader) avec les boutons Ajouter et Réglages.
struct AccueilView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Query(sort: \WorkSession.startDate, order: .reverse) private var sessions: [WorkSession]
    @Query private var places: [Place]
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage("plt.now_card.placeSkippedUntil") private var placeSkippedUntil: Double = 0
    @AppStorage(RoughDayStore.lastDayKey) private var roughDay: Double = 0
    let onReviewPlaces: () -> Void

    @State private var showStart: Bool = false
    @State private var showAdd: Bool = false
    @State private var showStopConfirm: Bool = false
    @State private var doubtSession: WorkSession?
    @State private var errorMessage: String?
    @State private var showAddPlace: Bool = false
    @State private var showWaiting: Bool = false
    @State private var whySession: WorkSession?
    @State private var correctedSession: WorkSession?
    @State private var isVisible: Bool = false
    /// Change après « Pas maintenant » pour relire les reports.
    @State private var postponeVersion: Int = 0

    var body: some View {
        let hasRunning: Bool = sessions.contains { $0.endDate == nil }
        let interval: TimeInterval = hasRunning ? 1 : 30
        let placeCount = modules.isActive("place_discovery") ? geofence.discovery.suggestions(excluding: places).count : 0
        let screen = PLTScreen(title: "Accueil", hidesNavigationBar: true) {
            TimelineView(.periodic(from: Date(), by: interval)) { timeline in
                content(now: timeline.date, placeCount: placeCount)
            }
        }
        return routed(screen)
        .sheet(isPresented: $showStart) {
            DemarrerSheet()
        }
        .sheet(isPresented: $showAdd) {
            SessionAjoutView()
        }
        .sheet(item: $doubtSession) { session in
            DouteView(session: session)
        }
        .confirmationDialog("Arrêter la session ?", isPresented: $showStopConfirm, titleVisibility: .visible) {
            Button("Arrêter") { stopRunning() }
            Button("Annuler", role: .cancel) { }
        }
    }

    /// Feuilles de la carte Maintenant, rappels du quotidien, et ouverture d'une session demandée par une notification.
    private func routed<Screen: View>(_ screen: Screen) -> some View {
        screen
        .background { QuotidienSync() }
        .modifier(AccueilNowSheets(showAddPlace: $showAddPlace, showWaiting: $showWaiting, whySession: $whySession))
        .navigationDestination(item: $correctedSession) { (session: WorkSession) in
            SessionDetailView(session: session)
        }
        .onAppear {
            isVisible = true
            openPendingCorrection()
        }
        .onDisappear { isVisible = false }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { openPendingCorrection() }
        }
        .onReceive(NotificationCenter.default.publisher(for: PendingCorrectionStore.changed)) { _ in
            openPendingCorrection()
        }
    }

    // MARK: Contenu

    private func input(for session: WorkSession) -> DaySessionInput {
        return DaySessionInput(id: session.uid, start: session.startDate, end: session.endDate,
                               activity: session.activity, chosenStart: session.chosenStart, chosenEnd: session.chosenEnd)
    }

    private func target(of decision: NowDecision) -> WorkSession? {
        switch decision {
        case .chooseDoubt(let id), .confirmDetected(let id), .confirmRunning(let id):
            return sessions.first(where: { $0.uid == id })
        case .firstDay, .calm:
            return nil
        }
    }

    private func nowCandidates(now: Date) -> [NowCandidate] {
        return sessions.map { (s: WorkSession) -> NowCandidate in
            NowCandidate(id: s.uid, start: s.startDate, end: s.endDate, hasUnresolvedDoubt: s.hasUnresolvedDoubt,
                         needsConfirmation: DaySummary.asksConfirmation(isConfirmed: s.isConfirmed, start: s.startDate, now: now))
        }
    }

    private func shiftFacts() -> [ShiftFact] {
        return shifts.map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID)
        }
    }

    /// La carte si le module est actif, sinon le bandeau « à confirmer » (section 122).
    @ViewBuilder
    private func nowSection(now: Date, workSeconds: Int, calendar: Calendar) -> some View {
        let candidates: [NowCandidate] = nowCandidates(now: now)
        let waiting: [NowCandidate] = DaySummary.waiting(candidates: candidates)
        if modules.isActive("now_card") {
            nowCard(now: now, candidates: candidates, waiting: waiting, workSeconds: workSeconds, calendar: calendar)
        } else if !waiting.isEmpty {
            PLTBanner(kind: .info,
                      title: waiting.count == 1 ? "1 truc à confirmer" : "\(waiting.count) trucs à confirmer",
                      actionTitle: "Voir", action: { showWaiting = true })
        }
    }

    private func nowCard(now: Date, candidates: [NowCandidate], waiting: [NowCandidate], workSeconds: Int,
                         calendar: Calendar) -> some View {
        _ = postponeVersion
        let decision: NowDecision = DaySummary.decideNow(candidates: candidates, postponed: NowPostponeStore().active(now: now))
        let session: WorkSession? = target(of: decision)
        let planned: [ShiftFact] = shiftFacts()
        var finished: Bool = false
        if let s = session, s.endDate == nil {
            let end: Date? = DaySummary.plannedEnd(sessionStart: s.startDate, activity: s.activity, shifts: planned)
            finished = DaySummary.looksFinished(start: s.startDate, plannedEnd: end, now: now)
        }
        let isRough: Bool = calendar.isDate(Date(timeIntervalSince1970: roughDay), inSameDayAs: now) && modules.isActive("rough_day")
        let next: ShiftFact? = planned.first(where: { $0.start > now })
        let calm: String = isRough
            ? "C'est fini pour aujourd'hui, repose-toi."
            : DaySummary.calmMessage(workSeconds: workSeconds, nextShift: next, now: now, calendar: calendar)
        let shownID: UUID? = session?.uid
        return AccueilNowCard(decision: decision,
                              session: session,
                              looksFinished: finished,
                              proposesFirstPlace: places.isEmpty && now.timeIntervalSince1970 >= placeSkippedUntil,
                              calmMessage: calm,
                              othersCount: waiting.filter { $0.id != shownID }.count,
                              actions: nowActions(session: session))
    }

    private func nowActions(session: WorkSession?) -> NowCardActions {
        return NowCardActions(
            onStop: { showStopConfirm = true },
            onChooseDoubt: { doubtSession = session },
            onConfirm: { confirm(session) },
            onPostpone: { postpone(session) },
            onAddPlace: { showAddPlace = true },
            onSkipFirstPlace: { placeSkippedUntil = Date().addingTimeInterval(86_400).timeIntervalSince1970 },
            onShowOthers: { showWaiting = true },
            onWhy: { whySession = session })
    }

    private func content(now: Date, placeCount: Int) -> some View {
        let cal: Calendar = Calendar.current
        let base: CalculationBase = settings.calculationBase
        let running: WorkSession? = sessions.first(where: { $0.endDate == nil })
        let today: [WorkSession] = sessions
            .filter { DaySummary.overlapsDay(start: $0.startDate, end: $0.endDate, day: now, now: now, calendar: cal) }
            .sorted { $0.startDate < $1.startDate }
        let inputs: [DaySessionInput] = sessions.map { input(for: $0) }
        let work: ActivityDayTotal = DaySummary.total(activity: .work, day: now, inputs: inputs, base: base, now: now, calendar: cal)
        let study: ActivityDayTotal = DaySummary.total(activity: .education, day: now, inputs: inputs, base: base, now: now, calendar: cal)

        return VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            header(now: now, calendar: cal)

            if let message = errorMessage {
                PLTBanner(kind: .error, title: message)
            }

            RecoveryCardsSection(now: now, calendar: cal, running: running)

            nowSection(now: now, workSeconds: work.seconds, calendar: cal)

            SetupCard()

            if let live = running {
                AccueilRunningCard(session: live, now: now, onStop: { showStopConfirm = true })
            } else {
                Button {
                    errorMessage = nil
                    showStart = true
                } label: {
                    Label("Démarrer", systemImage: "play.fill")
                }
                .buttonStyle(.pltPrimary)
            }

            if modules.isActive("weekly_review") {
                let week = PlanningRules.weekStart(for: now, calendar: cal)
                let previousWeek = PlanningRules.shiftWeek(week, by: -1, calendar: cal)
                let unfinished = sessions.filter {
                    $0.endDate.map { $0 > previousWeek } == true && WeeklyReviewView.needsReview($0)
                }
                if let latest = unfinished.first {
                    NavigationLink {
                        WeeklyReviewView(week: latest.endDate.map { $0 > week ? now : previousWeek } ?? now)
                    } label: {
                        PLTRow(symbol: "checklist", title: "Revoir tes sessions",
                               subtitle: "Vérifie les horaires et les activités détectés.",
                               showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.plain)
                }
            }

            if placeCount > 0 {
                PLTListGroup {
                    PLTRow(symbol: "mappin.and.ellipse", title: placeCount == 1 ? "1 lieu à vérifier" : "\(placeCount) lieux à vérifier",
                           subtitle: "Vérifie les arrêts détectés et choisis comment les classer.",
                           showsChevron: true, showsSeparator: false, action: onReviewPlaces)
                }
            }

            Group {
                NudgesSection()
                todaySection(work: work, study: study, base: base)
            }
            daySection(today: today, now: now, calendar: cal, base: base)
        }
    }

    private func header(now: Date, calendar: Calendar) -> some View {
        let eyebrow: String = Formatting.dayTitle(now, calendar: calendar)
        return PLTRootHeader(eyebrow: eyebrow, title: "Salut !") {
            PLTIconButton(systemName: "plus", label: "Ajouter") {
                showAdd = true
            }
            NavigationLink {
                ReglagesView()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(palette.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Réglages")
        }
    }

    private func todaySection(work: ActivityDayTotal, study: ActivityDayTotal, base: CalculationBase) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Aujourd'hui")
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                StatTile(label: "Cours", value: DaySummary.tileValue(study),
                         note: DaySummary.tileNote(study, base: base), tone: .study)
                StatTile(label: "Taf", value: DaySummary.tileValue(work),
                         note: DaySummary.tileNote(work, base: base), tone: .work)
            }
        }
    }

    private func daySection(today: [WorkSession], now: Date, calendar: Calendar, base: CalculationBase) -> some View {
        let inputs: [DayTimelineInput] = today.map { $0.timelineInput }
        let segments: [DaySegment] = DayTimeline.segments(day: now, inputs: inputs, now: now, calendar: calendar)
        let range: HourRange = DayTimeline.visibleRange(segments: segments)
        let nowHour: Double? = DayTimeline.nowHour(day: now, now: now, calendar: calendar)
        let summary: String = DayTimeline.summary(segments: segments)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ta journée")
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                NavigationLink {
                    SessionsView()
                } label: {
                    Text("Tout voir")
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
            }
            if today.isEmpty {
                PLTCard {
                    Text("Rien de noté aujourd'hui.")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    Text("Dès que tu démarres une session, elle apparaît ici avec ton ruban de la journée.")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                PLTCard {
                    HourRibbon(segments: segments, range: range, nowHour: nowHour, summary: summary)
                }
                PLTListGroup {
                    ForEach(Array(today.enumerated()), id: \.element.uid) { item in
                        NavigationLink {
                            SessionDetailView(session: item.element)
                        } label: {
                            PLTRow(symbol: item.element.activity.symbolName,
                                   tone: item.element.activity.tone,
                                   title: item.element.activity.title,
                                   subtitle: rowSubtitle(item.element),
                                   value: rowValue(item.element, now: now, base: base),
                                   showsChevron: true,
                                   showsSeparator: item.offset < today.count - 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func rowSubtitle(_ session: WorkSession) -> String {
        let cal: Calendar = session.calendar
        let start: String = Formatting.clock(session.startDate, calendar: cal)
        var range: String = "depuis \(start)"
        if let end = session.endDate {
            range = "\(start) à \(Formatting.clock(end, calendar: cal))"
        }
        var text: String = range
        if let place = session.place {
            text = "\(place.name), \(range)"
        }
        if session.endDate != nil && session.hasUnresolvedDoubt {
            text += ". À confirmer"
        }
        return text
    }

    private func rowValue(_ session: WorkSession, now: Date, base: CalculationBase) -> String {
        if session.endDate == nil {
            return Formatting.duration(seconds: session.exactSeconds(now: now))
        }
        let end: Date = session.effectiveEnd(now: now)
        let retained = SessionDurations.retained(base: base, start: session.startDate, end: end,
                                                 chosenStart: session.chosenStart, chosenEnd: session.chosenEnd,
                                                 calendar: session.calendar)
        return Formatting.duration(seconds: retained.seconds)
    }

    // MARK: Actions

    private func confirm(_ session: WorkSession?) {
        guard let session = session else { return }
        session.isConfirmed = true
        context.insert(DetectionEvent(kind: .arrivalConfirmed, placeName: session.place?.name, placeUID: session.place?.uid,
                                      detail: "Confirmé depuis l'Accueil (session \(session.uid.uuidString))"))
        do {
            try context.save()
            errorMessage = nil
        } catch {
            session.isConfirmed = false
            errorMessage = "Impossible d'enregistrer ta réponse. Réessaie."
            return
        }
        HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
        NotificationCoordinator.sessionAnswered(session.uid)
        NowPostponeStore().clear(session.uid)
        let clock: String = Formatting.clock(session.startDate, calendar: session.calendar)
        let uid: UUID = session.uid
        let done: String = session.endDate == nil ? "C'est noté : arrivée à \(clock)." : "C'est noté."
        undoCenter?.register(message: done) {
            let all: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
            all.first(where: { $0.uid == uid })?.isConfirmed = false
            try? context.save()
        }
    }

    private func postpone(_ session: WorkSession?) {
        guard let session = session else { return }
        NowPostponeStore().postpone(session.uid, now: Date())
        postponeVersion += 1
    }

    /// « Corriger » dans une notification : ouvre la session dès que l'Accueil est affiché.
    private func openPendingCorrection() {
        let store: PendingCorrectionStore = PendingCorrectionStore()
        guard isVisible, let uid = store.sessionUID else { return }
        store.clear()
        let all: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
        guard let session = all.first(where: { $0.uid == uid }) else { return }
        if session.endDate != nil && session.hasUnresolvedDoubt {
            doubtSession = session
        } else {
            correctedSession = session
        }
    }

    private func stopRunning() {
        let service = SessionService(context: context)
        do {
            _ = try service.stopRunning(now: Date())
            errorMessage = nil
        } catch {
            errorMessage = "Impossible d'arrêter la session. Réessaie."
        }
    }
}
