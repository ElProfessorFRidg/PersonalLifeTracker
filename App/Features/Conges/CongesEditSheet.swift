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
        NavigationStack {
            PLTScreen(title: isNew ? "Poser un congé" : "Ton congé") {
                mainSection
                if !issues.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        ForEach(Array(issues.enumerated()), id: \.offset) { item in
                            PLTBanner(kind: .error, title: item.element.message)
                        }
                    }
                }
                Button("Enregistrer") {
                    onSave(startDay, endDay, kind, note)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(LeaveRules.hasBlockingIssue(issues))
                if let del = onDelete {
                    Button("Supprimer ce congé") { showDelete = true }
                        .buttonStyle(.pltDestructive)
                        .confirmationDialog("Supprimer ce congé ?", isPresented: $showDelete, titleVisibility: .visible) {
                            Button("Supprimer", role: .destructive) {
                                del()
                                dismiss()
                            }
                            Button("Annuler", role: .cancel) { }
                        } message: {
                            Text("Tu pourras annuler juste après.")
                        }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private var countText: String {
        let unit: String = params.unit == .ouvrable ? "ouvrables" : "ouvrés"
        let days: String = DonneesText.plural(countedDays, "jour", "jours")
        let base: String = kind.consumesBalance ? "\(days) en jours \(unit), fériés non retirés" : "\(days), hors solde de congés payés"
        return base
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
            Text(countText)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            TextField("Note (facultatif)", text: $note)
                .textFieldStyle(.plt)
                .accessibilityLabel("Note du congé")
        }
    }
}
