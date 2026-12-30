import SwiftUI

/// Écran Fonctionnalités (section 3), poussé depuis Réglages.
struct FonctionnalitesView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette

    @State private var query: String = ""
    @State private var pending: ModuleChangeRequest? = nil
    @State private var detailID: String? = nil

    private struct CoreItem: Identifiable {
        let id: String
        let symbol: String
        let title: String
    }

    private let coreItems: [CoreItem] = [
        CoreItem(id: "lieux", symbol: "mappin.and.ellipse", title: "Lieux et sessions"),
        CoreItem(id: "detection", symbol: "location.fill", title: "Arrivées et départs"),
        CoreItem(id: "manuel", symbol: "hand.tap.fill", title: "Saisie manuelle"),
        CoreItem(id: "stats", symbol: "chart.bar.fill", title: "Statistiques"),
        CoreItem(id: "reglages", symbol: "gearshape.fill", title: "Réglages et export")
    ]

    var body: some View {
        let counts = ModuleCatalog.counts(enabled: modules.enabledIDs)
        let groups: [ModuleCatalog.Group] = ModuleCatalog.groups(query: query)
            .map { ModuleCatalog.Group(theme: $0.theme, modules: $0.modules.filter { (m: ModuleDefinition) -> Bool in m.isAvailable }) }
            .filter { !$0.modules.isEmpty }
        return PLTHeroScreen(title: "Fonctionnalités") {
            PLTHeroFigure("\(counts.active)", suffix: "actives sur \(counts.total)")
            ToolSearchField(placeholder: "Chercher une fonctionnalité", query: $query)
        } content: {
            let known: [ModuleDefinition] = ModuleCatalog.ranked(query: query).filter { ToolMerges.settings.contains($0.id) }
            if !known.isEmpty { settingsSection(known) }
            if groups.isEmpty && known.isEmpty {
                PLTCard {
                    PLTEmptyState(symbol: "magnifyingglass",
                                  title: "Aucun résultat",
                                  actionTitle: "Effacer la recherche",
                                  action: { query = "" })
                }
            } else {
                ForEach(groups) { group in
                    groupSection(group)
                }
            }
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                coreSection
            }
        }
        .navigationDestination(item: $detailID) { (id: String) in ModuleDetailView(moduleID: id) }
        .sheet(item: $pending) { request in
            ModuleChangeSheet(request: request) {
                modules.setEnabled(request.moduleID, false)
            }
            .presentationDetents([.medium, .large])
            .presentationCornerRadius(Theme.Radius.sheet)
        }
    }

    private func settingsSection(_ known: [ModuleDefinition]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Dans Réglages")
            PLTListGroup {
                ForEach(known) { (module: ModuleDefinition) in
                    NavigationLink { ModuleScreenHost(moduleID: module.id) } label: {
                        PLTRow(symbol: ModuleIcons.symbol(for: module.id), title: ModuleIcons.shortTitle(for: module), showsChevron: true,
                               showsSeparator: module.id != known.last?.id)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    // MARK: noyau

    private var coreSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Toujours actif")
            PLTListGroup {
                ForEach(coreItems) { item in
                    FonCoreRow(symbol: item.symbol,
                               title: item.title,
                               showsSeparator: item.id != coreItems.last?.id)
                }
            }
        }
    }

    // MARK: modules par thème

    private func groupSection(_ group: ModuleCatalog.Group) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                PLTSectionHeader(title: group.theme)
                Text("\(enabledCount(group)) sur \(group.modules.count)")
                    .font(.system(.subheadline, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            PLTListGroup {
                ForEach(group.modules) { module in
                    ModuleRow(module: module,
                              symbol: ModuleIcons.symbol(for: module.id),
                              isOn: toggleBinding(for: module),
                              showsSeparator: module.id != group.modules.last?.id) { detailID = module.id }
                }
            }
        }
    }

    private func enabledCount(_ group: ModuleCatalog.Group) -> Int {
        var n: Int = 0
        for m in group.modules where m.isAvailable && modules.isEnabled(m.id) { n += 1 }
        return n
    }

    private func toggleBinding(for module: ModuleDefinition) -> Binding<Bool> {
        return Binding<Bool>(
            get: { module.isAvailable && modules.isEnabled(module.id) },
            set: { newValue in
                requestChange(module.id, on: newValue)
            }
        )
    }

    private func requestChange(_ id: String, on: Bool) {
        // Activer allume aussi ce qu'il lui faut, sans question. Couper en demande une seulement si d'autres tombent avec.
        if !on, let request = ModuleCatalog.changeRequest(for: id, turnOn: false, enabled: modules.enabledIDs) {
            pending = request
        } else {
            modules.setEnabled(id, on)
            if on { ModulePermissions.ask(for: id) }
        }
    }
}

/// Ligne du noyau : icône, titre, cadenas.
private struct FonCoreRow: View {
    @Environment(\.palette) private var palette

    let symbol: String
    let title: String
    let showsSeparator: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 36, height: 36)
                .background(palette.fill, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: Theme.Spacing.xs)
            Image(systemName: "lock.fill")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("Toujours actif, verrouillé")
    }
}

/// Une ligne de module. Coupé : la ligne dit ce que c'est. Actif : elle ouvre la fonction. L'interrupteur active ou coupe.
struct ModuleRow: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltDensity) private var density

    let module: ModuleDefinition
    let symbol: String
    let isOn: Binding<Bool>
    let showsSeparator: Bool
    let onDetail: () -> Void

    private var opens: Bool { return isOn.wrappedValue && ModuleScreens.idsWithScreen.contains(module.id) }

    var body: some View {
        let vertical: CGFloat = density == .compact ? Theme.Spacing.xs : Theme.Spacing.s
        return HStack(spacing: Theme.Spacing.s) {
            if opens {
                NavigationLink {
                    ModuleScreenHost(moduleID: module.id)
                } label: {
                    label
                }
                .buttonStyle(.pltTap)
                .accessibilityHint(module.summary)
            } else {
                Button(action: onDetail) { label }
                    .buttonStyle(.pltTap)
                    .accessibilityHint(module.summary)
            }
            Button(action: flip) {
                PLTSwitch(isOn: isOn.wrappedValue, tint: palette.toggleOn)
                    .frame(minWidth: 64, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .sensoryFeedback(.selection, trigger: isOn.wrappedValue)
            .accessibilityRepresentation {
                Toggle(module.title, isOn: isOn).toggleStyle(SwitchToggleStyle(tint: palette.toggleOn))
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, vertical)
        .contextMenu {
            Button("Détails", systemImage: "info.circle", action: onDetail)
        }
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
    }

    private var label: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.accent)
                .frame(width: 36, height: 36)
                .background(palette.accentSoft, in: Circle())
                .accessibilityHidden(true)
            Text(ModuleIcons.shortTitle(for: module))
                .font(.body.weight(.medium))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func flip() {
        withAnimation(.snappy(duration: 0.2)) { isOn.wrappedValue.toggle() }
    }
}

/// Feuille de confirmation quand couper une fonction en coupe d'autres.
struct ModuleChangeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let request: ModuleChangeRequest
    let onConfirm: () -> Void

    private var moduleTitle: String {
        return ModuleRegistry.definition(for: request.moduleID)?.title ?? request.moduleID
    }

    private var explanation: String {
        return "Elles dépendent de « \(moduleTitle) ». Tes données restent gardées."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text(explanation)
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    PLTListGroup {
                        ForEach(request.others) { other in
                            PLTRow(symbol: "minus.circle.fill",
                                   tone: .danger,
                                   title: other.title,
                                   showsSeparator: other.id != request.others.last?.id)
                        }
                    }
                    Button("Tout couper") {
                        onConfirm()
                        dismiss()
                    }
                    .buttonStyle(.pltDestructive)
                }
                .padding(Theme.Spacing.m)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Ça va en couper d'autres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}
