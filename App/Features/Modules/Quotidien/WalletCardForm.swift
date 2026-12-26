import SwiftUI

/// Une carte à ranger ou à corriger : le code d'abord, par la caméra, une image ou au clavier.
struct WalletCardForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    let facts: AppFacts
    let data: WalletCardsData
    let card: WalletCard?
    let save: (WalletCard) -> Void

    @State private var name: String
    @State private var code: String
    @State private var kind: CardCodeKind?
    @State private var color: Int
    @State private var isScanning: Bool = false
    @State private var isReading: Bool = false
    @State private var problem: String? = nil
    @State private var isRefused: Bool = false
    @State private var reads: Int = 0

    init(facts: AppFacts, data: WalletCardsData, card: WalletCard?, save: @escaping (WalletCard) -> Void) {
        self.facts = facts
        self.data = data
        self.card = card
        self.save = save
        _name = State(initialValue: card?.name ?? "")
        _code = State(initialValue: card?.code ?? "")
        _kind = State(initialValue: card?.kind)
        _color = State(initialValue: card?.color ?? data.cards.count % WalletCards.colors.count)
    }

    /// Le magasin où tu es se propose en grisé.
    private var known: String? { return card == nil ? WalletCards.shops(data, facts: facts).first { $0.id == WalletCards.shop(facts)?.id }?.name : nil }

    private var made: WalletCard? {
        let title: String = name.trimmingCharacters(in: .whitespaces).isEmpty ? known ?? "" : name
        guard var next = WalletCards.card(name: title, code: code, kind: kind, at: WalletCards.shop(facts), count: data.cards.count) else { return nil }
        next.color = color
        if let old = card {
            next.id = old.id
            next.uses = old.uses
            next.lastUsed = old.lastUsed
            next.placeID = old.placeID ?? next.placeID
        }
        return next
    }

    var body: some View {
        let next: WalletCard? = made
        NavigationStack {
            PLTScreen(title: card == nil ? "Nouvelle carte" : "Modifier la carte") {
                if let next = next { WalletCodePlate(card: next).transition(.scale(scale: 0.95).combined(with: .opacity)) }
                if card == nil { sources }
                if let problem = problem {
                    PLTBanner(kind: .warning, title: problem, actionTitle: isRefused ? "Ouvrir les réglages" : nil, action: isRefused ? { openSettings() } : nil)
                }
                fields
                colors
                Button(card == nil ? "Ranger la carte" : "Enregistrer") {
                    guard let next = next else { return }
                    save(next)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(next == nil)
            }
            .pltAnimation(.snappy(duration: 0.25), value: next == nil)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
        .sensoryFeedback(.success, trigger: reads)
        .fullScreenCover(isPresented: $isScanning) {
            CodeScanner { (read: ReadCode) in
                isScanning = false
                take(read)
            }
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                Button { isScanning = false } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(Color.white)
                        .frame(width: 48, height: 48)
                        .background(Color.black.opacity(0.6), in: Circle())
                }
                .buttonStyle(.pltTap)
                .padding(Theme.Spacing.m)
                .accessibilityLabel("Fermer la caméra")
            }
        }
    }

    // MARK: Le code

    private var sources: some View {
        VStack(spacing: Theme.Spacing.s) {
            if CodeScanner.isSupported {
                Button { scan() } label: { Label(code.isEmpty ? "Scanner la carte" : "Scanner à nouveau", systemImage: "barcode.viewfinder") }
                    .buttonStyle(.pltSecondary)
            }
            CodePhotoButton(isBusy: isReading) { (images: [UIImage]) in read(images) }
        }
    }

    private func scan() {
        problem = nil
        Task { @MainActor in
            let isAllowed: Bool = await CodeScanner.isAllowed()
            isRefused = !isAllowed
            if isAllowed { isScanning = true } else { problem = "Caméra refusée" }
        }
    }

    private func read(_ images: [UIImage]) {
        problem = nil
        isRefused = false
        isReading = true
        Task { @MainActor in
            let found: ReadCode? = await CodeReading.find(in: images)
            isReading = false
            if let found = found { take(found) } else { problem = "Aucun code sur cette image" }
        }
    }

    private func take(_ read: ReadCode) {
        guard read.kind.isStriped ? Barcodes.widths(read.text, kind: read.kind) != nil : WalletCodePlate.image(read.text, kind: read.kind) != nil else {
            problem = "Ce code ne peut pas être recopié"
            return
        }
        problem = nil
        code = read.text
        kind = read.kind
        reads += 1
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: Le reste

    private var fields: some View {
        let shops: [String] = card == nil && name.isEmpty ? Array(WalletCards.shops(data, facts: facts).map { $0.name }.prefix(4)) : []
        return PLTCard {
            PLTTextField(known ?? "Nom du magasin", text: $name)
                .textFieldStyle(.plt)
                .submitLabel(.done)
                .accessibilityLabel("Nom de la carte")
            if !shops.isEmpty {
                DOFlowLayout {
                    ForEach(shops, id: \.self) { (shop: String) in
                        Button { name = shop } label: {
                            Text(shop)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                                .padding(.horizontal, Theme.Spacing.m)
                                .padding(.vertical, Theme.Spacing.xs)
                                .frame(minHeight: 44)
                                .background(palette.fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.pltTap)
                    }
                }
            }
            PLTTextField("Numéro de la carte", text: Binding(get: { code }, set: { (text: String) in
                // Corrigé à la main, le type lu ne vaut plus.
                if text != code { kind = nil }
                code = text
            }))
                .textFieldStyle(.plt)
                .keyboardType(.asciiCapable)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .accessibilityLabel("Numéro de la carte")
        }
    }

    private var colors: some View {
        // Toutes sur une ligne, même sur un petit iPhone.
        HStack(spacing: 0) {
            ForEach(Array(WalletCards.colors.indices), id: \.self) { (index: Int) in
                Button { color = index } label: {
                    Circle()
                        .fill(Color(hex: WalletCards.colors[index]))
                        .overlay { if index == color { Image(systemName: "checkmark").font(.headline).foregroundStyle(Color.white) } }
                        .overlay { Circle().strokeBorder(palette.edge, lineWidth: 1) }
                        .frame(maxWidth: 38)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.horizontal, 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Couleur \(index + 1)")
                .accessibilityAddTraits(index == color ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: color)
    }
}
