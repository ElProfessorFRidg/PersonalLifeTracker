import SwiftUI
import SwiftData

struct PlannedWorkReviewSection: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query private var sessions: [WorkSession]
    @Query private var leaves: [LeaveEntry]
    @AppStorage(PlannedWorkDismissals.key) private var dismissedData = Data()
    @State private var editing: Suggestion?
    @State private var answering: Suggestion?

    /// La semaine affichée au planning. Nil sur l'Accueil : la plus récente question des 7 derniers jours, une à la fois.
    var week: Date? = nil

    private struct Suggestion: Identifiable {
        let shift: PlannedShift
        let interval: DateInterval

        var id: String {
            PlannedWorkDismissals.id(shift: shift.uid, start: interval.start, end: interval.end)
        }

        var isPartial: Bool { interval.start != shift.start || interval.end != shift.end }
    }

    /// Pourquoi le créneau n'a pas été fait. Chaque réponse met le planning à jour.
    private enum Reason: String, CaseIterable, Identifiable {
        case leave = "En congé"
        case sick = "Malade"
        case cancelled = "Créneau annulé"
        case swapped = "Remplacé ou échangé"
        case other = "Autre raison"

        var id: String { return rawValue }
    }

    private func suggestions(now: Date) -> [Suggestion] {
        guard modules.isActive("missing_hours"), !modules.isActive("vacation_mode") else { return [] }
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
        return week == nil ? Array(all.suffix(1)) : all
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
            .sheet(item: $editing) { item in
                SessionAjoutView(plannedShift: item.shift, suggestedInterval: item.interval)
            }
            .confirmationDialog("Pourquoi pas ?",
                                isPresented: Binding<Bool>(get: { return answering != nil },
                                                           set: { (shown: Bool) in if !shown { answering = nil } }),
                                titleVisibility: .visible, presenting: answering) { (item: Suggestion) in
                ForEach(Reason.allCases) { (reason: Reason) in
                    Button(reason.rawValue) { answer(item, reason) }
                }
                Button("Annuler", role: .cancel) {}
            }
        }
    }

    private func row(_ item: Suggestion) -> some View {
        let range: String = PlanningSupport.range(start: item.interval.start, end: item.interval.end)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("\(DonneesText.capitalized(PlanningSupport.dayShort(item.interval.start))), \(range)")
                .font(.body.monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            if item.isPartial {
                DOMention(text: "Une partie du service.")
            }
            DOFlowLayout {
                DOPill(title: "Oui, à ces heures") { confirm(item) }
                DOPill(title: "Autres heures") { editing = item }
                DOPill(title: "Non") { answering = item }
                DOPill(title: "Ignorer") { dismiss(item, reason: "Ignoré") }
            }
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { DODivider() }
    }

    private func confirm(_ item: Suggestion) {
        if !PlanningActions.logSession(item.shift, interval: item.interval, context: context, undo: undoCenter) { editing = item }
    }

    /// Une partie du service seulement : le créneau reste, la question ne revient pas.
    private func answer(_ item: Suggestion, _ reason: Reason) {
        answering = nil
        if item.isPartial {
            dismiss(item, reason: reason.rawValue)
            return
        }
        let calendar: Calendar = PlanningSupport.calendar
        let day: Date = calendar.startOfDay(for: item.shift.start)
        switch reason {
        case .leave:
            PlanningActions.addLeave(from: day, to: day, kind: "paid", employerUID: item.shift.employerUID, message: "Congé posé",
                                     context: context, undo: undoCenter)
        case .sick:
            PlanningActions.addLeave(from: day, to: day, kind: "sick", employerUID: item.shift.employerUID, message: "Maladie notée",
                                     context: context, undo: undoCenter)
        case .cancelled, .swapped:
            PlanningActions.delete(item.shift, context: context, undo: undoCenter)
        case .other:
            dismiss(item, reason: reason.rawValue)
        }
    }

    private func dismiss(_ item: Suggestion, reason: String) {
        if let data = PlannedWorkDismissals.adding(item.id, reason: reason, to: dismissedData, now: Date()) { dismissedData = data }
    }
}
