import SwiftUI

/// Favoris de l'onglet Outils, gardés sur le téléphone.
enum PinnedTools {
    static let key: String = "plt.tools.pinned"
    /// Favoris de départ, tant que l'utilisateur n'a rien changé.
    static let defaultRaw: String = "pay,contract_hours,school_timetable,availability_planner"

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

/// Onglet Outils : recherche, favoris, puis les thèmes repliés. « Modifier » choisit les favoris.
struct OutilsView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @AppStorage(PinnedTools.key) private var pinnedRaw: String = PinnedTools.defaultRaw
    @State private var query: String = ""
    @State private var isEditing: Bool = false
    @State private var openThemes: Set<String> = []

    private let columns: [GridItem] = [GridItem(.adaptive(minimum: 150), spacing: Theme.Spacing.s)]

    private var isSearching: Bool {
        return !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func usable(_ list: [ModuleDefinition]) -> [ModuleDefinition] {
        return list.filter { modules.isActive($0.id) && ModuleScreens.hasScreen($0.id) }
    }

    private func isPinned(_ id: String) -> Bool {
        return PinnedTools.decode(pinnedRaw).contains(id)
    }

    private func togglePin(_ id: String) {
        pinnedRaw = PinnedTools.toggled(id, in: pinnedRaw)
    }

    var body: some View {
        let groups: [ModuleCatalog.Group] = ModuleCatalog.groups(query: query)
            .map { ModuleCatalog.Group(theme: $0.theme, modules: usable($0.modules)) }
            .filter { !$0.modules.isEmpty }
        let pinned: [ModuleDefinition] = usable(PinnedTools.decode(pinnedRaw).compactMap { ModuleRegistry.definition(for: $0) })
        return PLTScreen(title: "Outils", hidesNavigationBar: true) {
            PLTRootHeader(eyebrow: "Tes fonctions", title: "Outils")
            searchField
            if !isSearching {
                favorites(pinned)
            }
            if groups.isEmpty {
                PLTEmptyState(symbol: "magnifyingglass", title: isSearching ? "Rien à ce nom" : "Aucun outil actif",
                              message: "Il est peut-être coupé.")
            } else {
                themes(groups)
            }
            allFeaturesLink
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
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.leading, Theme.Spacing.m)
        .frame(minHeight: 44)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }

    // MARK: Favoris

    private func favorites(_ pinned: [ModuleDefinition]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Favoris", actionTitle: isEditing ? "Terminé" : "Modifier", action: { isEditing.toggle() })
            LazyVGrid(columns: columns, spacing: Theme.Spacing.s) {
                ForEach(pinned) { (module: ModuleDefinition) in
                    tile(module)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ module: ModuleDefinition) -> some View {
        if isEditing {
            Button {
                togglePin(module.id)
            } label: {
                tileContent(module)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Retirer \(ModuleIcons.shortTitle(for: module)) des favoris")
        } else {
            NavigationLink {
                ModuleScreenHost(moduleID: module.id)
            } label: {
                tileContent(module)
            }
            .buttonStyle(.plain)
            .contextMenu { pinButton(module) }
        }
    }

    private func tileContent(_ module: ModuleDefinition) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                icon(module)
                Spacer(minLength: 0)
                if isEditing {
                    star(isOn: true)
                }
            }
            Text(ModuleIcons.shortTitle(for: module))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .contentShape(Rectangle())
    }

    private func icon(_ module: ModuleDefinition) -> some View {
        Image(systemName: ModuleIcons.symbol(for: module.id))
            .font(.body.weight(.semibold))
            .foregroundStyle(palette.accent)
            .frame(width: 36, height: 36)
            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
            .accessibilityHidden(true)
    }

    private func star(isOn: Bool) -> some View {
        Image(systemName: isOn ? "star.fill" : "star")
            .font(.body)
            .foregroundStyle(palette.accent)
            .accessibilityHidden(true)
    }

    private func pinButton(_ module: ModuleDefinition) -> some View {
        let pinned: Bool = isPinned(module.id)
        return Button {
            togglePin(module.id)
        } label: {
            Label(pinned ? "Retirer des favoris" : "Mettre en favori", systemImage: pinned ? "star.slash" : "star")
        }
    }

    // MARK: Thèmes

    private func themes(_ groups: [ModuleCatalog.Group]) -> some View {
        PLTListGroup {
            ForEach(groups) { (group: ModuleCatalog.Group) in
                themeHeader(group)
                if isOpen(group) {
                    ForEach(group.modules) { (module: ModuleDefinition) in
                        toolRow(module)
                    }
                }
            }
        }
    }

    private func isOpen(_ group: ModuleCatalog.Group) -> Bool {
        return isSearching || openThemes.contains(group.theme)
    }

    private func themeHeader(_ group: ModuleCatalog.Group) -> some View {
        let open: Bool = isOpen(group)
        return Button {
            if openThemes.contains(group.theme) {
                openThemes.remove(group.theme)
            } else {
                openThemes.insert(group.theme)
            }
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                Text(group.theme)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(group.modules.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSearching)
        .overlay(alignment: .bottom) { DODivider() }
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(open ? "Ouvert" : "Fermé")
    }

    @ViewBuilder
    private func toolRow(_ module: ModuleDefinition) -> some View {
        if isEditing {
            Button {
                togglePin(module.id)
            } label: {
                toolRowContent(module)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isPinned(module.id) ? "Favori" : "Pas en favori")
        } else {
            NavigationLink {
                ModuleScreenHost(moduleID: module.id)
            } label: {
                toolRowContent(module)
            }
            .buttonStyle(.plain)
            .contextMenu { pinButton(module) }
            .accessibilityHint(module.summary)
        }
    }

    private func toolRowContent(_ module: ModuleDefinition) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            icon(module)
            Text(ModuleIcons.shortTitle(for: module))
                .font(.body)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: Theme.Spacing.s)
            if isEditing {
                star(isOn: isPinned(module.id))
            } else {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { DODivider() }
    }

    private var allFeaturesLink: some View {
        let asleep: Int = ModuleRegistry.all.filter { $0.isAvailable && !$0.isMandatory && !modules.isEnabled($0.id) }.count
        return NavigationLink {
            FonctionnalitesView()
        } label: {
            PLTListGroup {
                PLTRow(symbol: "slider.horizontal.3", title: "Activer ou couper",
                       value: asleep == 0 ? nil : DonneesText.plural(asleep, "coupée", "coupées"),
                       showsChevron: true, showsSeparator: false)
            }
        }
        .buttonStyle(.plain)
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
