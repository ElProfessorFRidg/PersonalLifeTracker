import SwiftUI

private struct PLTBandKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    /// Vrai directement dans un écran : les groupes vont d'un bord à l'autre, sans coins arrondis.
    /// Faux dans un groupe, une grille ou une feuille à soi : bloc arrondi classique.
    var pltBand: Bool {
        get { return self[PLTBandKey.self] }
        set { self[PLTBandKey.self] = newValue }
    }
}

struct PLTGroupBackground: ViewModifier {
    @Environment(\.pltBand) private var isBand
    let color: Color

    func body(content: Content) -> some View {
        content
            .environment(\.pltBand, false)
            // En bande, le groupe déborde des marges de l'écran ; son contenu reste aligné sur les titres.
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: isBand ? 0 : Theme.Radius.group, style: .continuous))
            .padding(.horizontal, isBand ? -Theme.Spacing.m : 0)
    }
}

/// Carte à fond de surface. `isNow: true` : aplat fort dans la couleur de `tone` (une seule par écran). `raised` : élément mis en avant.
struct PLTCard<Content: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltDensity) private var density

    private let isNow: Bool
    private let raised: Bool
    private let tone: PLTTone
    private let content: Content

    init(isNow: Bool = false, tone: PLTTone = .work, raised: Bool = false, @ViewBuilder content: () -> Content) {
        self.isNow = isNow
        self.tone = tone
        self.raised = raised
        self.content = content()
    }

    private var background: Color {
        if isNow { return PLTHeroColors(tone: tone, palette: palette).base }
        return raised ? palette.surfaceRaised : palette.surface
    }

    var body: some View {
        let padding: CGFloat = density == .compact ? Theme.Spacing.s + Theme.Spacing.xs : Theme.Spacing.m
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, padding)
        .padding(.horizontal, Theme.Spacing.m)
        .buttonStyle(PLTTextButtonStyle(onAccent: isNow))
        .foregroundStyle(isNow ? palette.heroOn : palette.textPrimary)
        .environment(\.pltHeroTone, isNow ? tone : nil)
        .modifier(PLTGroupBackground(color: background))
    }
}

/// Conteneur de lignes PLTRow collées, sur un même fond.
struct PLTListGroup<Content: View>: View {
    @Environment(\.palette) private var palette
    private let raised: Bool
    private let content: Content

    init(raised: Bool = false, @ViewBuilder content: () -> Content) {
        self.raised = raised
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(PLTGroupBackground(color: raised ? palette.surfaceRaised : palette.surface))
    }
}

/// Titre de section (h2), avec un lien optionnel à droite.
struct PLTSectionHeader: View {
    @Environment(\.palette) private var palette
    private let title: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    init(title: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Spacing.s)
            if let actionTitle = actionTitle, let action = action {
                Button(actionTitle, action: action)
                    .font(.subheadline)
                    .frame(minHeight: 44)
            }
        }
    }
}

/// Fond d'écran + défilement + marges latérales + titre de navigation. Les écrans de contenu s'appuient dessus.
struct PLTScreen<Content: View>: View {
    @Environment(\.palette) private var palette
    private let title: String
    private let hidesNavigationBar: Bool
    private let content: Content

    /// `hidesNavigationBar: true` pour les onglets racine : ils dessinent leur propre `PLTRootHeader`.
    init(title: String, hidesNavigationBar: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.hidesNavigationBar = hidesNavigationBar
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                content
            }
            .environment(\.pltBand, true)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(hidesNavigationBar ? .hidden : .automatic, for: .navigationBar)
    }
}
