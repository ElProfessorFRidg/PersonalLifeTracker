import SwiftUI

/// Module wallet_cards : la carte scannée une fois, puis prête à la caisse. Dans un magasin, la bonne est déjà ouverte.
struct WalletCardsView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in WalletCardsBody(facts: facts) }
    }
}

private struct WalletCardsBody: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts

    @State private var data: WalletCardsData = WalletCardsData.load()
    @State private var opened: WalletCard? = nil
    @State private var editing: WalletCard? = nil
    @State private var next: WalletCard? = nil
    @State private var isAdding: Bool = false

    var body: some View {
        let cards: [WalletCard] = WalletCards.sorted(data, facts: facts)
        let here: WalletCard? = WalletCards.here(data, facts: facts)
        PLTHeroScreen(title: "Mes cartes", tone: .errand) {
            if let here = here {
                ToolHeadline(here.name)
                Button { open(here) } label: { WalletFlip(card: here) }
                    .buttonStyle(.pltTap)
                    .accessibilityHint("En grand")
            } else if cards.isEmpty {
                OpenWallet()
                ToolHeadline("Une carte dans ton portefeuille ?")
            } else {
                PLTHeroFigure("\(cards.count)", suffix: cards.count > 1 ? "cartes" : "carte")
            }
        } content: {
            deck(cards.filter { $0.id != here?.id })
        } bar: {
            Button { isAdding = true } label: { Label("Ajouter une carte", systemImage: "barcode.viewfinder") }
                .buttonStyle(.pltPrimary)
        }
        .onAppear {
            // Au magasin, le code est déjà sous les yeux : c'est montré.
            if let here = WalletCards.here(data, facts: facts) { data = WalletCards.used(here.id, in: data, facts: facts, now: Date()) }
        }
        // Suivie aussi une fois l'écran ouvert : une autre carte peut être touchée entre-temps.
        .onChange(of: AppEntry.shared.wantedCard, initial: true) { (_: String?, id: String?) in
            guard let id = id else { return }
            AppEntry.shared.wantedCard = nil
            if let card = data.cards.first(where: { $0.id == id }) { open(card) }
        }
        .onChange(of: data) { (_: WalletCardsData, value: WalletCardsData) in value.save() }
        // Une feuille à la fois : la suivante attend que celle-ci soit partie.
        .sheet(item: $opened, onDismiss: { editing = next; next = nil }) { (card: WalletCard) in
            WalletCodeSheet(card: card) { (isEdit: Bool) in
                if isEdit { next = data.cards.first { $0.id == card.id } } else { remove(card) }
                opened = nil
            }
        }
        .sheet(item: $editing) { (card: WalletCard) in
            WalletCardForm(facts: facts, data: data, card: card) { (made: WalletCard) in
                guard let index = data.cards.firstIndex(where: { $0.id == made.id }) else { return }
                withAnimation(.snappy) { data.cards[index] = made }
            }
        }
        .sheet(isPresented: $isAdding) {
            WalletCardForm(facts: facts, data: data, card: nil) { (made: WalletCard) in
                withAnimation(.spring(duration: 0.5, bounce: 0.25)) { data.cards.append(made) }
            }
        }
        .sensoryFeedback(.success, trigger: data.cards.count) { (old: Int, new: Int) in new > old }
    }

    /// Empilées comme dans un portefeuille. En très grand texte, l'une sous l'autre.
    @ViewBuilder
    private func deck(_ cards: [WalletCard]) -> some View {
        if !cards.isEmpty {
            VStack(spacing: typeSize.isAccessibilitySize ? Theme.Spacing.s : WalletCardFace.band - WalletCardFace.height) {
                ForEach(cards) { (card: WalletCard) in
                    Button { open(card) } label: { WalletCardFace(card: card) }
                        .buttonStyle(.pltTap)
                        .accessibilityLabel("Carte \(card.name)")
                        .accessibilityHint("Montrer le code")
                        .contextMenu {
                            Button { editing = card } label: { Label("Modifier", systemImage: "pencil") }
                            Button(role: .destructive) { remove(card) } label: { Label("Supprimer", systemImage: "trash") }
                        }
                }
            }
        }
    }

    private func open(_ card: WalletCard) {
        data = WalletCards.used(card.id, in: data, facts: facts, now: Date())
        opened = data.cards.first { $0.id == card.id }
    }

    private func remove(_ card: WalletCard) {
        guard let index = data.cards.firstIndex(where: { $0.id == card.id }) else { return }
        let old: WalletCard = data.cards[index]
        withAnimation(.snappy) { _ = data.cards.remove(at: index) }
        undoCenter?.register(message: "Carte \(old.name) supprimée") { $data.undo { $0.cards.insert(old, at: min(index, $0.cards.count)) } }
    }
}

// MARK: À la caisse

/// Le code en grand, l'écran à fond le temps de le montrer.
struct WalletCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let card: WalletCard
    /// Vrai : modifier. Faux : supprimer. Nil : une carte juste montrée.
    var change: ((Bool) -> Void)? = nil
    @State private var before: CGFloat? = nil

    var body: some View {
        NavigationStack {
            PLTScreen(title: card.name) { WalletFlip(card: card) }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                    if let change = change {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                Button { change(true) } label: { Label("Modifier", systemImage: "pencil") }
                                Button(role: .destructive) { change(false) } label: { Label("Supprimer", systemImage: "trash") }
                            } label: { Image(systemName: "ellipsis.circle") }
                                .accessibilityLabel("Options de la carte")
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .onAppear { shine(true) }
        .onDisappear { shine(false) }
        .onChange(of: phase) { (_: ScenePhase, now: ScenePhase) in shine(now == .active) }
    }

    /// Un écran sombre ne se scanne pas. La luminosité d'avant revient en partant.
    private func shine(_ isOn: Bool) {
        if isOn {
            if before == nil { before = UIScreen.main.brightness }
            UIScreen.main.brightness = 1
        } else if let old = before {
            UIScreen.main.brightness = old
            before = nil
        }
    }
}

/// Dans la liste de courses, au magasin : la carte à un toucher.
struct WalletHereButton: View {
    @State private var opened: WalletCard? = nil

    var body: some View {
        FactsReader { (facts: AppFacts) in
            if WalletCards.shop(facts) != nil, let card = WalletCards.here(WalletCardsData.load(), facts: facts) {
                Button {
                    WalletCards.used(card.id, in: WalletCardsData.load(), facts: facts, now: Date()).save()
                    opened = card
                } label: { Label("Ta carte \(card.name)", systemImage: card.kind.isSquare ? "qrcode" : "barcode") }
                    .buttonStyle(.pltSecondary)
            }
        }
        .sheet(item: $opened) { (card: WalletCard) in WalletCodeSheet(card: card) }
    }
}
