import SwiftUI
import SwiftData

/// Borne d'une session en cours de correction.
private enum EditedBound: Int, Identifiable {
    case start
    case end

    var id: Int { return rawValue }
}

/// Écran `session` : détail et correction. Poussé dans une NavigationStack existante.
struct SessionDetailView: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var allSessions: [WorkSession]

    let session: WorkSession

    @State private var editedBound: EditedBound? = nil
    @State private var showDoute: Bool = false
    @State private var showDeleteDialog: Bool = false
    @State private var isDeleted: Bool = false
    @State private var duplicateMessage: String? = nil
    @State private var duplicateFailed: Bool = false

    var body: some View {
        if isDeleted {
            PLTScreen(title: "Session") {
                EmptyView()
            }
        } else {
            content
        }
    }

    private var content: some View {
        let now = Date()
        return PLTScreen(title: "Session") {
            headerCard(now: now)
            if session.hasUnresolvedDoubt {
                doubtBanner
            }
            confirmSection
            hoursSection(now: now)
            noteSection
            Group {
                SessionPausesSection(session: session)
                SessionNotesRow(session: session)
            }
            countingSection(now: now)
            actionsSection
        }
        .sheet(item: $editedBound) { (bound: EditedBound) in
            boundSheet(bound)
        }
        .sheet(isPresented: $showDoute) {
            DouteView(session: session)
        }
        .confirmationDialog("Supprimer cette session ?", isPresented: $showDeleteDialog, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deleteSession() }
            Button("Annuler", role: .cancel) { }
        } message: {
            Text(undoCenter?.isEnabled == true
                 ? "Elle sort de tes totaux."
                 : "Tu ne pourras pas la récupérer.")
        }
    }

    // MARK: Entête

    private func headerCard(now: Date) -> some View {
        let cal = session.calendar
        let seconds: Int
        if let end = session.endDate {
            seconds = SessionDurations.retained(base: settings.calculationBase, start: session.startDate, end: end,
                                                chosenStart: session.chosenStart, chosenEnd: session.chosenEnd,
                                                calendar: cal).seconds
        } else {
            seconds = session.exactSeconds(now: now)
        }
        let exact = session.exactSeconds(now: now)
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTChip(session.activity.title, kind: session.activity.chipKind)
                if SessionRules.needsConfirmation(session.listItem) {
                    PLTChip("À confirmer", kind: .doubt)
                }
            }
            Text(SessionDisplay.title(session))
                .font(.title2.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text(SessionRules.dayLabel(day: cal.startOfDay(for: session.startDate), now: now, calendar: cal))
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(Formatting.duration(seconds: seconds))
                .font(.largeTitle.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            Text(session.isOngoing
                 ? "En cours"
                 : "\(settings.calculationBase.title), exact \(DonneesText.glued(Formatting.duration(seconds: exact)))")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            SessionReliabilityBadge(session: session, others: allSessions)
        }
        .accessibilityElement(children: .combine)
    }

    private var doubtBanner: some View {
        PLTBanner(kind: .warning,
                  title: "Une heure est à choisir",
                  message: "L'heure exacte est comptée en attendant.",
                  actionTitle: "Choisir l'heure pleine",
                  action: { showDoute = true })
    }

    // MARK: Les heures

    private func hoursSection(now: Date) -> some View {
        let cal = session.calendar
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Heures")
            PLTListGroup {
                PLTRow(title: "Arrivée",
                       subtitle: exactText(session.startDate),
                       value: retainedText(exact: session.startDate, chosen: session.chosenStart),
                       showsChevron: true,
                       action: { editedBound = .start })
                    .accessibilityHint("Corriger l'arrivée")
                if let end = session.endDate {
                    PLTRow(title: "Départ",
                           subtitle: exactText(end),
                           value: retainedText(exact: end, chosen: session.chosenEnd),
                           showsChevron: true,
                           action: { editedBound = .end })
                        .accessibilityHint("Corriger le départ")
                } else {
                    PLTRow(title: "Départ", value: "En cours")
                }
                PLTPickerRow("Type", selection: activityBinding) {
                    ForEach(ActivityType.allCases) { (type: ActivityType) in
                        Text(type.title).tag(type)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
            }
        }
    }

    /// L'heure détectée et sa source, toujours gardées à côté de l'heure retenue.
    private func exactText(_ date: Date) -> String {
        return "Exact \(SessionRules.clockWithSeconds(date, calendar: session.calendar)), \(session.source.title)"
    }

    private func retainedText(exact: Date, chosen: Date?) -> String {
        let cal = session.calendar
        if let hour = SessionDurations.resolvedBound(exact: exact, chosen: chosen, calendar: cal) {
            return Formatting.clock(hour, calendar: cal)
        }
        return "À choisir"
    }

    // MARK: Détail des durées, replié

    private func countingSection(now: Date) -> some View {
        let cal = session.calendar
        let end = session.effectiveEnd(now: now)
        let normalized = SessionDurations.normalizedSeconds(start: session.startDate, end: end,
                                                            chosenStart: session.chosenStart, chosenEnd: session.chosenEnd,
                                                            calendar: cal)
        let exact = session.exactSeconds(now: now)
        return DisclosureGroup {
            PLTListGroup {
                PLTRow(title: "Heures pleines", value: normalized.map { Formatting.duration(seconds: $0) } ?? "À choisir")
                PLTRow(title: "Exact", value: SessionRules.durationWithSeconds(exact))
                PLTRow(title: "Base retenue", value: settings.calculationBase.title, showsSeparator: false)
            }
        } label: {
            Text("Détail des durées")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .frame(minHeight: 44)
        }
        .tint(palette.accent)
    }

    // MARK: Correction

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
            TextField("Note", text: noteBinding, axis: .vertical)
                .lineLimit(1...5)
                .font(.body)
                .padding(Theme.Spacing.m)
                .frame(minHeight: 44, alignment: .leading)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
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

    @ViewBuilder
    private var confirmSection: some View {
        if !session.isConfirmed {
            Button("Confirmer") {
                session.isConfirmed = true
                persist()
                // Section 11 : une confirmation compte comme une réponse concordante pour son contexte.
                HabitLearning.recordFeedback(for: session, store: HabitStore.shared)
            }
            .buttonStyle(.pltPrimary)
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let message = duplicateMessage {
                PLTBanner(kind: duplicateFailed ? .error : .info, title: message)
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

    private func duplicateToToday() {
        let failure: String? = SessionActions.duplicateToToday(session, all: allSessions, context: context, now: Date())
        if let failure = failure {
            duplicateFailed = true
            duplicateMessage = failure
        } else {
            duplicateFailed = false
            duplicateMessage = "Session dupliquée sur aujourd'hui, à confirmer."
        }
    }

    // MARK: Feuille de correction d'une borne

    private func boundSheet(_ bound: EditedBound) -> some View {
        let initial: Date = (bound == .start) ? session.startDate : (session.endDate ?? Date())
        let title: String = (bound == .start) ? "Heure d'arrivée" : "Heure de départ"
        return BoundEditSheet(title: title,
                              initial: initial,
                              timeZone: session.timeZone,
                              validate: { (date: Date) -> [SessionValidationError] in
                                  return validateBound(bound, date)
                              },
                              onSave: { (date: Date) in
                                  applyBound(bound, date)
                              })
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

    private func validateBound(_ bound: EditedBound, _ date: Date) -> [SessionValidationError] {
        let now = Date()
        let newStart: Date = (bound == .start) ? date : session.startDate
        let newEnd: Date = (bound == .end) ? date : (session.endDate ?? now)
        return SessionRules.validate(start: newStart, end: newEnd, now: now, others: otherIntervals(now: now))
    }

    /// Corrige une borne exacte. Le choix de la zone de doute de cette borne est effacé s'il change (il ne vaut plus rien).
    /// Aucun arrondi n'est jamais écrit dans startDate ou endDate.
    private func applyBound(_ bound: EditedBound, _ date: Date) {
        switch bound {
        case .start:
            if date != session.startDate {
                session.startDate = date
                session.chosenStart = nil
            }
        case .end:
            if date != session.endDate {
                session.endDate = date
                session.chosenEnd = nil
            }
        }
        persist()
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
}

/// Feuille avec un sélecteur de date et d'heure et les erreurs de validation en ligne.
private struct BoundEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let timeZone: TimeZone
    let validate: (Date) -> [SessionValidationError]
    let onSave: (Date) -> Void
    @State private var value: Date

    init(title: String,
         initial: Date,
         timeZone: TimeZone,
         validate: @escaping (Date) -> [SessionValidationError],
         onSave: @escaping (Date) -> Void) {
        self.title = title
        self.timeZone = timeZone
        self.validate = validate
        self.onSave = onSave
        _value = State(initialValue: initial)
    }

    var body: some View {
        let errors = validate(value)
        return NavigationStack {
            PLTScreen(title: title) {
                if !errors.isEmpty {
                    PLTBanner(kind: .error,
                              title: "Je peux pas enregistrer ça",
                              message: errors.map { (e: SessionValidationError) -> String in e.message }.joined(separator: " "))
                }
                DatePicker(title, selection: $value, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .environment(\.timeZone, timeZone)
                    .accessibilityLabel(title)
                Button("Enregistrer") {
                    onSave(value)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(!errors.isEmpty)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
    }
}
