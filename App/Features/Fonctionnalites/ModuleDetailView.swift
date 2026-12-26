import SwiftUI

/// Détail d'une fonctionnalité : ce qu'elle fait, l'interrupteur, ce qu'il lui faut et ce qui se coupe avec elle.
struct ModuleDetailView: View {
    @Environment(ModuleStore.self) private var modules

    let moduleID: String

    @State private var pending: ModuleChangeRequest? = nil

    private var definition: ModuleDefinition? {
        return ModuleRegistry.definition(for: moduleID)
    }

    var body: some View {
        if let module = definition {
            content(for: module)
        } else {
            PLTHeroScreen(title: "Fonctionnalité") {
                ToolHeadline("Fonctionnalité inconnue")
            } content: {
                NavigationLink {
                    FonctionnalitesView()
                } label: {
                    Text("Voir la liste")
                }
                .buttonStyle(.pltPrimary)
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
        return PLTHeroScreen(title: module.isMandatory ? module.title : "Fonctionnalité") {
            PLTHeroCaption("\(ModuleCatalog.theme(for: module.id)), \(statusText(module: module, isOn: isOn))")
            ToolHeadline(module.title)
        } content: {
            PLTCard {
                Text(module.summary)
                    .font(.body)
                if !module.isMandatory {
                    Toggle("Activer", isOn: switchBinding(for: module))
                        .font(.headline)
                        .disabled(!module.isAvailable)
                        .frame(minHeight: 44)
                }
            }
            if !missing.isEmpty && !module.isMandatory {
                PLTBanner(kind: .warning,
                          title: "Il lui faut : " + missing.map { $0.title }.joined(separator: ", "),
                          message: "Activé avec elle.")
            }
            if isOn && ModuleScreens.hasScreen(module.id) {
                NavigationLink {
                    ModuleScreenHost(moduleID: module.id)
                } label: {
                    Text("Ouvrir")
                }
                .buttonStyle(.pltPrimary)
            }
            if let page = AppPage.home(of: module.id), isOn {
                NavigationLink { AppPageScreen(page: page) } label: { Text("Ouvrir \(page.title)") }
                    .buttonStyle(.pltPrimary)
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
                modules.setEnabled(request.moduleID, false)
            }
            .presentationDetents([.medium, .large])
            .presentationCornerRadius(Theme.Radius.sheet)
        }
    }

    private func statusText(module: ModuleDefinition, isOn: Bool) -> String {
        if module.isMandatory { return "toujours active" }
        return isOn ? "activée" : "coupée"
    }

    private func switchBinding(for module: ModuleDefinition) -> Binding<Bool> {
        return Binding<Bool>(
            get: { module.isAvailable && modules.isEnabled(module.id) },
            set: { newValue in
                if !newValue, let request = ModuleCatalog.changeRequest(for: module.id, turnOn: false, enabled: modules.enabledIDs) {
                    pending = request
                } else {
                    modules.setEnabled(module.id, newValue)
                    if newValue { ModulePermissions.ask(for: module.id) }
                }
            }
        )
    }

    @ViewBuilder
    private func relationSection(title: String, items: [ModuleDefinition]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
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
