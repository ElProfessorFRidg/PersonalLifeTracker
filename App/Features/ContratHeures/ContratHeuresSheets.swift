import SwiftUI

/// Feuilles de l'écran "Mon contrat".
enum ContratHeuresSheet: Int, Identifiable {
    case rule
    case alert

    var id: Int { return rawValue }
}

// MARK: - Quand ça ne tombe pas pile (106.4)

struct ContratRegleSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var selected: HoursCarryRule
    let onSelect: (HoursCarryRule) -> Void

    init(selection: HoursCarryRule, onSelect: @escaping (HoursCarryRule) -> Void) {
        _selected = State(initialValue: selection)
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Écarts avec le contrat") {
                PLTListGroup {
                    ForEach(HoursCarryRule.allCases, id: \.rawValue) { (rule: HoursCarryRule) in
                        let isSelected: Bool = rule == selected
                        let traits: AccessibilityTraits = isSelected ? .isSelected : []
                        PLTRow(symbol: isSelected ? "checkmark.circle.fill" : "circle",
                               tone: isSelected ? .accent : .neutral,
                               title: rule.title,
                               showsSeparator: rule != HoursCarryRule.allCases.last,
                               action: {
                                   selected = rule
                                   onSelect(rule)
                               })
                            .accessibilityHint(rule.detail)
                            .accessibilityAddTraits(traits)
                    }
                }
                DOMention(text: "À vérifier avec ton employeur")
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Alerte de quota (109)

struct ContratAlerteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let enabled: Binding<Bool>
    let threshold2h: Binding<Bool>
    let threshold1h: Binding<Bool>
    let thresholdReached: Binding<Bool>

    init(enabled: Binding<Bool>, threshold2h: Binding<Bool>, threshold1h: Binding<Bool>, thresholdReached: Binding<Bool>) {
        self.enabled = enabled
        self.threshold2h = threshold2h
        self.threshold1h = threshold1h
        self.thresholdReached = thresholdReached
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Alerte de quota") {
                PLTCard {
                    Toggle("Alerte de quota", isOn: enabled)
                        .font(.body)
                        .frame(minHeight: 44)
                }
                if enabled.wrappedValue {
                    PLTCard {
                        Toggle("À 2 h restantes", isOn: threshold2h)
                            .frame(minHeight: 44)
                        Toggle("À 1 h restante", isOn: threshold1h)
                            .frame(minHeight: 44)
                        Toggle("Quand le quota est atteint", isOn: thresholdReached)
                            .frame(minHeight: 44)
                    }
                }
                Text("Affichée en haut de Mon contrat, sans notification, même pendant tes congés.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}
