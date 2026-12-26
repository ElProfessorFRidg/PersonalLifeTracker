import SwiftUI

/// Quel événement ? Les jours de la loi se posent tout seuls, et le message est prêt.
struct FamilyLeaveSection: View {
    @Environment(\.palette) private var palette
    @AppStorage("plt.work_messages.formal") private var isFormal: Bool = true
    @AppStorage(FirstName.key) private var firstName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    @Binding var event: FamilyEvent?
    let start: Date
    let end: Date

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        DOFlowLayout {
            ForEach(FamilyEvent.allCases) { (one: FamilyEvent) in
                DOPill(title: one.title, isOn: one == event) { event = one }
            }
        }
        if let event = event {
            PLTCard {
                Text(event.days == 0 ? "Aucun jour garanti" : "\(DonneesText.plural(event.days, "jour payé", "jours payés"))")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText())
                CTNote(text: event.detail.isEmpty ? "Ta convention peut en donner plus. À vérifier" : "\(event.detail) À vérifier")
                let text: String = event.message(from: start, to: end, formal: isFormal, name: FirstName.shown(typed: firstName, planning: planningNames) ?? "", calendar: calendar)
                Text(text).font(.callout).foregroundStyle(palette.textPrimary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ShareLink("Prévenir mon taf", item: text).buttonStyle(.pltSecondary)
                CTSourceLink(source: event.source)
            }
        }
    }
}
