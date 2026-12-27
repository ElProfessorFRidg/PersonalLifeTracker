import SwiftUI
import SwiftData

/// Tout ce dont dépend `AccueilData`. Une demi-minute au plus entre deux calculs.
private struct AccueilKey: Equatable {
    let facts: AppFacts
    let active: Set<String>
    let openedRetros: String
    let hiddenRetros: String
    let revision: Int
    let slot: Int
}

/// Onglet Accueil : la journée sur un cadran, l'action du moment dessous, puis ce qui demande une réponse.
struct AccueilView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    /// Seulement ce qui tourne : l'historique est dans la photographie des faits, lue une fois.
    @Query(filter: #Predicate<WorkSession> { $0.endDate == nil }, sort: \WorkSession.startDate, order: .reverse) private var underway: [WorkSession]
    @Query private var places: [Place]
    @AppStorage(RoughDayStore.lastDayKey) private var roughDay: Double = 0
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidesMoney: Bool = false
    /// Le dernier ticket détaché.
    @AppStorage("plt.ticket.torn") private var tornTicket: String = ""
    @AppStorage(RetroSeen.openedKey) private var openedRetros: String = ""
    @AppStorage(RetroSeen.hiddenKey) private var hiddenRetros: String = ""
    let onReviewPlaces: () -> Void

    @State private var startRequest: DemarrerRequest?
    @State private var showAdd: Bool = false
    /// Historique ouvert, avec son filtre de départ.
    @State private var shownSessions: SessionFilter?
    @State private var showStopConfirm: Bool = false
    /// Heure de fin demandée avant la confirmation, nil pour maintenant.
    @State private var stopDate: Date?
    @State private var skippedSlot: AccueilSlot?
    @State private var errorMessage: String?
    @State private var whySession: WorkSession?
    @State private var correctedSession: WorkSession?
    @State private var isVisible: Bool = false
    /// Ouvert : la ligne s'en va au retour, pas pendant (l'écran ouvert se refermerait).
    @State private var freshNews: [NewsItem] = News.fresh(stored: News.stored())
    /// Rétro ouverte en plein écran.
    @State private var shownRetro: Retro?
    /// Change après « Pas maintenant » pour relire les reports.
    @State private var postponeVersion: Int = 0

    /// La journée calculée, gardée tant que rien ne bouge : ouvrir une feuille ne relit pas deux ans d'heures.
    @State private var memo: Memo<AccueilKey, AccueilData> = Memo()

    private var calendar: Calendar { return Calendar.current }

    private var running: WorkSession? {
        return underway.first
    }

    var body: some View {
        routed(screen)
            .sheet(item: $startRequest) { (request: DemarrerRequest) in
                DemarrerSheet(request: request)
            }
            .sheet(isPresented: $showAdd) {
                SessionAjoutView()
            }
            .navigationDestination(item: $shownSessions) { (filter: SessionFilter) in
                SessionsView(filter: filter)
            }
            .confirmationDialog("Arrêter la session ?", isPresented: $showStopConfirm, titleVisibility: .visible) {
                Button("Arrêter") { stopNow(at: stopDate) }
                Button("Annuler", role: .cancel) { }
            }
            .confirmationDialog("Supprimer ce créneau ?", isPresented: skipDialog, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let slot = skippedSlot { removeShift(slot) }
                    skippedSlot = nil
                }
                Button("Annuler", role: .cancel) { skippedSlot = nil }
            }
    }

    private var skipDialog: Binding<Bool> {
        return Binding<Bool>(get: { return skippedSlot != nil },
                             set: { (shown: Bool) in if !shown { skippedSlot = nil } })
    }

    private var screen: some View {
        let active: Set<String> = Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) })
        return SetupReader { (setup: SetupSnapshot) in
            FactsReader { (facts: AppFacts) in
                TimelineView(.periodic(from: Date(), by: 30)) { timeline in
                    // Un passage peut dater d'avant le dernier tap : jamais une session dans le futur.
                    let now: Date = max(timeline.date, Date())
                    let key: AccueilKey = AccueilKey(facts: facts, active: active, openedRetros: openedRetros, hiddenRetros: hiddenRetros,
                                                     revision: DataRevision.shared.current,
                                                     slot: Int(now.timeIntervalSinceReferenceDate / 30))
                    page(data: memo(key) {
                        AccueilData(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active, openedRetros: RetroSeen.set(openedRetros),
                                    hiddenRetros: RetroSeen.set(hiddenRetros), now: now, calendar: calendar)
                    }, setup: setup)
                }
            }
        }
    }

    /// Feuilles de la carte Maintenant, rappels du quotidien, et ouverture d'une session demandée par une notification.
    private func routed<Screen: View>(_ screen: Screen) -> some View {
        screen
        .environment(\.pltBackdrop, AnyView(AccueilFete(now: Date(), calendar: calendar, isQuiet: isRough(Date()))))
        .background { QuotidienSync() }
        // Démarrer et arrêter se sentent sans regarder l'écran.
        .sensoryFeedback(trigger: running?.uid) { (_: UUID?, new: UUID?) -> SensoryFeedback? in
            return new == nil ? SensoryFeedback.success : SensoryFeedback.impact(weight: .medium)
        }
        .modifier(AccueilNowSheets(whySession: $whySession))
        .fullScreenCover(item: $shownRetro) { (retro: Retro) in RetroView(retro: retro) }
        .navigationDestination(item: $correctedSession) { (session: WorkSession) in
            SessionDetailView(session: session)
        }
        .onAppear {
            isVisible = true
            freshNews = News.fresh(stored: News.stored())
            openPendingCorrection()
        }
        .onDisappear { isVisible = false }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { openPendingCorrection() }
        }
        .onReceive(NotificationCenter.default.publisher(for: PendingCorrectionStore.changed)) { _ in
            openPendingCorrection()
        }
        .onReceive(NotificationCenter.default.publisher(for: .pltTodosSynced)) { _ in postponeVersion += 1 }
    }

    // MARK: Page

    private func page(data: AccueilData, setup: SetupSnapshot) -> some View {
        let live: WorkSession? = running
        let pause: BreakRecord? = modules.isActive("breaks") ? live.flatMap { BreakStore.shared.runningBreak(for: $0.uid) } : nil
        let isFirstDay: Bool = setup.isShown && data.facts.sessions.isEmpty
        let tone: PLTTone = pause == nil ? (live?.activity.tone ?? .neutral) : .neutral
        return PLTHeroScreen(title: "Accueil", isRoot: true, tone: tone) {
            AccueilBonjour(input: data.mots(isPaused: pause != nil, isRough: isRough(data.now), isFirstDay: isFirstDay)) { headerButtons }
            if isFirstDay {
                AccueilFirstDayHero(setup: setup, start: { openSheet(nil, data: data) })
            } else {
                if data.isRestDay && live == nil {
                    AccueilRestHero(data: data, isRough: isRough(data.now))
                } else {
                    AccueilDial(data: data, running: live, pause: pause, hidesMoney: hidesMoney, isRough: isRough(data.now))
                }
                buttons(data: data, live: live)
            }
        } content: {
            if let message = errorMessage {
                PLTBanner(kind: .error, title: message)
            }
            RecoveryCardsSection(now: data.now, calendar: calendar, running: live)
            if isFirstDay {
                SetupChecklistCard(setup: setup)
            }
            Group {
                if live == nil, let ticket = data.ticket, ticket.id.uuidString != tornTicket {
                    ShiftTicketCard(ticket: ticket, money: ticketMoney(ticket), session: SessionControls.find(ticket.id, in: context),
                                    onTear: { tornTicket = ticket.id.uuidString })
                        .id(ticket.id)
                }
                questions(data: data, setup: setup, isFirstDay: isFirstDay)
                // Un récap qui attend se voit ; déjà ouvert, il se range plus bas.
                if let offer = data.retro, !offer.isOpened { invite(offer, facts: data.facts) }
                if !isFirstDay { SmartStrip(spot: .home, saidModules: data.saidModules, offers: true) }
                if !isFirstDay, !data.facts.sessions.isEmpty, let first = freshNews.first { newsRow(first) }
            }
            PlannedWorkReviewSection()
            if !isFirstDay && data.hasUpcoming {
                AccueilDaysCard(data: data)
            }
            Group {
                if let offer = data.retro, offer.isOpened { invite(offer, facts: data.facts) }
                if data.week.quotaMinutes != nil || data.monthSeconds > 0 || data.nextWeek != nil {
                    weekCard(data)
                }
            }
            AccueilNextSection(data: data, isRunning: live != nil)
            if !isFirstDay {
                AccueilTodaySection(data: data, sessions: today(data), onShowAll: { shownSessions = .all })
            }
            Group {
                if let chiffre = data.chiffre { ChiffreDuJourCard(chiffre: chiffre) }
            }
        }
        // Du repos au cadran, puis au chrono : on voit ce qui change.
        .pltAnimation(.smooth(duration: 0.4), value: live?.uid)
    }

    private func ticketMoney(_ ticket: ShiftTicket) -> String? {
        return ticket.netCents.map { hidesMoney ? "••••" : "≈ \(settings.formatMoney(PayMath.units(fromCents: $0)))" }
    }

    private func newsRow(_ first: NewsItem) -> some View {
        NavigationLink { NewsView() } label: {
            PLTListGroup { PLTRow(symbol: "sparkles", title: "Quoi de neuf", subtitle: first.title, showsChevron: true, showsSeparator: false) }
        }
        .buttonStyle(.pltTap)
        .contextMenu {
            Button { News.markRead(); freshNews = [] } label: { Label("Masquer", systemImage: "eye.slash") }
        }
    }

    private func invite(_ offer: RetroOffer, facts: AppFacts) -> some View {
        return RetroInviteCard(offer: offer, onOpen: { open(offer.retro, facts: facts) },
                               onHide: { hiddenRetros = RetroSeen.adding(offer.retro.id, to: hiddenRetros) })
    }

    /// La même, avec le brut quand la Paie est active.
    private func open(_ retro: Retro, facts: AppFacts) {
        let now: Date = Date()
        if retro.kind == .job {
            let contract: ContractFact? = RetroJob.whole(facts, calendar: calendar).first(where: { RetroJob.interval($0, calendar: calendar) == retro.interval })
            shownRetro = contract.flatMap { RetroMoney.retro($0, facts: facts, settings: settings, modules: modules) } ?? retro
            openedRetros = RetroSeen.adding(retro.id, to: openedRetros)
            return
        }
        let gross: String? = RetroMoney.gross(facts, interval: retro.interval, settings: settings, isPayActive: modules.isActive("pay"),
                                              now: now, calendar: calendar)
        shownRetro = RetroRules.make(retro.kind, interval: retro.interval, facts: facts, gross: gross, now: now, calendar: calendar) ?? retro
        openedRetros = RetroSeen.adding(retro.id, to: openedRetros)
    }

    private var headerButtons: some View {
        HStack(spacing: Theme.Spacing.s) {
            Button {
                showAdd = true
            } label: {
                PLTHeroIcon(systemName: "plus")
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Ajouter")
            NavigationLink {
                PLTLazyScreen { ReglagesView() }
            } label: {
                PLTHeroIcon(systemName: "slider.horizontal.3")
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Réglages")
        }
    }

    @ViewBuilder
    private func buttons(data: AccueilData, live: WorkSession?) -> some View {
        if let session = live {
            SessionRunningButtons(session: session, overdueEnd: data.overdueEnd(start: session.startDate, activity: session.activity),
                                  onStop: { stop(at: $0) }, report: { errorMessage = $0 }) {
                NavigationLink {
                    SessionDetailView(session: session)
                } label: {
                    Label("Corriger", systemImage: "pencil")
                }
            }
        } else {
            AccueilIdleButtons(data: data, actions: AccueilIdleActions(
                start: { (activity: ActivityType, placeUID: UUID?, date: Date?) in start(activity: activity, placeUID: placeUID, at: date) },
                openSheet: { (slot: AccueilSlot?) in openSheet(slot, data: data) },
                skip: { (slot: AccueilSlot) in skip(slot) }))
        }
    }

    private func isRough(_ now: Date) -> Bool {
        return modules.isActive("rough_day") && calendar.isDate(Date(timeIntervalSince1970: roughDay), inSameDayAs: now)
    }

    private func today(_ data: AccueilData) -> [WorkSession] {
        return data.facts.sessions
            .filter { DaySummary.overlapsDay(start: $0.start, end: $0.end, day: data.now, now: data.now, calendar: calendar) }
            .compactMap { SessionControls.find($0.id, in: context) }
    }

    @ViewBuilder
    private func weekCard(_ data: AccueilData) -> some View {
        if data.week.quotaMinutes != nil && modules.isActive("contract_hours") {
            NavigationLink {
                ContratHeuresView()
            } label: {
                AccueilWeekCard(data: data, hidesMoney: hidesMoney)
            }
            .buttonStyle(.pltTap)
        } else {
            AccueilWeekCard(data: data, hidesMoney: hidesMoney)
        }
    }

    // MARK: Ce qui attend une réponse

    /// La question si le module est actif, puis une seule liste avec le reste (section 122).
    @ViewBuilder
    private func questions(data: AccueilData, setup: SetupSnapshot, isFirstDay: Bool) -> some View {
        let all: [NowCandidate] = data.candidates
        let asked: UUID? = modules.isActive("now_card") ? question(all, now: data.now) : nil
        let session: WorkSession? = asked.flatMap { (id: UUID) -> WorkSession? in SessionControls.find(id, in: context) }
        if let shown = session {
            AccueilQuestionCard(session: shown, base: settings.calculationBase, now: data.now,
                                report: { errorMessage = $0 },
                                onPostpone: { postpone(shown) },
                                onWhy: { whySession = shown })
        }
        let waiting: Int = DaySummary.waiting(candidates: all).filter { $0.id != asked }.count
        // La revue pose les mêmes questions : une seule des deux portes à la fois.
        let review: Date? = waiting == 0 && session == nil ? reviewWeek(data) : nil
        AccueilPendingList(setup: isFirstDay ? nil : setup,
                           waitingCount: waiting,
                           hasQuestion: session != nil,
                           reviewWeek: review,
                           placeCount: modules.isActive("place_discovery") ? geofence.discovery.suggestions(excluding: places).count : 0,
                           onShowWaiting: { shownSessions = .toConfirm },
                           onReviewPlaces: onReviewPlaces)
    }

    private func question(_ all: [NowCandidate], now: Date) -> UUID? {
        _ = postponeVersion
        return AccueilRules.question(candidates: all, postponed: NowPostponeStore().active(now: now))
    }

    /// Semaine à revoir : celle-ci ou la précédente. Nil si tout est clair.
    private func reviewWeek(_ data: AccueilData) -> Date? {
        let now: Date = data.now
        guard modules.isActive("weekly_review") else { return nil }
        let week: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let previous: Date = PlanningRules.shiftWeek(week, by: -1, calendar: calendar)
        let latest: SessionFact? = data.facts.sessions.last { (s: SessionFact) -> Bool in
            guard let end = s.end, end > previous else { return false }
            return !s.isConfirmed || s.hasDoubt || s.activity == .unknown
        }
        guard let end = latest?.end else { return nil }
        return end > week ? now : previous
    }

    // MARK: Actions

    private func start(activity: ActivityType, placeUID: UUID?, at date: Date?) {
        guard SessionControls.acceptsTap() else { return }
        let place: Place? = placeUID.flatMap { (id: UUID) -> Place? in places.first(where: { $0.uid == id }) }
        SessionControls.start(activity: activity, place: place, at: date ?? Date(), context: context, undo: undoCenter,
                              report: { errorMessage = $0 })
    }

    private func openSheet(_ slot: AccueilSlot?, data: AccueilData) {
        guard SessionControls.isSettled else { return }
        errorMessage = nil
        guard let slot = slot else {
            startRequest = DemarrerRequest(earliest: earliestStart(now: data.now))
            return
        }
        let earliest: Date = earliestStart(now: data.now)
        startRequest = DemarrerRequest(activity: slot.activity, placeUID: slot.placeID, start: max(slot.start, earliest), earliest: earliest)
    }

    /// Une session ne peut pas commencer avant la fin de la précédente, ni il y a plus de 12 h.
    private func earliestStart(now: Date) -> Date {
        // Au-delà de deux jours, la limite des 12 h suffit.
        let since: Date = now.addingTimeInterval(-2 * 86_400)
        let recent: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > since }))) ?? []
        let lastEnd: Date = recent.compactMap { $0.endDate }.max() ?? Date.distantPast
        return max(lastEnd, now.addingTimeInterval(-12 * 3600))
    }

    /// Arrêt immédiat quand il s'annule, sinon une confirmation.
    private func stop(at date: Date?) {
        guard SessionControls.acceptsTap() else { return }
        if undoCenter?.isEnabled == true {
            stopNow(at: date)
        } else {
            stopDate = date
            showStopConfirm = true
        }
    }

    private func stopNow(at date: Date?) {
        guard let session = running else { return }
        SessionControls.stop(session, at: date, context: context, undo: undoCenter, report: { errorMessage = $0 })
    }

    private func postpone(_ session: WorkSession) {
        NowPostponeStore().postpone(session.uid, now: Date())
        postponeVersion += 1
    }

    private func skip(_ slot: AccueilSlot) {
        guard SessionControls.acceptsTap() else { return }
        if undoCenter?.isEnabled == true {
            removeShift(slot)
        } else {
            skippedSlot = slot
        }
    }

    /// « Pas venu » : le créneau sort du planning.
    private func removeShift(_ slot: AccueilSlot) {
        let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
        guard let shift = all.first(where: { $0.uid == slot.shiftID }) else { return }
        let copy: PlannedShift = PlannedShift(start: shift.start, end: shift.end, activity: shift.activity, placeUID: shift.placeUID,
                                              employerUID: shift.employerUID, source: shift.sourceRaw, note: shift.note)
        copy.uid = shift.uid
        copy.createdAt = shift.createdAt
        let store: ModelContext = context
        store.delete(shift)
        store.saveOrReport()
        undoCenter?.register(message: "Créneau supprimé") {
            store.insert(copy)
            store.saveOrReport()
        }
    }

    /// « Corriger » dans une notification : ouvre la session dès que l'Accueil est affiché.
    private func openPendingCorrection() {
        let store: PendingCorrectionStore = PendingCorrectionStore()
        guard isVisible, let uid = store.sessionUID else { return }
        store.clear()
        guard let session = SessionControls.find(uid, in: context) else {
            errorMessage = "Cette session n'existe plus."
            return
        }
        errorMessage = nil
        correctedSession = session
    }
}

/// Configuration, sessions à confirmer, semaine à revoir, lieux détectés : une seule liste, ou rien.
private struct AccueilPendingList: View {
    let setup: SetupSnapshot?
    let waitingCount: Int
    /// Vrai si une question est déjà posée au-dessus : la ligne compte alors les autres.
    let hasQuestion: Bool
    let reviewWeek: Date?
    let placeCount: Int
    let onShowWaiting: () -> Void
    let onReviewPlaces: () -> Void

    var body: some View {
        let showsSetup: Bool = setup?.isShown == true
        let hasReview: Bool = reviewWeek != nil
        if showsSetup || waitingCount > 0 || hasReview || placeCount > 0 {
            PLTListGroup {
                if let known = setup {
                    SetupCard(setup: known, showsSeparator: waitingCount > 0 || hasReview || placeCount > 0)
                }
                if waitingCount > 0 {
                    PLTRow(symbol: "questionmark.circle", tone: .neutral, title: waitingTitle, showsChevron: true,
                           showsSeparator: hasReview || placeCount > 0, action: onShowWaiting)
                }
                if let week = reviewWeek {
                    NavigationLink {
                        WeeklyReviewView(week: week)
                    } label: {
                        PLTRow(symbol: "calendar.badge.checkmark", tone: .neutral, title: "Revue de la semaine", showsChevron: true,
                               showsSeparator: placeCount > 0)
                    }
                    .buttonStyle(.pltRow)
                }
                if placeCount > 0 {
                    PLTRow(symbol: "mappin.and.ellipse", tone: .neutral,
                           title: DonneesText.plural(placeCount, "lieu à ajouter", "lieux à ajouter"),
                           showsChevron: true, showsSeparator: false, action: onReviewPlaces)
                }
            }
        }
    }

    private var waitingTitle: String {
        if hasQuestion { return DonneesText.plural(waitingCount, "autre à confirmer", "autres à confirmer") }
        return DonneesText.plural(waitingCount, "session à confirmer", "sessions à confirmer")
    }
}
