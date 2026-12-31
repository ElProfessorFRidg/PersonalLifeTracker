import SwiftUI

private struct RetroEntryKey: Equatable {
    let facts: AppFacts
    let kind: RetroKind
    let interval: DateInterval
    let revision: Int
}

/// Le récap d'une période, à revoir quand on veut : dans Stats et dans Bilans. Rien sans assez de sessions confirmées.
struct RetroEntry: View {
    let kind: RetroKind
    let interval: DateInterval
    let facts: AppFacts
    /// Pour le récap d'un contrat.
    var contract: ContractFact? = nil

    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(RetroSeen.openedKey) private var opened: String = ""
    @State private var shown: Retro?
    @State private var memo: Memo<RetroEntryKey, Retro?> = Memo()

    var body: some View {
        if let retro = ready {
            RetroCover(retro: retro) {
                shown = retro
                opened = RetroSeen.adding(retro.id, to: opened)
            }
            .fullScreenCover(item: $shown) { (retro: Retro) in RetroView(retro: retro) }
        }
    }

    private var ready: Retro? {
        let key: RetroEntryKey = RetroEntryKey(facts: facts, kind: kind, interval: interval, revision: DataRevision.shared.current)
        return memo(key) {
            if !modules.isActive("recaps") { return nil }
            if let contract { return RetroMoney.retro(contract, facts: facts, settings: settings, modules: modules) }
            return RetroMoney.retro(kind, interval, facts: facts, settings: settings, modules: modules)
        }
    }
}

/// Tous les récaps d'une année : le grand, un par contrat fini, puis un par mois. Chacun montre ce qu'il remplit.
struct RetroGallery: View {
    let year: DateInterval
    let facts: AppFacts

    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(RetroSeen.openedKey) private var opened: String = ""
    @State private var shown: Retro?

    var body: some View {
        let months: [DateInterval] = RetroRules.months(of: year, facts: facts, calendar: Calendar.current)
        // Un ou deux mois seulement : ils prennent toute la largeur, pas un coin de grille.
        let columns: Int = max(1, min(typeSize.isAccessibilitySize ? 2 : 3, months.count))
        VStack(spacing: Theme.Spacing.s) {
            RetroEntry(kind: .year, interval: year, facts: facts)
            ForEach(RetroJob.finished(in: year, facts: facts, now: Date(), calendar: Calendar.current).prefix(4)) { (one: ContractFact) in
                if let interval = RetroJob.interval(one, calendar: Calendar.current) { RetroEntry(kind: .job, interval: interval, facts: facts, contract: one) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.s), count: columns), spacing: Theme.Spacing.s) {
                ForEach(months, id: \.start) { (month: DateInterval) in
                    RetroMonthCard(theme: RetroTheme.of(.month, month, calendar: Calendar.current), title: RetroRules.title(.month, interval: month, calendar: Calendar.current)) {
                        open(month)
                    }
                }
            }
        }
        .fullScreenCover(item: $shown) { (retro: Retro) in RetroView(retro: retro) }
    }

    private func open(_ month: DateInterval) {
        guard let retro = RetroMoney.retro(.month, month, facts: facts, settings: settings, modules: modules) else { return }
        shown = retro
        opened = RetroSeen.adding(retro.id, to: opened)
    }
}

/// Le récap du moment sur l'Accueil : la grande carte tant qu'il n'a pas été ouvert, une ligne pour le revoir ensuite.
struct RetroInviteCard: View {
    let offer: RetroOffer
    let onOpen: () -> Void
    let onHide: () -> Void

    var body: some View {
        Group {
            if offer.isOpened {
                PLTListGroup {
                    PLTRow(symbol: "play.fill", tone: .neutral, title: offer.retro.againTitle, showsChevron: true, showsSeparator: false, action: onOpen)
                }
            } else {
                RetroCover(retro: offer.retro, action: onOpen)
            }
        }
        .contextMenu {
            Button(action: onHide) { Label("Masquer", systemImage: "eye.slash") }
        }
        .accessibilityAction(named: "Masquer", onHide)
    }
}
