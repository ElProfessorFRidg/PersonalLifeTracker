import SwiftUI

/// Détail d'une fonctionnalité : ce qu'elle fait, l'interrupteur, ce qu'il lui faut et ce qui se coupe avec elle.
struct ModuleDetailView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette

    let moduleID: String

    @State private var pending: ModuleChangeRequest? = nil

    private var definition: ModuleDefinition? {
        return ModuleRegistry.definition(for: moduleID)
    }

    var body: some View {
        if let module = definition {
            content(for: module)
        } else {
            PLTScreen(title: "Fonctionnalité") {
                PLTEmptyState(symbol: "questionmark.circle",
                              title: "Je ne connais pas cette fonctionnalité.",
                              message: "Choisis-en une autre dans la liste.")
            }
        }
    }

    private func titles(of ids: Set<String>) -> [ModuleDefinition] {
        return ModuleRegistry.all.filter { ids.contains($0.id) }
    }

    private func content(for module: ModuleDefinition) -> some View {
        let requirements: [ModuleDefinition] = titles(of: ModuleRules.requirements(of: module.id))
        let dependents: [ModuleDefinition] = titles(of: ModuleRules.dependents(of: module.id))
        let missing: [ModuleDefinition] = titles(of: ModuleRules.missingRequirements(for: module.id, enabled: modules.enabledIDs))
        let isOn: Bool = module.isAvailable && modules.isEnabled(module.id)
        return PLTScreen(title: module.isMandatory ? module.title : "Fonctionnalité") {
            PLTCard {
                HStack {
                    PLTChip(ModuleCatalog.theme(for: module.id), kind: .neutral)
                    Spacer(minLength: Theme.Spacing.s)
                    Text(statusText(module: module, isOn: isOn))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(isOn ? palette.success : palette.textSecondary)
                }
                Text(module.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(module.summary)
                    .font(.body)
                    .foregroundStyle(palette.textSecondary)
                if module.isMandatory {
                    EmptyView()
                } else {
                    Toggle("Activer", isOn: switchBinding(for: module))
                    .disabled(!module.isAvailable)
                    .frame(minHeight: 44)
                }
            }
            if !missing.isEmpty && !module.isMandatory {
                PLTBanner(kind: .warning,
                          title: "Il lui faut : " + missing.map { $0.title }.joined(separator: ", "),
                          message: "Activés avec elle.")
            }
            if isOn && ModuleScreens.hasScreen(module.id) {
                NavigationLink {
                    ModuleScreenHost(moduleID: module.id)
                } label: {
                    PLTListGroup {
                        PLTRow(symbol: ModuleIcons.symbol(for: module.id), title: "Ouvrir", showsChevron: true, showsSeparator: false)
                    }
                }
                .buttonStyle(.plain)
            }
            relationSection(title: "Ce qu'il lui faut", items: requirements)
            relationSection(title: "Se coupe avec elle", items: dependents)
            if module.id == "place_discovery" {
                DOMention(text: "Plans reçoit la position des arrêts pour trouver leur adresse.")
            }
            if !module.isMandatory {
                DOMention(text: "La couper ne supprime aucune donnée.")
            }
        }
        .sheet(item: $pending) { request in
            ModuleChangeSheet(request: request) {
                modules.setEnabled(request.moduleID, request.turnOn)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func statusText(module: ModuleDefinition, isOn: Bool) -> String {
        if module.isMandatory { return "Toujours actif" }
        return isOn ? "Activée" : "Coupée"
    }

    private func switchBinding(for module: ModuleDefinition) -> Binding<Bool> {
        return Binding<Bool>(
            get: { module.isAvailable && modules.isEnabled(module.id) },
            set: { newValue in
                if let request = ModuleCatalog.changeRequest(for: module.id, turnOn: newValue, enabled: modules.enabledIDs) {
                    pending = request
                } else {
                    modules.setEnabled(module.id, newValue)
                }
            }
        )
    }

    @ViewBuilder
    private func relationSection(title: String, items: [ModuleDefinition]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: title)
                PLTListGroup {
                    ForEach(items) { (item: ModuleDefinition) in
                        PLTRow(title: ModuleIcons.shortTitle(for: item),
                               value: modules.isEnabled(item.id) ? "Activée" : "Coupée",
                               showsSeparator: item.id != items.last?.id)
                    }
                }
            }
        }
    }
}
