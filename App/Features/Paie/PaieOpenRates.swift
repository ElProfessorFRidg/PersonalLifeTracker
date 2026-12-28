import SwiftUI

/// Tes dimanches ou tes fériés attendent un choix que la convention laisse ouvert : il se fait ici, en un toucher.
struct PaieOpenRates: View {
    let days: [Date]
    let pack: ConventionPack
    /// Les règles appliquées aujourd'hui.
    let rules: ConventionRules
    let onChange: () -> Void

    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    var body: some View {
        let waiting: [PackChoice.Rule] = OpenRates.waiting(days: days, rules: rules, pack: pack, calendar: Calendar.current)
        if !waiting.isEmpty {
            PLTListGroup {
                ForEach(waiting, id: \.self) { (rule: PackChoice.Rule) in
                    Menu {
                        ForEach(pack.choices(for: rule)) { (option: PackChoice) in
                            Button(PaieRuleText.choice(option)) { save { option.applied(to: $0) } }
                        }
                        Divider()
                        Button("Rien en plus") { save { OpenRates.nothing(rule, in: $0) } }
                    } label: {
                        PLTRow(symbol: "percent", tone: .accent, title: rule == .sunday ? "Tes dimanches" : "Tes jours fériés",
                               subtitle: "Payés au taux normal pour l'instant", value: "Choisir",
                               showsChevron: true, showsSeparator: rule != waiting.last)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    private func save(_ change: (ConventionRules) -> ConventionRules) {
        let packID: String = pack.id
        let before: ConventionRules = ConventionOverrides.load(packID: packID, defaults: UserDefaults.standard)
        guard ConventionOverrides.save(change(before), packID: packID, defaults: UserDefaults.standard).isEmpty else { return }
        onChange()
        undoCenter?.register(message: "Majoration choisie") {
            _ = ConventionOverrides.save(before, packID: packID, defaults: UserDefaults.standard)
            onChange()
        }
    }
}
