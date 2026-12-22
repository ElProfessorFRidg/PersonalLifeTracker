import SwiftUI

/// Écran Fonctionnalités (section 3), poussé depuis Réglages.
/// Prototype : design/prototype/src/screens/70_fonctionnalites.html.
struct FonctionnalitesView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette

    @State private var query: String = ""
    @State private var pending: ModuleChangeRequest? = nil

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
        return PLTScreen(title: "Fonctionnalités") {
            searchField
            DOMention(text: "\(DonneesText.plural(counts.active, "active", "actives")) sur \(counts.total)")
            if groups.isEmpty {
                PLTEmptyState(symbol: "magnifyingglass",
                              title: "Rien à ce nom",
                              message: "Essaie un mot plus court.",
                              actionTitle: "Effacer la recherche",
                              action: { query = "" })
            } else {
                ForEach(groups) { group in
                    groupSection(group)
                }
            }
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                coreSection
            }
        }
        .sheet(item: $pending) { request in
            ModuleChangeSheet(request: request) {
                modules.setEnabled(request.moduleID, request.turnOn)
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: recherche et compteur

    private var searchField: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.textTertiary)
                .accessibilityHidden(true)
            TextField("Chercher", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityLabel("Chercher une fonctionnalité")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minHeight: 44)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }

    // MARK: noyau

    private var coreSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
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
                Text(group.theme)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(enabledCount(group)) sur \(group.modules.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            PLTListGroup {
                ForEach(group.modules) { module in
                    ModuleRow(module: module,
                              symbol: ModuleIcons.symbol(for: module.id),
                              isOn: toggleBinding(for: module),
                              showsSeparator: module.id != group.modules.last?.id)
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
        if let request = ModuleCatalog.changeRequest(for: id, turnOn: on, enabled: modules.enabledIDs) {
            pending = request
        } else {
            modules.setEnabled(id, on)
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
                .frame(width: 32, height: 32)
                .background(palette.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: Theme.Spacing.xs)
            Image(systemName: "lock.fill")
                .font(.footnote)
            .foregroundStyle(palette.textSecondary)
            .fixedSize()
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

/// Une ligne de module : tuile d'icône, texte qui ouvre le détail, interrupteur à droite.
struct ModuleRow: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltDensity) private var density
    @Environment(ModuleStore.self) private var store

    let module: ModuleDefinition
    let symbol: String
    let isOn: Binding<Bool>
    let showsSeparator: Bool

    init(module: ModuleDefinition, symbol: String = "square.grid.2x2.fill", isOn: Binding<Bool>, showsSeparator: Bool) {
        self.module = module
        self.symbol = symbol
        self.isOn = isOn
        self.showsSeparator = showsSeparator
    }

    var body: some View {
        let missing: [String] = module.requires.filter { !store.isEnabled($0) }
            .map { (id: String) -> String in return ModuleRegistry.definition(for: id).map { ModuleIcons.shortTitle(for: $0) } ?? id }
        let vertical: CGFloat = density == .compact ? Theme.Spacing.xs : Theme.Spacing.s
        return HStack(spacing: Theme.Spacing.m) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.accent)
                .frame(width: 32, height: 32)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .accessibilityHidden(true)
            NavigationLink {
                ModuleDetailView(moduleID: module.id)
            } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(ModuleIcons.shortTitle(for: module))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    if !missing.isEmpty {
                        Text("Demande : \(missing.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(palette.warning)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(module.summary)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(module.title)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, vertical)
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
    }
}

/// Feuille de confirmation quand un changement touche d'autres modules.
struct ModuleChangeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let request: ModuleChangeRequest
    let onConfirm: () -> Void

    private var moduleTitle: String {
        return ModuleRegistry.definition(for: request.moduleID)?.title ?? request.moduleID
    }

    private var heading: String {
        return request.turnOn ? "Ça va en allumer d'autres" : "Ça va en couper d'autres"
    }

    private var explanation: String {
        if request.turnOn {
            return "« \(moduleTitle) » en a besoin."
        }
        return "Elles dépendent de « \(moduleTitle) ». Tes données restent gardées."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text(explanation)
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                    PLTListGroup {
                        ForEach(request.others) { other in
                            PLTRow(symbol: request.turnOn ? "plus.circle.fill" : "minus.circle.fill",
                                   tone: request.turnOn ? .accent : .danger,
                                   title: other.title,
                                   showsSeparator: other.id != request.others.last?.id)
                        }
                    }
                    if request.turnOn {
                        Button("Tout activer") {
                            onConfirm()
                            dismiss()
                        }
                        .buttonStyle(.pltPrimary)
                    } else {
                        Button("Tout couper") {
                            onConfirm()
                            dismiss()
                        }
                        .buttonStyle(.pltDestructive)
                    }
                }
                .padding(Theme.Spacing.m)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}
