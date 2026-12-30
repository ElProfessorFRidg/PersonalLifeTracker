import SwiftUI

/// Briques communes aux écrans de fonctions : phrase d'état, tuile, point de couleur, réglages en feuille.

/// Tête d'un écran sans chiffre : l'état en quelques mots (« Rien de bloqué »).
struct ToolHeadline: View {
    private let text: String

    init(_ text: String) { self.text = DonneesText.kept(DonneesText.label(text)) }

    var body: some View {
        Text(text)
            .font(.system(.largeTitle, design: .rounded).weight(.bold))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Chiffre d'une carte, plus petit que celui de la tête d'écran.
struct ToolFigure: View {
    @Environment(\.palette) private var palette
    private let value: String
    private let unit: String?

    init(_ value: String, unit: String? = nil) {
        self.value = value
        self.unit = unit
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            Text(value.replacingOccurrences(of: " ", with: "\u{00A0}"))
                .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let unit = unit {
                Text(unit)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Tuile : nom en gris, chiffre, unité. Se met par deux.
struct ToolTile: View {
    @Environment(\.palette) private var palette
    let label: String
    let value: String
    var unit: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            ToolFigure(value, unit: unit)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(PLTGroupBackground(color: palette.surface))
        .accessibilityElement(children: .combine)
    }
}

/// Deux tuiles côte à côte, l'une sous l'autre en très grand texte.
struct ToolPair<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout { content }
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Résultat d'une action, en une ligne.
struct ToolNote: View {
    @Environment(\.palette) private var palette
    private let text: String

    init(_ text: String) { self.text = DonneesText.kept(DonneesText.label(text)) }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Icône ronde en haut à droite d'un écran de fonction.
struct ToolBarIcon: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(label)
    }
}

/// Feuille d'un écran de fonction. « Terminé » pour des réglages déjà gardés, « Annuler » pour une saisie.
struct ToolSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    private let title: String
    private let close: String
    private let content: Content

    init(_ title: String, close: String = "Terminé", @ViewBuilder content: () -> Content) {
        self.title = title
        self.close = close
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: title) { content }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(close) { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(Theme.Radius.sheet)
    }
}

private struct ToolSettingsModifier<Settings: View>: ViewModifier {
    @State private var isShown: Bool = false
    let title: String
    let settings: () -> Settings

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolBarIcon(systemName: "slider.horizontal.3", label: title) { isShown = true }
                }
            }
            .sheet(isPresented: $isShown) {
                ToolSheet(title) { settings() }
            }
    }
}

extension View {
    /// Réglages d'une fonction : une icône en haut à droite ouvre une feuille.
    func toolSettings<Settings: View>(_ title: String = "Réglages", @ViewBuilder _ settings: @escaping () -> Settings) -> some View {
        return modifier(ToolSettingsModifier(title: title, settings: settings))
    }
}

/// Champ de recherche en haut d'écran.
struct ToolSearchField: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let placeholder: String
    /// Des phrases que la recherche comprend : elles passent l'une après l'autre dans le champ vide.
    var examples: [String] = []
    @Binding var query: String
    /// Change : le clavier s'ouvre.
    var call: Int = 0
    var onTyping: (Bool) -> Void = { _ in }
    @FocusState private var isTyping: Bool
    /// Le dernier appel déjà suivi : la barre peut apparaître après lui.
    @State private var answered: Int = 0
    /// 0 : le texte habituel.
    @State private var turn: Int = 0

    private var isRolling: Bool { return !examples.isEmpty && !reducesMotion && !reducesAnimations }

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            PLTTextField(isRolling ? "" : placeholder, text: $query)
                .accessibilityLabel(placeholder)
                .overlay(alignment: .leading) { if isRolling && query.isEmpty { rolling } }
                .focused($isTyping)
                .onChange(of: call) { (_: Int, _: Int) in answer() }
                .onAppear { answer() }
                .onChange(of: isTyping) { (_: Bool, now: Bool) in onTyping(now) }
                .foregroundStyle(palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, query.isEmpty ? Theme.Spacing.m : 0)
        .frame(minHeight: 52)
        .background(palette.surfaceRaised, in: Capsule())
        .overlay { Capsule().strokeBorder(palette.edge, lineWidth: 1).allowsHitTesting(false) }
        .task(id: isRolling && query.isEmpty) {
            guard isRolling, query.isEmpty else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                if Task.isCancelled { return }
                turn = (turn + 1) % (examples.count + 1)
            }
        }
    }

    private func answer() {
        if call == answered { return }
        answered = call
        isTyping = true
    }

    private var rolling: some View {
        let text: String = turn == 0 || turn > examples.count ? placeholder : examples[turn - 1]
        return ZStack(alignment: .leading) {
            Text(text)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .id(text)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .pltAnimation(.spring(duration: 0.5, bounce: 0.1), value: text)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Pastille ronde avec l'icône d'une fonction.
struct ToolGlyph: View {
    @Environment(\.palette) private var palette
    let moduleID: String
    var tone: PLTTone = .accent

    var body: some View {
        Image(systemName: ModuleIcons.symbol(for: moduleID))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tone.color(palette))
            .frame(width: 36, height: 36)
            .background(tone.soft(palette), in: Circle())
            .accessibilityHidden(true)
    }
}
