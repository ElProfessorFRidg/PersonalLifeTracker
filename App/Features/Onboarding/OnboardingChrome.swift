import SwiftUI

/// Barre de progression en segments : étapes faites et courante en accent, le reste en fond neutre.
struct OnboardingProgressBar: View {
    @Environment(\.palette) private var palette
    let number: Int
    let total: Int

    var body: some View {
        HStack(spacing: Theme.Spacing.s - 2) {
            ForEach(0..<max(total, 1), id: \.self) { index in
                Capsule()
                    .fill(index < number ? palette.accent : palette.fill)
                    .opacity(index == number - 1 ? 0.55 : 1)
                    .frame(height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Étape \(number) sur \(total)")
    }
}

/// Une étape : le symbole, une question en grand, la réponse, et un seul bouton en bas de l'écran.
struct OnboardingPage<Content: View>: View {
    @Environment(\.palette) private var palette
    private let symbol: String?
    private let kind: OnboardingHero.Kind
    private let title: String
    private let lead: String?
    private let actionTitle: String
    private let isActionEnabled: Bool
    private let action: () -> Void
    private let content: Content

    init(symbol: String? = nil, kind: OnboardingHero.Kind = .accent, title: String, lead: String? = nil,
         actionTitle: String, isActionEnabled: Bool = true, action: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.symbol = symbol
        self.kind = kind
        self.title = title
        self.lead = lead
        self.actionTitle = actionTitle
        self.isActionEnabled = isActionEnabled
        self.action = action
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let symbol = symbol { OnboardingHero(symbol: symbol, kind: kind) }
                OnboardingTitle(title: title, lead: lead)
                content
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(actionTitle, action: action)
                .buttonStyle(.pltPrimary)
                .disabled(!isActionEnabled)
                .padding(Theme.Spacing.m)
                .background(palette.background)
        }
    }
}

extension OnboardingPage where Content == EmptyView {
    init(symbol: String? = nil, kind: OnboardingHero.Kind = .accent, title: String, lead: String? = nil,
         actionTitle: String, isActionEnabled: Bool = true, action: @escaping () -> Void) {
        self.init(symbol: symbol, kind: kind, title: title, lead: lead, actionTitle: actionTitle,
                  isActionEnabled: isActionEnabled, action: action, content: { EmptyView() })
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
