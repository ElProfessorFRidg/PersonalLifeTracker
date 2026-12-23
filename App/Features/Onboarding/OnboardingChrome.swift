import SwiftUI

/// Au centre de la barre du haut : le numéro de l'étape et sa progression en segments.
struct OnboardingProgressBar: View {
    @Environment(\.palette) private var palette
    let number: Int
    let total: Int

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text("Étape \(number) sur \(total)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(0..<max(total, 1), id: \.self) { (index: Int) in
                    Capsule()
                        .fill(index < number ? palette.accent : palette.fill)
                        .opacity(index == number - 1 ? 0.55 : 1)
                        .frame(height: 4)
                }
            }
        }
        .frame(width: 160)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Étape \(number) sur \(total)")
    }
}

/// Deuxième bouton d'une étape : passer, sans rien demander.
struct OnboardingSecondary {
    let title: String
    let action: () -> Void
}

/// Une étape : le symbole, une question en grand, la réponse, et un bouton principal en bas de l'écran.
struct OnboardingPage<Content: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shownAt: Date = Date()
    private let symbol: String?
    private let kind: OnboardingHero.Kind
    private let title: String
    private let lead: String?
    private let actionTitle: String
    private let isActionEnabled: Bool
    private let asksSystem: Bool
    private let secondary: OnboardingSecondary?
    private let action: () -> Void
    private let content: Content

    /// `asksSystem` : le bouton ouvre une fenêtre d'iOS, il attend que la page ait pu être lue.
    init(symbol: String? = nil, kind: OnboardingHero.Kind = .accent, title: String, lead: String? = nil,
         actionTitle: String, isActionEnabled: Bool = true, asksSystem: Bool = false,
         secondary: OnboardingSecondary? = nil, action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.symbol = symbol
        self.kind = kind
        self.title = title
        self.lead = lead
        self.actionTitle = actionTitle
        self.isActionEnabled = isActionEnabled
        self.asksSystem = asksSystem
        self.secondary = secondary
        self.action = action
        self.content = content()
    }

    var body: some View {
        // En très grand texte, la barre du bas mangerait l'écran : elle rejoint le contenu.
        let inlineBar: Bool = typeSize.isAccessibilitySize
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let symbol = symbol { OnboardingHero(symbol: symbol, kind: kind) }
                OnboardingTitle(title: title, lead: lead)
                content
                if inlineBar { buttons }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !inlineBar { PLTActionBar { buttons } }
        }
        .background(palette.background.ignoresSafeArea())
        .onAppear { shownAt = Date() }
        .onChange(of: title) { (_: String, _: String) in shownAt = Date() }
    }

    private var buttons: some View {
        VStack(spacing: Theme.Spacing.s) {
            Button(actionTitle) { act() }
                .buttonStyle(.pltPrimary)
                .disabled(!isActionEnabled)
            if let secondary = secondary {
                Button(secondary.title, action: secondary.action)
                    .buttonStyle(.pltSecondary)
                    .disabled(!isActionEnabled)
            }
        }
    }

    private func act() {
        if asksSystem && !OnboardingFlow.canAsk(shownAt: shownAt, now: Date()) { return }
        action()
    }
}

extension OnboardingPage where Content == EmptyView {
    init(symbol: String? = nil, kind: OnboardingHero.Kind = .accent, title: String, lead: String? = nil,
         actionTitle: String, isActionEnabled: Bool = true, asksSystem: Bool = false,
         secondary: OnboardingSecondary? = nil, action: @escaping () -> Void) {
        self.init(symbol: symbol, kind: kind, title: title, lead: lead, actionTitle: actionTitle,
                  isActionEnabled: isActionEnabled, asksSystem: asksSystem, secondary: secondary,
                  action: action, content: { EmptyView() })
    }
}

/// Grande tuile arrondie avec un symbole, en haut des étapes.
struct OnboardingHero: View {
    enum Kind {
        case accent
        case ok
        case warning
        case error
    }

    @Environment(\.palette) private var palette
    let symbol: String
    let kind: Kind

    private var foreground: Color {
        switch kind {
        case .accent: return palette.accent
        case .ok: return palette.success
        case .warning: return palette.warning
        case .error: return palette.danger
        }
    }

    private var background: Color {
        switch kind {
        case .accent, .ok: return palette.accentSoft
        case .warning: return palette.warningSoft
        case .error: return palette.dangerSoft
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 44, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: 104, height: 104)
            .background(background, in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// La question de l'étape, et une précision quand elle est nécessaire.
struct OnboardingTitle: View {
    @Environment(\.palette) private var palette
    let title: String
    var lead: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(title)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let lead = lead {
                Text(lead)
                    .font(.body)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
