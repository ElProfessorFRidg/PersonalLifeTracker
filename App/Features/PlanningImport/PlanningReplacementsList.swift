import SwiftUI

/// Planning refait : ce qui bouge par rapport à celui déjà enregistré. Couper une ligne garde l'ancien créneau.
struct PlanningReplacementsList: View {
    @Environment(\.palette) private var palette
    let changes: [PlanningReplacement]
    @Binding var keptOld: Set<UUID>

    var body: some View {
        if !changes.isEmpty {
            PLTSectionHeader(title: "Remplace ton planning")
            PLTListGroup {
                ForEach(changes) { (change: PlanningReplacement) in
                    row(change)
                    if change.id != changes.last?.id { DODivider() }
                }
            }
        }
    }

    private func span(_ start: Date, _ end: Date) -> String {
        let calendar: Calendar = PlanningSupport.calendar
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }

    private func row(_ change: PlanningReplacement) -> some View {
        let removes: Binding<Bool> = Binding<Bool>(get: { change.isRequired || !keptOld.contains(change.id) }, set: { (on: Bool) in
            if on { keptOld.remove(change.id) } else { keptOld.insert(change.id) }
        })
        return Toggle(isOn: removes) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(PlanningImportFormat.shortDay(change.old.start)), \(span(change.old.start, change.old.end))")
                    .font(.body.monospacedDigit())
                Text(change.new.map { "devient \(span($0.start, $0.end))" } ?? "plus sur ce planning")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        // Deux créneaux de taf ne tiennent pas à la même heure.
        .disabled(change.isRequired)
        .padding(.horizontal, 20)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 44)
    }
}
