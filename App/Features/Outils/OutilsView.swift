import SwiftUI

/// Favoris de l'onglet Outils, gardés sur le téléphone.
enum PinnedTools {
    static let key: String = "plt.tools.pinned"

    static func decode(_ raw: String) -> [String] {
        return raw.split(separator: ",").map { String($0) }
    }

    /// Ajoute en fin de liste ou retire. Pur.
    static func toggled(_ id: String, in raw: String) -> String {
        var ids: [String] = decode(raw)
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else {
            ids.append(id)
        }
        return ids.joined(separator: ",")
    }
}

/// Onglet Outils : toutes les fonctions actives, rangées par thème, ouvertes en un tap. Appui long pour mettre en favori.
struct OutilsView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @AppStorage(PinnedTools.key) private var pinnedRaw: String = ""
    @State private var query: String = ""

    private let columns: [GridItem] = [GridItem(.adaptive(minimum: 150), spacing: Theme.Spacing.s)]

    private func usable(_ list: [ModuleDefinition]) -> [ModuleDefinition] {
        return list.filter { modules.isActive($0.id) && ModuleScreens.hasScreen($0.id) }
    }

    var body: some View {
        let groups: [ModuleCatalog.Group] = ModuleCatalog.groups(query: query)
            .map { ModuleCatalog.Group(theme: $0.theme, modules: usable($0.modules)) }
            .filter { !$0.modules.isEmpty }
        let pinned: [ModuleDefinition] = usable(PinnedTools.decode(pinnedRaw).compactMap { ModuleRegistry.definition(for: $0) })
        let asleep: Int = ModuleRegistry.all.filter { $0.isAvailable && !$0.isMandatory && !modules.isEnabled($0.id) }.count
        return PLTScreen(title: "Outils", hidesNavigationBar: true) {
            PLTRootHeader(eyebrow: "Tes fonctions", title: "Outils")
            searchField
            if !pinned.isEmpty && query.isEmpty {
                section(title: "Favoris", modules: pinned)
            }
            ForEach(groups) { group in
                section(title: group.theme, modules: group.modules)
            }
            if groups.isEmpty {
                PLTEmptyState(symbol: "magnifyingglass",
                              title: query.isEmpty ? "Aucun outil actif." : "Rien à ce nom.",
                              message: "Regarde dans Fonctionnalités, il est peut-être coupé.")
            }
            NavigationLink {
                FonctionnalitesView()
            } label: {
                PLTListGroup {
                    PLTRow(symbol: "square.grid.2x2.fill",
                           title: "Activer ou couper des fonctions",
                           subtitle: asleep == 0 ? "Tout est activé." : "\(asleep) en réserve, à activer si tu en as besoin.",
                           showsChevron: true, showsSeparator: false)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var searchField: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            TextField("Chercher un outil", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minHeight: 44)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }

    private func section(title: String, modules list: [ModuleDefinition]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: title)
            LazyVGrid(columns: columns, spacing: Theme.Spacing.s) {
                ForEach(list) { module in
                    tile(module)
                }
            }
        }
    }

    private func tile(_ module: ModuleDefinition) -> some View {
        let isPinned: Bool = PinnedTools.decode(pinnedRaw).contains(module.id)
        return NavigationLink {
            ModuleScreenHost(moduleID: module.id)
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Image(systemName: ModuleIcons.symbol(for: module.id))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 36, height: 36)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                    .accessibilityHidden(true)
                Text(ModuleIcons.shortTitle(for: module))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                pinnedRaw = PinnedTools.toggled(module.id, in: pinnedRaw)
            } label: {
                Label(isPinned ? "Retirer des favoris" : "Mettre en favori", systemImage: isPinned ? "star.slash" : "star")
            }
        }
        .accessibilityHint(module.summary)
    }
}

/// Affiche l'écran d'un module, ou un état clair s'il n'existe pas.
struct ModuleScreenHost: View {
    let moduleID: String

    var body: some View {
        if let screen = ModuleScreens.screen(for: moduleID) {
            screen
        } else {
            ModuleDetailView(moduleID: moduleID)
        }
    }
}
