import SwiftUI
import SwiftData

/// Feuille pour poser un congé sur une plage de jours.
struct PlanningLeaveView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    @State private var startDay: Date
    @State private var endDay: Date
    @State private var kind: String = "paid"
    @State private var note: String = ""

    init(defaultDay: Date) {
        let d: Date = PlanningSupport.calendar.startOfDay(for: defaultDay)
        _startDay = State(initialValue: d)
        _endDay = State(initialValue: d)
    }

    private var calendar: Calendar { return PlanningSupport.calendar }

    /// Nombre de jours, 0 si la fin est avant le début.
    private var dayCount: Int {
        let gap: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDay), to: calendar.startOfDay(for: endDay)).day ?? 0
        return max(0, gap + 1)
    }

    var body: some View {
        PlanningFormSheet(title: "Poser un congé", actionTitle: "Poser \(DonneesText.plural(dayCount, "jour", "jours"))",
                          isEnabled: dayCount > 0, action: { save() }) {
            PLTHeroFigure("\(dayCount)", suffix: dayCount > 1 ? "jours" : "jour")
                .foregroundStyle(palette.textPrimary)
            PLTCard {
                DatePicker("Premier jour", selection: $startDay, displayedComponents: [.date])
                    .frame(minHeight: 44)
                DatePicker("Dernier jour", selection: $endDay, displayedComponents: [.date])
                    .frame(minHeight: 44)
                PLTPickerRow("Type de congé", selection: $kind) {
                    Text("Payé").tag("paid")
                    Text("Sans solde").tag("unpaid")
                    Text("Maladie").tag("sick")
                    Text("Autre").tag("other")
                }
                PLTTextField("Note, facultatif", text: $note)
                    .textFieldStyle(.plt)
            }
            if dayCount == 0 {
                PLTBanner(kind: .error, title: "Le dernier jour doit être après le premier")
            }
        }
        .onChange(of: startDay) { (oldValue: Date, newValue: Date) in
            // Changer le premier jour garde la durée.
            let shift: Int = calendar.dateComponents([.day], from: oldValue, to: newValue).day ?? 0
            endDay = calendar.date(byAdding: .day, value: shift, to: endDay) ?? endDay
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        if dayCount == 0 { return }
        let entry: LeaveEntry = LeaveEntry(startDay: calendar.startOfDay(for: startDay), endDay: calendar.startOfDay(for: endDay),
                                           kindRaw: kind, note: note)
        let id: UUID = entry.uid
        let store: ModelContext = context
        store.insert(entry)
        store.saveOrReport()
        undoCenter?.register(message: "Congé posé") { PlanningActions.removeLeave(id, context: store) }
        dismiss()
    }
}
