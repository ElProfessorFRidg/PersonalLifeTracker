import SwiftUI

/// Une ligne qui parle d'un jour ouvre ce jour.
struct PlanningJourLien: View {
    let day: Date
    var symbol: String? = nil
    var tone: PLTTone = .accent
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    var showsSeparator: Bool = true

    var body: some View {
        NavigationLink {
            PlanningJourView(day: day)
        } label: {
            PLTRow(symbol: symbol, tone: tone, title: title, subtitle: subtitle, value: value, showsChevron: true, showsSeparator: showsSeparator)
        }
        .buttonStyle(.pltRow)
    }
}
