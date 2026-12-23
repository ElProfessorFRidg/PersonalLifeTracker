import SwiftUI

/// Une fonction coupée qui servirait maintenant : un appui l'allume, « Non » la fait oublier pour de bon.
struct FeatureSuggestionCard: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @AppStorage("plt.features.answered") private var answeredRaw: String = ""
    @AppStorage("plt.features.answeredAt") private var answeredAt: Double = 0
    /// Fonction allumée pendant cette visite : la ligne ouvre son écran.
    @State private var activated: FeatureSuggestion?

    var body: some View {
        FactsReader { (facts: AppFacts) in
            VStack(spacing: 0) {
                if let done = activated {
                    PLTListGroup {
                        NavigationLink {
                            ModuleScreenHost(moduleID: done.moduleID)
                        } label: {
                            PLTRow(symbol: "checkmark", tone: .accent, title: name(done.moduleID), value: "Activé", showsChevron: true, showsSeparator: false)
                        }
                        .buttonStyle(.plain)
                    }
                } else if let suggestion = suggestion(facts) {
                    card(suggestion)
                }
            }
        }
    }

    private func suggestion(_ facts: AppFacts) -> FeatureSuggestion? {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        return FeatureSuggestionRules.next(facts: facts.withClassDays(from: now, days: 7, calendar: calendar),
                                           active: Set(ModuleRegistry.all.filter { modules.isActive($0.id) || !$0.isAvailable }.map { $0.id }),
                                           answered: Set(answeredRaw.split(separator: "\n").map { String($0) }),
                                           lastAnswer: answeredAt > 0 ? Date(timeIntervalSince1970: answeredAt) : nil, now: now, calendar: calendar)
    }

    private func card(_ suggestion: FeatureSuggestion) -> some View {
        PLTCard {
            Text(suggestion.title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(suggestion.reason)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Spacing.s) {
                Button("Activer") {
                    remember(suggestion)
                    modules.setEnabled(suggestion.moduleID, true)
                    ModulePermissions.ask(for: suggestion.moduleID)
                    activated = suggestion
                }
                Button("Non") { remember(suggestion) }
            }
            .buttonStyle(.pltSecondary)
        }
    }

    private func name(_ id: String) -> String {
        return ModuleRegistry.definition(for: id).map { ModuleIcons.shortTitle(for: $0) } ?? id
    }

    private func remember(_ suggestion: FeatureSuggestion) {
        answeredRaw = (answeredRaw.split(separator: "\n").map { String($0) } + [suggestion.moduleID]).joined(separator: "\n")
        answeredAt = Date().timeIntervalSince1970
    }
}
