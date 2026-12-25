import SwiftUI

/// Tes favoris, choisis en glissant : à droite tu gardes, à gauche tu passes. Chaque carte gardée rejoint la rangée du haut.
struct ToolSortView: View {
    let isStudent: Bool
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @AppStorage(PinnedTools.key) private var pinnedRaw: String = PinnedTools.defaultRaw
    @AppStorage(RecentTools.key) private var recentRaw: String = ""
    @AppStorage(ToolSorting.seenKey) private var seenRaw: String = ""
    @State private var round: [String] = []
    /// Triées pendant ce tour, dans l'ordre : « la carte d'avant » défait la dernière.
    @State private var sorted: [(id: String, isKept: Bool)] = []

    private var pinned: [String] { return PinnedTools.decode(pinnedRaw) }

    var body: some View {
        let done: Set<String> = Set(sorted.map { $0.id })
        let left: [String] = round.filter { !done.contains($0) }
        PLTHeroScreen(title: "Choisir mes favoris") {
            shelf
        } content: {
            if !left.isEmpty {
                PLTDeck(cards: left.compactMap(ToolSortView.card), total: round.count, yes: "Je garde", no: "Pas pour moi", skip: "Plus tard", onChoice: choose)
            } else if !round.isEmpty {
                PLTCard {
                    PLTEmptyState(symbol: "star.fill", title: "C'est trié")
                    if !following.isEmpty {
                        Button("Voir d'autres fonctions") { withAnimation(.snappy) { start() } }
                            .buttonStyle(.pltPrimary)
                    }
                }
                .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else {
                PLTCard { PLTEmptyState(symbol: "star.fill", title: "Tu as tout vu") }
            }
            if !sorted.isEmpty {
                Button("Revenir à la carte d'avant", action: undo).buttonStyle(.pltText)
            }
        }
        .onAppear { if round.isEmpty { start() } }
    }

    /// Les favoris, en rang. Le dernier gardé arrive en sautant.
    private var shelf: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTHeroFigure("\(pinned.count)", suffix: pinned.count > 1 ? "favoris" : "favori")
            DOFlowLayout {
                ForEach(pinned, id: \.self) { (id: String) in
                    ToolGlyph(moduleID: id).transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private static func card(_ id: String) -> PLTDeck.Card? {
        guard let module = ModuleRegistry.definition(for: id) else { return nil }
        return PLTDeck.Card(id: id, title: ModuleIcons.shortTitle(for: module), symbol: ModuleIcons.symbol(for: id), detail: module.summary)
    }

    private var following: [String] {
        return ToolSorting.next(pinned: pinned, seen: Set(PinnedTools.decode(seenRaw)), recent: RecentTools.decode(recentRaw),
                                active: modules.enabledIDs, isStudent: isStudent)
    }

    private func start() {
        round = following
        sorted = []
    }

    private func choose(_ id: String, _ choice: Bool?) {
        // « Plus tard » ne marque rien : la carte reviendra au prochain tour.
        if choice != nil { seenRaw = (PinnedTools.decode(seenRaw) + [id]).joined(separator: ",") }
        if choice == true {
            if !modules.isActive(id) { modules.setEnabled(id, true) }
            withAnimation(.spring(duration: 0.45, bounce: 0.45)) { pinnedRaw = PinnedTools.toggled(id, in: pinnedRaw) }
        }
        sorted.append((id: id, isKept: choice == true))
    }

    private func undo() {
        guard let last = sorted.popLast() else { return }
        withAnimation(.snappy) {
            seenRaw = PinnedTools.decode(seenRaw).filter { $0 != last.id }.joined(separator: ",")
            if last.isKept && pinned.contains(last.id) { pinnedRaw = PinnedTools.toggled(last.id, in: pinnedRaw) }
        }
    }
}
