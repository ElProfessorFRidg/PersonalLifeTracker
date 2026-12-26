import SwiftUI

/// Fond commun des groupes : bloc arrondi, plus clair que l'écran, avec un liseré qui prend la lumière en haut.
struct PLTGroupBackground: ViewModifier {
    @Environment(\.palette) private var palette
    let top: Color
    let bottom: Color

    init(color: Color) {
        self.top = color
        self.bottom = color
    }

    init(top: Color, bottom: Color) {
        self.top = top
        self.bottom = bottom
    }

    func body(content: Content) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous)
        let light: LinearGradient = LinearGradient(colors: [palette.edge, palette.edge.opacity(0.25)], startPoint: .top, endPoint: .bottom)
        return content
            .environment(\.pltOnSurface, true)
            .background(LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(shape)
            .overlay { shape.strokeBorder(light, lineWidth: 1).allowsHitTesting(false) }
            .pltRise()
    }
}

/// Carte arrondie. `isNow: true` : teintée dans la couleur de `tone` (une seule par écran). `raised` : élément mis en avant.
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

    private var top: Color {
        if isNow { return PLTHeroColors(tone: tone, palette: palette).well }
        return raised ? palette.surfaceRaised : palette.surface
    }

    private var bottom: Color {
        if isNow { return PLTHeroColors(tone: tone, palette: palette).base }
        return raised ? palette.surfaceRaised : palette.surface
    }

    var body: some View {
        let padding: CGFloat = density == .compact ? Theme.Spacing.s + Theme.Spacing.xs : 18
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, padding)
        .padding(.horizontal, 20)
        .buttonStyle(PLTTextButtonStyle(onAccent: isNow))
        .foregroundStyle(isNow ? palette.heroOn : palette.textPrimary)
        .environment(\.pltHeroTone, isNow ? tone : nil)
        .modifier(PLTGroupBackground(top: top, bottom: bottom))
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
    private let value: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    init(title: String, value: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.value = value
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Spacing.s)
            if let value = value {
                Text(DonneesText.glued(value))
                    .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            if let actionTitle = actionTitle, let action = action {
                Button(actionTitle, action: action)
                    .buttonStyle(PLTTextButtonStyle())
            }
        }
    }
}

/// Bande sous l'heure et la batterie : ce qui défile s'efface juste avant, au lieu de passer dessous ou d'être coupé net.
struct PLTTopStrip: View {
    let color: Color

    var body: some View {
        color
            .frame(height: 1)
            .background(color.ignoresSafeArea(edges: .top))
            .overlay(alignment: .top) {
                LinearGradient(colors: [color, color.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 12)
                    .offset(y: 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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

    /// Un onglet dessine sa propre tête : son fond reste uni.
    private var top: Color { return hidesNavigationBar ? palette.background : palette.heroNeutral }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                content
                PLTRelated()
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            if hidesNavigationBar { PLTTopStrip(color: palette.background) }
        }
        .background {
            // Le même haut d'écran que les pages à grand chiffre, pour que passer de l'une à l'autre ne change pas l'ambiance.
            LinearGradient(stops: [Gradient.Stop(color: top, location: 0), Gradient.Stop(color: palette.background, location: 0.5)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .background(SwipeSupport())
        .modifier(PLTStill())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(hidesNavigationBar ? .hidden : .automatic, for: .navigationBar)
    }
}
