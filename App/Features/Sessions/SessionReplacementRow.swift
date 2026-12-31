import SwiftUI

/// Du taf un jour où ton planning n'en prévoyait pas (scénario S) : compter à part, en un toucher.
struct SessionReplacementRow: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    static let declinedKey: String = "plt.replacements.declined"
    let session: WorkSession
    let facts: AppFacts

    @AppStorage(SessionReplacementRow.declinedKey) private var declined: String = ""
    @State private var marked: EchReplacement? = nil

    var body: some View {
        Group {
            if let item = marked {
                PLTListGroup {
                    NavigationLink {
                        EchReplacementView()
                    } label: {
                        PLTRow(symbol: "person.2.fill", title: "Remplacement", value: Formatting.duration(minutes: item.minutes),
                               showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.pltRow)
                }
            } else if isOffPlan && !declined.contains(session.uid.uuidString) {
                PLTCard {
                    PLTSectionHeader(title: "Tu remplaçais quelqu'un ?")
                    SessionButtonPair {
                        Button("Oui") { mark() }
                            .buttonStyle(.pltSecondary)
                        Button("Non") { decline() }
                            .buttonStyle(.pltSecondary)
                    }
                }
            }
        }
        .onAppear { marked = EchStores.replacements.load(defaultValue: []).first(where: { $0.sourceID == session.uid }) }
    }

    private var isOffPlan: Bool {
        guard session.activity == .work, let end = session.endDate else { return false }
        return EchSwapRules.isOffPlan(start: session.startDate, end: end, shifts: facts.shifts, calendar: session.calendar)
    }

    private func mark() {
        let minutes: Int = session.worked(base: facts.base, now: Date()).seconds / 60
        let item: EchReplacement = EchReplacement(date: session.startDate, minutes: minutes, sourceID: session.uid)
        EchStores.replacements.save(EchStores.replacements.load(defaultValue: []) + [item])
        let wasActive: Bool = modules.isActive("replacements")
        if !wasActive { modules.setEnabled("replacements", true) }
        marked = item
        undoCenter?.register(message: "Compté comme remplacement") {
            EchStores.replacements.save(EchStores.replacements.load(defaultValue: []).filter { $0.id != item.id })
            if !wasActive { modules.setEnabled("replacements", false) }
            marked = nil
        }
    }

    /// Les 40 dernières réponses suffisent.
    private func decline() {
        let before: String = declined
        declined = (before.split(separator: ",").map { String($0) } + [session.uid.uuidString]).suffix(40).joined(separator: ",")
        undoCenter?.register(message: "C'est noté") { declined = before }
    }
}
