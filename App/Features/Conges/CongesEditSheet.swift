import SwiftUI

/// Feuille d'ajout ou de modification d'un congé. Porte sa NavigationStack et un bouton Fermer.
/// Elle ne touche pas à SwiftData : CongesView enregistre via `onSave` et `onDelete`.
struct CongesEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let isNew: Bool
    let others: [LeaveRange]
    let spans: [LeaveSpan]
    let params: LeaveParameters
    let onSave: (Date, Date, LeaveKindChoice, String) -> Void
    let onDelete: (() -> Void)?

    @State private var startDay: Date
    @State private var endDay: Date
    @State private var kind: LeaveKindChoice
    @State private var note: String
    @State private var showDelete: Bool = false

    init(isNew: Bool,
         start: Date,
         end: Date,
         kind: LeaveKindChoice,
         note: String,
         others: [LeaveRange],
         spans: [LeaveSpan],
         params: LeaveParameters,
         onSave: @escaping (Date, Date, LeaveKindChoice, String) -> Void,
         onDelete: (() -> Void)?) {
        self.isNew = isNew
        self.others = others
        self.spans = spans
        self.params = params
        self.onSave = onSave
        self.onDelete = onDelete
        _startDay = State(initialValue: start)
        _endDay = State(initialValue: end)
        _kind = State(initialValue: kind)
        _note = State(initialValue: note)
    }

    private var calendar: Calendar { return Calendar.current }

    private var issues: [LeaveIssue] {
        return LeaveRules.validate(start: startDay, end: endDay, others: others, spans: spans, calendar: calendar)
    }

    private var countedDays: Int {
        return LeaveRules.countedDays(from: startDay, to: endDay, unit: params.unit, calendar: calendar)
    }

    var body: some View {
        PlanningFormSheet(title: isNew ? "Poser un congé" : "Ton congé", isEnabled: !LeaveRules.hasBlockingIssue(issues), action: {
            onSave(startDay, endDay, kind, note)
            dismiss()
        }) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                PLTHeroFigure("\(countedDays)", suffix: countedDays > 1 ? "jours" : "jour")
                    .foregroundStyle(palette.textPrimary)
                Text(countText)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            mainSection
            ForEach(Array(issues.enumerated()), id: \.offset) { item in
                PLTBanner(kind: .error, title: item.element.message)
            }
            if onDelete != nil {
                Button("Supprimer ce congé", role: .destructive) { showDelete = true }
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity)
            }
        }
        .confirmationDialog("Supprimer ce congé ?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                onDelete?()
                dismiss()
            }
            Button("Annuler", role: .cancel) { }
        } message: {
            Text("Tu pourras annuler juste après.")
        }
    }

    private var countText: String {
        let unit: String = params.unit == .ouvrable ? "ouvrables" : "ouvrés"
        return kind.consumesBalance ? "En jours \(unit), fériés non retirés" : "Hors solde de congés payés"
    }

    private var mainSection: some View {
        PLTCard {
            PLTPickerRow("Type", selection: $kind) {
                ForEach(LeaveKindChoice.allCases, id: \.self) { (k: LeaveKindChoice) in
                    Text(k.title).tag(k)
                }
            }
            DatePicker("Premier jour", selection: $startDay, displayedComponents: .date)
                .frame(minHeight: 44)
                .onChange(of: startDay) { (_: Date, newValue: Date) in
                    if endDay < newValue { endDay = newValue }
                }
            DatePicker("Dernier jour", selection: $endDay, displayedComponents: .date)
                .frame(minHeight: 44)
            PLTTextField("Note (facultatif)", text: $note)
                .textFieldStyle(.plt)
                .accessibilityLabel("Note du congé")
        }
    }
}
