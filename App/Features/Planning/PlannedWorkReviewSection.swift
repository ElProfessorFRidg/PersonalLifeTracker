import SwiftUI
import SwiftData

struct PlannedWorkReviewSection: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var shifts: [PlannedShift]
    @Query private var sessions: [WorkSession]
    @Query private var leaves: [LeaveEntry]
    @Query private var places: [Place]
    @AppStorage(PlannedWorkDismissals.key) private var dismissedData = Data()
    @State private var editing: Suggestion?
    @State private var answering: Suggestion?

    enum Span {
        /// Sur l'Accueil : la plus récente question des 7 derniers jours, une à la fois.
        case latest
        /// Toutes celles des 7 derniers jours.
        case recent
        case week(Date)
    }

    private let span: Span
    /// Montré quand aucun créneau n'attend de réponse.
    private let whenNone: AnyView?
    private var week: Date? {
        if case .week(let start) = span { return start }
        return nil
    }

    init(span: Span = .latest, whenNone: AnyView? = nil) {
        self.span = span
        self.whenNone = whenNone
        var week: Date? = nil
        if case .week(let start) = span { week = start }
        // Seulement les jours concernés, avec de la marge : relire deux ans d'heures à chaque passage serait du temps perdu.
        let since: Date = Calendar.current.startOfDay(for: week ?? Date()).addingTimeInterval(-(week == nil ? 11 : 3) * 86_400)
        _shifts = Query(filter: #Predicate<PlannedShift> { $0.start > since }, sort: \PlannedShift.start)
        _sessions = Query(filter: #Predicate<WorkSession> { $0.startDate > since })
    }

    private struct Suggestion: Identifiable {
        let shift: PlannedShift
        let interval: DateInterval

        var id: String {
            PlannedWorkDismissals.id(shift: shift.uid, start: interval.start, end: interval.end)
        }

        var isPartial: Bool { interval.start != shift.start || interval.end != shift.end }
    }

    private func suggestions(now: Date) -> [Suggestion] {
        guard modules.isActive("missing_hours"), !VacationPauseStore().isPaused(now: now) else { return [] }
        let calendar = PlanningSupport.calendar
        let start: Date = week ?? now.addingTimeInterval(-8 * 24 * 3600)
        let end: Date = week.map { PlanningRules.shiftWeek($0, by: 1, calendar: calendar) } ?? now
        let recorded = sessions.map(\.planRealSlot)
        let hidden = PlannedWorkDismissals.decode(dismissedData)
        let leaveDays = leaves.compactMap { leave -> DateInterval? in
            let start = calendar.startOfDay(for: leave.startDay)
            let lastDay = calendar.startOfDay(for: leave.endDay)
            guard let end = calendar.date(byAdding: .day, value: 1, to: lastDay), end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
        let all: [Suggestion] = shifts.filter { $0.start >= start && $0.start < end }.flatMap { shift in
            PlannedWorkReview.gaps(in: shift.planSlot, sessions: recorded, leaveDays: leaveDays,
                                   now: now, calendar: calendar).map { Suggestion(shift: shift, interval: $0) }
        }.filter { hidden[$0.id] == nil }
        if case .latest = span { return Array(all.suffix(1)) }
        return all
    }

    var body: some View {
        let items = suggestions(now: Date())
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Tu y étais ?")
                PLTListGroup {
                    ForEach(items) { (item: Suggestion) in
                        row(item)
                    }
                }
            }
            .id("missing_hours")
            .sheet(item: $editing) { item in
                SessionAjoutView(plannedShift: item.shift, suggestedInterval: item.interval)
            }
            .confirmationDialog("Pourquoi pas ?",
                                isPresented: Binding<Bool>(get: { return answering != nil },
                                                           set: { (shown: Bool) in if !shown { answering = nil } }),
                                titleVisibility: .visible, presenting: answering) { (item: Suggestion) in
                ForEach(PlanningAbsence.choices(on: item.shift.start)) { (reason: PlanningAbsence) in
                    Button(reason.rawValue) { answer(item, reason) }
                }
                Button("Annuler", role: .cancel) {}
            }
        } else if let whenNone = whenNone {
            whenNone
        }
    }

    private func row(_ item: Suggestion) -> some View {
        let range: String = PlanningSupport.range(start: item.interval.start, end: item.interval.end)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("\(DonneesText.capitalized(PlanningSupport.dayShort(item.interval.start))), \(range)")
                .font(.body.monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            Text(detail(item))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            if let seen = seen(item) { PlanningSeenText(start: seen.start, end: seen.end) }
            if item.isPartial {
                DOMention(text: "Une partie du service.")
            }
            DOFlowLayout {
                PlanningTick(label: range) { confirm(item, at: item.interval) }
                if let seen = seen(item) {
                    DOPill(title: PlanningSupport.range(start: seen.start, end: seen.end)) { confirm(item, at: seen) }
                }
                DOPill(title: "Autres heures") { editing = item }
                DOPill(title: "J'y étais pas") { answering = item }
            }
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { DODivider() }
    }

    private func seen(_ item: Suggestion) -> DateInterval? {
        guard let place = place(item) else { return nil }
        return PlanningWeekLines.seen(start: item.interval.start, end: item.interval.end, visits: PlaceVisitLog().visits(place.uid))
    }

    /// Le lieu du créneau, ou ton seul taf : un planning en photo n'en a pas.
    private func place(_ item: Suggestion) -> Place? {
        if let id = item.shift.placeUID { return places.first(where: { $0.uid == id }) }
        let work: [Place] = places.filter { $0.type == .taf }
        return work.count == 1 ? work.first : nil
    }

    /// « Magasin, 4 h ».
    private func detail(_ item: Suggestion) -> String {
        let length: String = DonneesText.glued(Formatting.duration(seconds: Int(item.interval.duration)))
        return "\(place(item)?.name ?? item.shift.activity.title), \(length)"
    }

    private func confirm(_ item: Suggestion, at interval: DateInterval) {
        if !PlanningActions.logSession(item.shift, interval: interval, context: context, undo: undoCenter) { editing = item }
    }

    /// Une partie du service seulement : le créneau reste, la question ne revient pas.
    private func answer(_ item: Suggestion, _ reason: PlanningAbsence) {
        answering = nil
        if item.isPartial {
            dismiss(item, reason: reason.rawValue)
        } else {
            PlanningActions.markAbsent(item.shift, reason: reason, context: context, undo: undoCenter)
        }
    }

    private func dismiss(_ item: Suggestion, reason: String) {
        guard let data = PlannedWorkDismissals.adding(item.id, reason: reason, to: dismissedData, now: Date()) else { return }
        dismissedData = data
        let id: String = item.id
        undoCenter?.register(message: "C'est noté") { PlannedWorkDismissals.remove(id) }
    }
}
