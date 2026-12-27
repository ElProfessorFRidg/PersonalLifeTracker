import SwiftUI
import SwiftData

extension WorkSession {
    /// Données de liste pour SessionRules (logique pure). Tant qu'elle tourne, une session n'a pas d'heure à choisir.
    var listItem: SessionListItem {
        return SessionListItem(id: uid, start: startDate, end: endDate, activity: activity,
                               isConfirmed: isConfirmed, hasUnresolvedDoubt: endDate != nil && hasUnresolvedDoubt)
    }

    /// Pour « Tout confirmer » (logique pure).
    var pending: PendingSession {
        return PendingSession(id: uid, start: startDate, end: endDate, chosenStart: chosenStart, chosenEnd: chosenEnd,
                              unpaid: UnpaidBreaks.intervals(for: uid), calendar: calendar)
    }
}

/// Textes d'affichage partagés par les écrans Sessions.
enum SessionDisplay {
    /// Durée dans la base retenue. Une session en cours donne "En cours".
    static func durationText(_ session: WorkSession, base: CalculationBase, now: Date) -> String {
        if session.isOngoing { return "En cours" }
        return Formatting.duration(seconds: SessionDurations.shown(session.worked(base: base, now: now).seconds, exact: session.exactSeconds(now: now), activity: session.activity))
    }

    /// "08:05 à 12:02" ou "depuis 17:56".
    static func rangeText(_ session: WorkSession) -> String {
        let cal = session.calendar
        let start = Formatting.clock(session.startDate, calendar: cal)
        if let end = session.endDate {
            return "\(start) à \(Formatting.clock(end, calendar: cal))"
        }
        return "depuis \(start)"
    }

    static func title(_ session: WorkSession) -> String {
        if let place = session.place { return place.name }
        return session.activity.title
    }
}

/// Saisie à la main : vide, ou la copie d'une session.
struct SessionAddRequest: Identifiable {
    let id: UUID = UUID()
    var copied: WorkSession? = nil
}

private struct SessionsKey: Equatable {
    let facts: AppFacts
    let filter: SessionFilter
    let month: Date?
}

/// Ce que montre l'écran, calculé une fois par changement.
private struct SessionsPage {
    let waiting: [SessionListItem]
    let count: Int
    let groups: [SessionDayGroup]
    let months: [SessionMonth]
    /// Heures finies du mois choisi, hors courses.
    let seconds: Int
}

/// Écran `sessions` : historique groupé par jour. Poussé dans une NavigationStack existante.
struct SessionsView: View {
    /// Jours affichés d'abord : tout l'historique d'un coup ralentirait l'ouverture.
    private static let pageDays: Int = 30

    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    @State private var filter: SessionFilter
    /// Nil : tous les mois.
    @State private var month: Date? = nil
    @State private var memo: Memo<SessionsKey, SessionsPage> = Memo()
    @State private var shownDays: Int = SessionsView.pageDays
    @State private var addRequest: SessionAddRequest? = nil
    @State private var pendingDelete: WorkSession? = nil
    @State private var showDeleteDialog: Bool = false
    @State private var showConfirmAll: Bool = false
    @State private var errorMessage: String? = nil

    init(filter: SessionFilter = .all) {
        _filter = State(initialValue: filter)
    }

    private func makePage(_ facts: AppFacts) -> SessionsPage {
        let calendar: Calendar = Calendar.current
        let items: [SessionListItem] = facts.sessions.reversed().map { (s: SessionFact) -> SessionListItem in s.listItem }
        let typed: [SessionListItem] = SessionRules.filter(items, by: filter)
        let months: [SessionMonth] = SessionRules.months(typed, calendar: calendar)
        let interval: DateInterval? = months.first(where: { $0.interval.start == month })?.interval
        let visible: [SessionListItem] = month == nil ? typed : typed.filter { (i: SessionListItem) -> Bool in
            interval.map { i.start >= $0.start && i.start < $0.end } ?? false
        }
        let shown: Set<UUID> = month == nil ? [] : Set(visible.map { $0.id })
        let counted: [SessionFact] = facts.sessions.filter { (s: SessionFact) -> Bool in
            shown.contains(s.id) && !s.isRunning && (s.activity != .shopping || filter == .shopping)
        }
        return SessionsPage(waiting: items.filter { SessionRules.needsConfirmation($0) }, count: visible.count,
                            groups: filter == .toConfirm ? [] : SessionRules.groupByDay(visible, calendar: calendar), months: months,
                            seconds: counted.reduce(0) { (sum: Int, s: SessionFact) -> Int in
                                sum + s.countedSeconds(base: settings.calculationBase, now: s.start, calendar: calendar)
                            })
    }

    /// Celles d'une même liste, lues ensemble.
    private func models(_ items: [SessionListItem]) -> [WorkSession] {
        guard let first = items.map({ $0.start }).min(), let last = items.map({ $0.start }).max() else { return [] }
        let query: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(
            predicate: #Predicate<WorkSession> { $0.startDate >= first && $0.startDate <= last }, sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        let wanted: Set<UUID> = Set(items.map { $0.id })
        return ((try? context.fetch(query)) ?? []).filter { wanted.contains($0.uid) }
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in screen(facts) }
    }

    private func screen(_ facts: AppFacts) -> some View {
        Group {
            if facts.sessions.isEmpty {
                PLTScreen(title: "Sessions") {
                    PLTEmptyState(symbol: "clock", title: "Aucune session",
                                  actionTitle: "Ajouter une session", action: { addRequest = SessionAddRequest() })
                }
            } else {
                let shown: SessionsPage = memo(SessionsKey(facts: facts, filter: filter, month: month)) { makePage(facts) }
                let toConfirm: [WorkSession] = filter == .toConfirm ? models(shown.waiting) : []
                PLTHeroScreen(title: "Sessions", tone: heroTone) {
                    HStack(alignment: .center, spacing: Theme.Spacing.s) {
                        figure(shown)
                        Spacer(minLength: Theme.Spacing.s)
                        if filter != .toConfirm && (shown.months.count > 1 || month != nil) { monthMenu(shown.months) }
                    }
                    .pltPeriodSwipe(canGoBack: step(-1, shown.months) != nil, canGoForward: step(1, shown.months) != nil) { (way: Int) in
                        if let next = step(way, shown.months) { month = next }
                    }
                    heroButtons(toConfirm, count: shown.waiting.count, facts: facts)
                } content: {
                    if let message = errorMessage {
                        PLTBanner(kind: .error, title: message)
                    }
                    if filter == .toConfirm {
                        confirmList(toConfirm)
                    } else {
                        typeFilter
                        listContent(shown, facts: facts)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    addRequest = SessionAddRequest()
                } label: {
                    Image(systemName: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Ajouter une session")
            }
        }
        .sheet(item: $addRequest) { (request: SessionAddRequest) in
            SessionAjoutView(copying: request.copied)
        }
        .confirmationDialog("Supprimer cette session ?", isPresented: $showDeleteDialog, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let target = pendingDelete { delete(target) }
                pendingDelete = nil
            }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        } message: {
            Text(undoCenter?.isEnabled == true
                 ? "Elle sort de tes totaux."
                 : "Tu ne pourras pas la récupérer.")
        }
        .confirmationDialog("Tout confirmer ?", isPresented: $showConfirmAll, titleVisibility: .visible) {
            let all: [SessionConfirmBatch] = showConfirmAll ? batches(facts) : []
            ForEach(all) { (batch: SessionConfirmBatch) in
                Button(batch.title) { confirmAll(batch, isReal: all.count > 1, facts: facts) }
            }
            Button("Annuler", role: .cancel) { }
        }
    }

    // MARK: Actions

    private func delete(_ session: WorkSession) {
        errorMessage = nil
        SessionControls.delete(session, context: context, undo: undoCenter)
    }

    private func answer(_ choice: SessionChoice, for session: WorkSession, isReal: Bool) {
        SessionControls.answer(choice, isRealChoice: isReal, for: session, base: settings.calculationBase, context: context,
                               undo: undoCenter, report: { errorMessage = $0 })
    }

    // MARK: Tout confirmer

    private func waiting(_ facts: AppFacts) -> [SessionListItem] {
        return facts.sessions.map { $0.listItem }.filter { SessionRules.needsConfirmation($0) }
    }

    /// Une session sans type attend un choix : elle reste dans la liste.
    private func batches(_ facts: AppFacts) -> [SessionConfirmBatch] {
        return SessionConfirmRules.batches(models(waiting(facts).filter { $0.activity != .unknown }).map { (s: WorkSession) -> PendingSession in s.pending }, base: settings.calculationBase)
    }

    /// Une seule façon de compter, et « Annuler » disponible : un toucher suffit.
    private func askConfirmAll(_ facts: AppFacts) {
        guard SessionControls.isSettled else { return }
        let all: [SessionConfirmBatch] = batches(facts)
        if all.count == 1, let only = all.first, undoCenter?.isEnabled == true {
            confirmAll(only, isReal: false, facts: facts)
        } else {
            showConfirmAll = true
        }
    }

    private func confirmAll(_ batch: SessionConfirmBatch, isReal: Bool, facts: AppFacts) {
        let all: [WorkSession] = models(waiting(facts))
        SessionControls.confirmAll(batch, sessions: all, isRealChoice: isReal, context: context, undo: undoCenter, report: { errorMessage = $0 })
        if errorMessage == nil && !all.contains(where: { SessionRules.needsConfirmation($0.listItem) }) { filter = .all }
    }

    @ViewBuilder
    private func heroButtons(_ toConfirm: [WorkSession], count: Int, facts: AppFacts) -> some View {
        if filter == .toConfirm {
            SessionButtonPair {
                if toConfirm.filter({ $0.activity != .unknown }).count > 1 {
                    Button("Tout confirmer") { askConfirmAll(facts) }
                        .buttonStyle(PLTHeroButtonStyle(tone: heroTone, isPrimary: true))
                }
                Button("Tout afficher") { filter = .all }
                    .buttonStyle(PLTHeroButtonStyle(tone: heroTone))
            }
        } else if count > 0 {
            Button("À confirmer (\(count))") { filter = .toConfirm }
                .buttonStyle(PLTHeroButtonStyle(tone: heroTone, isPrimary: true))
        }
    }

    /// Chaque session avec ses réponses : un toucher la confirme, sans ouvrir son détail.
    @ViewBuilder
    private func confirmList(_ toConfirm: [WorkSession]) -> some View {
        if toConfirm.isEmpty {
            PLTEmptyState(symbol: "checkmark.circle", title: "Rien à confirmer",
                          actionTitle: "Tout afficher", action: { filter = .all })
        } else {
            let now: Date = Date()
            LazyVStack(spacing: Theme.Spacing.m) {
                ForEach(toConfirm, id: \.uid) { (session: WorkSession) in
                    SessionConfirmCard(session: session, base: settings.calculationBase, now: now, report: { errorMessage = $0 })
                        .contextMenu { rowMenu(session) }
                }
            }
        }
    }

    // MARK: Filtres

    private static let segmentFilters: [SessionFilter] = [.all, .work, .education, .shopping]

    /// Un mois se lit en heures, tout l'historique en sessions.
    @ViewBuilder
    private func figure(_ shown: SessionsPage) -> some View {
        if let month = month {
            PLTHeroFigure(Formatting.duration(seconds: shown.seconds), suffix: "en \(monthName(month))")
        } else {
            PLTHeroFigure("\(shown.count)", suffix: shown.count > 1 ? "sessions" : "session")
        }
    }

    /// Sans mois choisi, glisser vers le passé commence par le plus récent.
    private func step(_ way: Int, _ months: [SessionMonth]) -> Date? {
        guard let month = month else { return way < 0 ? months.first?.interval.start : nil }
        return SessionRules.month(way, from: month, in: months)
    }

    private func monthName(_ start: Date) -> String {
        let calendar: Calendar = Calendar.current
        let isThisYear: Bool = calendar.isDate(start, equalTo: Date(), toGranularity: .year)
        return Formatting.formatter(isThisYear ? "LLLL" : "LLLL yyyy", calendar: calendar).string(from: start)
    }

    private func monthMenu(_ months: [SessionMonth]) -> some View {
        Menu {
            Picker("Mois", selection: $month) {
                Text("Tous les mois").tag(Date?.none)
                ForEach(months, id: \.interval.start) { (m: SessionMonth) in
                    Text("\(DonneesText.capitalized(monthName(m.interval.start))), \(m.count)").tag(Date?.some(m.interval.start))
                }
            }
        } label: {
            PLTHeroIcon(systemName: "calendar")
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel("Choisir un mois")
        .accessibilityValue(month.map { monthName($0) } ?? "Tous les mois")
        .onChange(of: month) { shownDays = SessionsView.pageDays }
    }

    /// Le haut de l'écran prend la couleur du type filtré.
    private var heroTone: PLTTone {
        switch filter {
        case .work: return .work
        case .education: return .study
        case .shopping: return .errand
        case .all, .toConfirm: return .neutral
        }
    }

    private var typeFilter: some View {
        Picker("Filtrer par type", selection: $filter) {
            ForEach(SessionsView.segmentFilters) { (f: SessionFilter) in
                Text(f.title).tag(f)
            }
        }
        .pickerStyle(.segmented)
        .frame(minHeight: 44)
        .onChange(of: filter) { shownDays = SessionsView.pageDays }
    }

    // MARK: Liste

    @ViewBuilder
    private func listContent(_ shown: SessionsPage, facts: AppFacts) -> some View {
        if shown.count == 0 {
            PLTEmptyState(symbol: "line.3.horizontal.decrease.circle", title: "Rien dans ce filtre", actionTitle: "Tout afficher", action: {
                filter = .all
                month = nil
            })
        } else {
            let calendar: Calendar = Calendar.current
            let now: Date = Date()
            let groups: [SessionDayGroup] = shown.groups
            // Seuls les jours à l'écran se construisent.
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(Array(groups.prefix(shownDays)), id: \.day) { (group: SessionDayGroup) in
                    dayGroup(group, now: now, calendar: calendar)
                }
            }
            if groups.count > shownDays {
                Button("Afficher plus") { shownDays += SessionsView.pageDays }
                    .buttonStyle(.pltSecondary)
            }
        }
    }

    private func dayGroup(_ group: SessionDayGroup, now: Date, calendar: Calendar) -> some View {
        let lookup: [UUID: WorkSession] = Dictionary(models(group.items).map { ($0.uid, $0) }, uniquingKeysWith: { (first: WorkSession, _: WorkSession) -> WorkSession in first })
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: SessionRules.dayLabel(day: group.day, now: now, calendar: calendar), value: dayTotal(group, lookup: lookup, now: now))
            PLTListGroup {
                ForEach(group.items, id: \.id) { (entry: SessionListItem) in
                    if let session = lookup[entry.id] {
                        NavigationLink {
                            SessionDetailView(session: session)
                        } label: {
                            SessionRowView(session: session, base: settings.calculationBase, now: now,
                                           showsSeparator: entry.id != group.items.last?.id)
                        }
                        .buttonStyle(.pltTap)
                        .contextMenu { rowMenu(session) }
                        .pltSwipeActions(rowActions(session))
                    }
                }
            }
        }
    }

    /// Coupure dans la journée : le total du jour. Rien si taf et cours se mélangent.
    private func dayTotal(_ group: SessionDayGroup, lookup: [UUID: WorkSession], now: Date) -> String? {
        let done: [WorkSession] = group.items.compactMap { lookup[$0.id] }.filter { !$0.isOngoing && $0.activity != .shopping }
        guard done.count > 1, Set(done.map { $0.activity }).count == 1 else { return nil }
        return Formatting.duration(seconds: done.reduce(0) { (sum: Int, s: WorkSession) -> Int in sum + s.worked(base: settings.calculationBase, now: now).seconds })
    }

    private func rowActions(_ session: WorkSession) -> [PLTSwipeAction] {
        var list: [PLTSwipeAction] = []
        if session.endDate != nil {
            list.append(PLTSwipeAction(title: "Dupliquer", symbol: "plus.square.on.square") { addRequest = SessionAddRequest(copied: session) })
        }
        list.append(PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { askDelete(session) })
        return list
    }

    /// Sans question quand « Annuler » peut tout remettre.
    private func askDelete(_ session: WorkSession) {
        if undoCenter?.isEnabled == true { return delete(session) }
        pendingDelete = session
        showDeleteDialog = true
    }

    @ViewBuilder
    private func rowMenu(_ session: WorkSession) -> some View {
        if SessionRules.needsConfirmation(session.listItem) && session.activity != .unknown {
            confirmMenu(session)
        }
        if session.endDate != nil {
            Button {
                addRequest = SessionAddRequest(copied: session)
            } label: {
                Label("Dupliquer", systemImage: "plus.square.on.square")
            }
        }
        Button(role: .destructive) {
            pendingDelete = session
            showDeleteDialog = true
        } label: {
            Label("Supprimer", systemImage: "trash")
        }
    }

    @ViewBuilder
    private func confirmMenu(_ session: WorkSession) -> some View {
        let choices: [SessionChoice] = session.answerChoices(base: settings.calculationBase)
        if choices.isEmpty {
            Button {
                SessionControls.confirm(session, context: context, undo: undoCenter, report: { errorMessage = $0 })
            } label: {
                Label("Confirmer", systemImage: "checkmark.circle")
            }
        }
        ForEach(choices) { (choice: SessionChoice) in
            Button {
                answer(choice, for: session, isReal: choices.count > 1)
            } label: {
                Label(choices.count > 1 ? "\(choice.answer.title), \(choice.durationText)" : "Confirmer \(choice.durationText)",
                      systemImage: "checkmark.circle")
            }
        }
    }
}

/// Une session à confirmer : on touche le haut pour la corriger, une réponse pour la confirmer.
struct SessionConfirmCard: View {
    @Environment(\.palette) private var palette
    let session: WorkSession
    let base: CalculationBase
    let now: Date
    let report: (String?) -> Void

    @ViewBuilder
    var body: some View {
        if !session.isDeleted && session.modelContext != nil { card }
    }

    private var card: some View {
        PLTCard {
            NavigationLink {
                SessionDetailView(session: session)
            } label: {
                heading
            }
            .buttonStyle(.pltTap)
            .accessibilityHint("Corriger la session")
            SessionAnswerButtons(session: session, base: base, report: report)
        }
    }

    private var heading: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: session.activity.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(session.activity.tone.color(palette))
                .frame(width: 36, height: 36)
                .background(palette.fill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(SessionDisplay.title(session))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("\(AccueilRules.dayName(session.startDate, now: now, calendar: session.calendar)), \(SessionDisplay.rangeText(session))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: Theme.Spacing.s)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.textTertiary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Une ligne de l'historique : lieu, horaires, type, "À confirmer" et durée.
private struct SessionRowView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let session: WorkSession
    let base: CalculationBase
    let now: Date
    let showsSeparator: Bool

    var body: some View {
        let needs = SessionRules.needsConfirmation(session.listItem)
        let duration = SessionDisplay.durationText(session, base: base, now: now)
        let total = Text(DonneesText.glued(session.isOngoing ? Formatting.duration(minutes: max(0, Int(now.timeIntervalSince(session.startDate)) / 60)) : duration))
            .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
            .fixedSize()
            .foregroundStyle(palette.textPrimary)
        return HStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Image(systemName: session.activity.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(session.activity.tone.color(palette))
                .frame(width: 36, height: 36)
                .background(palette.fill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(SessionDisplay.title(session))
                    .font(.body)
                    .foregroundStyle(palette.textPrimary)
                Text(subtitleText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                if session.isOngoing {
                    PLTChip("En cours", kind: session.activity.chipKind)
                        .fixedSize()
                        .padding(.top, Theme.Spacing.xxs)
                } else if needs {
                    PLTChip("À confirmer", kind: .doubt)
                        .fixedSize()
                        .padding(.top, Theme.Spacing.xxs)
                }
                if typeSize.isAccessibilitySize { total }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize { total }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText(needs: needs, duration: duration))
    }

    /// "17:56 à 20:38" ou "12:20 à 12:45, pas compté".
    private var subtitleText: String {
        let range: String = SessionDisplay.rangeText(session)
        return session.activity == .shopping ? range + ", pas compté" : range
    }

    private func accessibilityText(needs: Bool, duration: String) -> String {
        var text = "\(session.activity.title), \(SessionDisplay.title(session)), \(SessionDisplay.rangeText(session)), \(duration)"
        if needs { text += ", à confirmer" }
        return text
    }
}
