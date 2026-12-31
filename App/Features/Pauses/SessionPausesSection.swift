import SwiftUI

/// Section "Pauses" du détail d'une session : démarrer ou finir une pause, ajouter à la main, durée nette.
/// N'affiche rien si le module breaks n'est pas actif. Ne change pas le calcul des durées de session.
struct SessionPausesSection: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var appSettings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    let session: WorkSession
    let title: String

    private let store: BreakStore = BreakStore.shared
    private let settings: BreakSettingsStore = BreakSettingsStore.shared

    @State private var showAdd: Bool = false
    @State private var edited: BreakRecord? = nil
    @State private var pendingDelete: BreakRecord? = nil
    @State private var errorMessage: String? = nil

    init(session: WorkSession, title: String = "Pauses") {
        self.session = session
        self.title = title
    }

    var body: some View {
        Group {
            // Une pause vue par la détection compte même sans le module : elle doit pouvoir se corriger.
            if modules.isActive("breaks") || !store.breaks(for: session.uid).isEmpty {
                content
            }
        }
    }

    private var content: some View {
        let now: Date = Date()
        let cal: Calendar = session.calendar
        let records: [BreakRecord] = store.breaks(for: session.uid)
        let intervals: [BreakInterval] = records.map { (r: BreakRecord) -> BreakInterval in return r.interval }
        let total: Int = BreaksRules.breakSeconds(breaks: intervals, sessionStart: session.startDate,
                                                  sessionEnd: session.endDate, now: now)
        let net: Int = session.worked(base: appSettings.calculationBase, now: now).seconds
        let running: BreakRecord? = session.endDate == nil ? store.runningBreak(for: session.uid) : nil
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: title)
            if let message = errorMessage {
                PLTBanner(kind: .error, title: message)
            }
            PLTListGroup {
                ForEach(records) { (record: BreakRecord) in
                    DOMenuRow(title: rangeText(record, calendar: cal), subtitle: record.isManual ? "Ajoutée à la main" : nil,
                              value: Formatting.duration(seconds: BreaksRules.breakSeconds(breaks: [record.interval],
                                                                                            sessionStart: session.startDate,
                                                                                            sessionEnd: session.endDate, now: now))) {
                        Button("Modifier") { edited = record }
                        Button("Supprimer", role: .destructive) { askDelete(record) }
                    }
                }
                if let current = running {
                    PLTRow(symbol: "stop.circle",
                           tone: .accent,
                           title: "Finir la pause",
                           subtitle: "Commencée à \(Formatting.clock(current.start, calendar: cal))",
                           action: { stopBreak() })
                } else if session.endDate == nil {
                    PLTRow(symbol: "pause.circle",
                           tone: .accent,
                           title: "Démarrer une pause",
                           action: { startBreak() })
                }
                PLTRow(symbol: "plus",
                       tone: .accent,
                       title: "Ajouter à la main",
                       showsSeparator: !records.isEmpty,
                       action: { showAdd = true })
                if !records.isEmpty {
                    PLTRow(title: "Temps net",
                           subtitle: settings.isPaid
                               ? "\(Formatting.duration(seconds: total)) de pause payée"
                               : "\(Formatting.duration(seconds: total)) de pause déduite",
                           value: Formatting.duration(seconds: net),
                           showsSeparator: false)
                }
            }
            if settings.mode != .none {
                BreakLegalMention()
            }
        }
        .sheet(isPresented: $showAdd) {
            BreakAddSheet(session: session) { (start: Date, end: Date?) in
                if let end = end { addManual(start: start, end: end) }
            }
        }
        .sheet(item: $edited) { (record: BreakRecord) in
            BreakAddSheet(session: session, record: record) { (start: Date, end: Date?) in
                change(record, start: start, end: end)
            }
        }
        .confirmationDialog("Supprimer cette pause ?", isPresented: Binding<Bool>(
            get: { return pendingDelete != nil },
            set: { (shown: Bool) in if !shown { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deletePending() }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        }
    }

    // MARK: Calculs d'affichage

    private func rangeText(_ record: BreakRecord, calendar: Calendar) -> String {
        let start: String = Formatting.clock(record.start, calendar: calendar)
        if let end = record.end {
            return "\(start) à \(Formatting.clock(end, calendar: calendar))"
        }
        return "Depuis \(start)"
    }

    // MARK: Actions

    private func startBreak() {
        guard SessionControls.acceptsTap() else { return }
        errorMessage = SessionBreaks.start(session, undo: undoCenter)
    }

    private func stopBreak() {
        guard SessionControls.acceptsTap() else { return }
        errorMessage = SessionBreaks.stop(session, undo: undoCenter)
    }

    private func addManual(start: Date, end: Date) {
        let center: UndoCenter? = undoCenter
        let breaks: BreakStore = store
        do {
            let created: BreakRecord = try breaks.addManual(sessionUID: session.uid, start: start, end: end)
            errorMessage = nil
            let createdID: UUID = created.id
            center?.register(message: "Pause ajoutée") {
                _ = breaks.delete(id: createdID)
                SessionBreaks.didChange()
            }
        } catch {
            errorMessage = "Cette pause n'est pas valide."
        }
        SessionBreaks.didChange()
    }

    /// `end` nil : la pause tourne encore, seul son début change.
    private func change(_ record: BreakRecord, start: Date, end: Date?) {
        let breaks: BreakStore = store
        // Terminée ou supprimée pendant que la feuille était ouverte.
        guard let current = breaks.breaks(for: session.uid).first(where: { $0.id == record.id }) else { return }
        var next: BreakRecord = current
        next.start = start
        next.end = end ?? current.end
        if next == current { return }
        errorMessage = nil
        breaks.restore(next)
        undoCenter?.register(message: "Pause modifiée") {
            guard breaks.records.contains(where: { $0.id == current.id }) else { return }
            breaks.restore(current)
            SessionBreaks.didChange()
        }
        SessionBreaks.didChange()
    }

    /// Suppression directe quand elle s'annule, sinon une confirmation.
    private func askDelete(_ record: BreakRecord) {
        pendingDelete = record
        if undoCenter?.isEnabled == true { deletePending() }
    }

    private func deletePending() {
        guard let record = pendingDelete else { return }
        pendingDelete = nil
        let center: UndoCenter? = undoCenter
        let breaks: BreakStore = store
        if let removed = breaks.delete(id: record.id) {
            center?.register(message: "Pause supprimée") {
                breaks.restore(removed)
                SessionBreaks.didChange()
            }
        }
        SessionBreaks.didChange()
    }
}

/// Feuille d'ajout ou de correction d'une pause, dans les bornes de la session.
struct BreakAddSheet: View {
    @Environment(\.dismiss) private var dismiss

    private static let lengths: [Int] = [15, 20, 30, 45, 60]

    let session: WorkSession
    /// Pause corrigée, nil pour une nouvelle.
    let record: BreakRecord?
    /// Fin nil : la pause tourne encore.
    let onSave: (Date, Date?) -> Void
    /// Heure d'ouverture : une session en cours s'arrête là pour la saisie.
    private let opened: Date

    @State private var start: Date
    @State private var end: Date
    @State private var errorText: String? = nil

    init(session: WorkSession, record: BreakRecord? = nil, onSave: @escaping (Date, Date?) -> Void) {
        self.session = session
        self.record = record
        self.onSave = onSave
        let now: Date = Date()
        opened = now
        let limit: Date = max(session.startDate, session.endDate ?? now)
        let proposed: DateInterval = BreaksRules.suggestedBreak(sessionStart: session.startDate, sessionEnd: session.endDate, now: now)
        let known: Date = record?.start ?? proposed.start
        _start = State(initialValue: min(max(known, session.startDate), limit))
        _end = State(initialValue: min(max(record?.end ?? (record == nil ? proposed.end : now), session.startDate), limit))
    }

    private var upper: Date { return max(session.startDate, session.endDate ?? opened) }
    private var isRunning: Bool { return record != nil && record?.end == nil && session.endDate == nil }

    var body: some View {
        NavigationStack {
            PLTScreen(title: record == nil ? "Ajouter une pause" : "Modifier la pause") {
                if let text = errorText {
                    PLTBanner(kind: .error, title: text)
                }
                if !isRunning { lengthPills }
                PLTCard {
                    DatePicker("Début", selection: startBinding, in: session.startDate...upper,
                               displayedComponents: [.date, .hourAndMinute])
                        .frame(minHeight: 44)
                    if !isRunning {
                        DatePicker("Fin", selection: $end, in: session.startDate...upper,
                                   displayedComponents: [.date, .hourAndMinute])
                            .frame(minHeight: 44)
                    }
                }
                Button("Enregistrer") { save() }
                    .buttonStyle(.pltPrimary)
            }
            .environment(\.timeZone, session.timeZone)
            .environment(\.locale, Locale(identifier: "fr_FR"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var lengthPills: some View {
        DOFlowLayout {
            ForEach(BreakAddSheet.lengths, id: \.self) { (minutes: Int) in
                DOPill(title: Formatting.duration(minutes: minutes), isOn: Int(end.timeIntervalSince(start)) / 60 == minutes) {
                    setLength(minutes)
                }
            }
        }
    }

    /// Changer le début garde la durée de la pause.
    private var startBinding: Binding<Date> {
        return Binding<Date>(get: { return start }, set: { (date: Date) in
            let length: TimeInterval = max(0, end.timeIntervalSince(start))
            start = date
            if !isRunning { end = min(date.addingTimeInterval(length), upper) }
        })
    }

    /// Une durée qui dépasse la session avance le début, jamais la fin.
    private func setLength(_ minutes: Int) {
        let length: TimeInterval = TimeInterval(minutes * 60)
        end = min(start.addingTimeInterval(length), upper)
        start = max(end.addingTimeInterval(-length), session.startDate)
    }

    private func save() {
        if !isRunning, !BreaksRules.isValidManualBreak(start: start, end: end, sessionStart: session.startDate,
                                                       sessionEnd: session.endDate, now: Date()) {
            errorText = "La pause doit finir après son début et rester dans la session."
            return
        }
        onSave(start, isRunning ? nil : end)
        dismiss()
    }
}
