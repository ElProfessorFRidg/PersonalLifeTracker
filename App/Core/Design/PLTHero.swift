import SwiftUI

/// Couleurs d'un bandeau, selon l'activité en cours.
struct PLTHeroColors {
    let base: Color
    let secondary: Color
    let well: Color
    let fill: Color

    init(tone: PLTTone, palette p: Palette) {
        switch tone {
        case .work:
            base = p.heroWork; secondary = p.heroWorkOn2; well = p.heroWorkWell; fill = p.heroWorkFill
        case .study:
            base = p.heroStudy; secondary = p.heroStudyOn2; well = p.heroStudyWell; fill = p.heroStudyFill
        case .errand:
            base = p.heroErrand; secondary = p.heroErrandOn2; well = p.heroErrandWell; fill = p.heroErrandFill
        case .accent, .danger, .neutral:
            base = p.heroNeutral; secondary = p.heroNeutralOn2; well = p.heroNeutralWell; fill = p.heroNeutralFill
        }
    }
}

private struct PLTHeroToneKey: EnvironmentKey {
    static let defaultValue: PLTTone? = nil
}

extension EnvironmentValues {
    /// Tonalité du bandeau qui contient la vue, nil hors bandeau. Les jauges et boutons s'y adaptent seuls.
    var pltHeroTone: PLTTone? {
        get { return self[PLTHeroToneKey.self] }
        set { self[PLTHeroToneKey.self] = newValue }
    }
}

/// Tête d'écran : la réponse en grand, posée sur l'ambiance de l'activité. Une seule par écran, jamais dans une carte.
struct PLTHero<Content: View>: View {
    @Environment(\.palette) private var palette
    private let tone: PLTTone
    private let content: Content

    init(tone: PLTTone = .neutral, @ViewBuilder content: () -> Content) {
        self.tone = tone
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.m)
        .buttonStyle(PLTHeroButtonStyle(tone: tone))
        .foregroundStyle(palette.heroOn)
        .environment(\.pltHeroTone, tone)
    }
}

/// Texte secondaire d'un bandeau (hors bandeau : texte secondaire normal).
struct PLTHeroCaption: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var tone
    private let text: String

    init(_ text: String) { self.text = DonneesText.kept(DonneesText.label(text)) }

    var body: some View {
        Text(text)
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(tone.map { PLTHeroColors(tone: $0, palette: palette).secondary } ?? palette.textSecondary)
    }
}

/// Très grand chiffre d'un bandeau, avec un complément plus petit (« / 13 h », « net »). Suit la taille de texte du téléphone.
struct PLTHeroFigure: View {
    enum Size {
        case timer
        case figure
    }

    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 72
    @ScaledMetric(relativeTo: .largeTitle) private var figureSize: CGFloat = 54
    private let value: String
    private let suffix: String?
    private let size: Size

    init(_ value: String, suffix: String? = nil, size: Size = .figure) {
        self.value = value
        self.suffix = suffix
        self.size = size
    }

    var body: some View {
        // Une réponse en mots se lit comme un titre ; seuls les chiffres prennent la grande taille.
        let isWords: Bool = value.rangeOfCharacter(from: .decimalDigits) == nil
        let points: CGFloat = isWords ? min(figureSize * 0.63, 60) : min(size == .timer ? timerSize : figureSize, 96)
        // Un complément long passe dessous en très grand texte, sinon il se coupe (« étapes dans Ra… »).
        let isStacked: Bool = typeSize.isAccessibilitySize && (suffix?.count ?? 0) > 10
        let layout: AnyLayout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.s))
        return layout {
            Text(isWords ? Self.spaced(value, by: points * 0.1) : AttributedString(value.replacingOccurrences(of: " ", with: "\u{00A0}")))
                .font(isWords ? .system(size: points, weight: .bold, design: .rounded)
                              : .system(size: points, weight: .bold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                // Le chrono change chaque seconde : lui ne roule pas.
                .pltAnimation(value: size == .timer ? "" : value)
                .lineLimit(isWords ? 2 : 1)
                .minimumScaleFactor(0.5)
            if let suffix = suffix {
                Text(isStacked ? suffix : suffix.replacingOccurrences(of: " ", with: "\u{00A0}"))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(tone.map { PLTHeroColors(tone: $0, palette: palette).secondary } ?? palette.textSecondary)
                    .lineLimit(isStacked ? 2 : 1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// L'arrondi gras resserre trop les espaces à cette taille : les mots se collent.
    private static func spaced(_ text: String, by width: CGFloat) -> AttributedString {
        var result = AttributedString()
        for (index, word) in text.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
            if index > 0 {
                var space = AttributedString(" ")
                space.swiftUI.kern = width
                result += space
            }
            result += AttributedString(String(word))
        }
        return result
    }
}

/// Bouton pilule d'une tête d'écran. `isPrimary` : plein, dans la couleur vive de l'activité.
struct PLTHeroButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    let tone: PLTTone
    /// L'action principale du bandeau (« Arrêter ») : pilule pleine.
    var isPrimary: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isPrimary ? palette.onVivid : palette.heroOn)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, Theme.Spacing.s)
            .background(isPrimary ? PLTHeroColors(tone: tone, palette: palette).fill : PLTHeroColors(tone: tone, palette: palette).well,
                        in: Capsule())
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
            .pltAnimation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// Bouton rond d'une tête d'écran (44 pt).
struct PLTHeroIcon: View {
    @Environment(\.palette) private var palette
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(palette.heroOn)
            .frame(width: 44, height: 44)
            .background(palette.surfaceRaised, in: Circle())
            .overlay { Circle().strokeBorder(palette.edge, lineWidth: 1) }
            .contentShape(Circle())
    }
}

private struct PLTBackdropKey: EnvironmentKey {
    static let defaultValue: AnyView? = nil
}

extension EnvironmentValues {
    /// Décor animé entre le fond et le contenu d'un onglet : il ne passe jamais devant un texte ou un bouton.
    var pltBackdrop: AnyView? {
        get { return self[PLTBackdropKey.self] }
        set { self[PLTBackdropKey.self] = newValue }
    }
}

private struct PLTOpenedPartKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// La partie de l'écran demandée (« Bac en approche » dans Mode examens) : l'écran s'ouvre dessus.
    var pltOpenedPart: String? {
        get { return self[PLTOpenedPartKey.self] }
        set { self[PLTOpenedPartKey.self] = newValue }
    }
}

/// Descend jusqu'à la partie demandée, une fois l'écran posé.
private struct PLTPartOpening: ViewModifier {
    @Environment(\.pltOpenedPart) private var part
    @State private var isDone: Bool = false
    let proxy: ScrollViewProxy

    func body(content: Content) -> some View {
        content.task {
            guard let part = part, !isDone else { return }
            isDone = true
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.smooth) { proxy.scrollTo(part, anchor: .top) }
        }
    }
}

/// Écran avec tête : l'ambiance de l'activité fond vers le noir, contenu en cartes, barre d'action en bas.
/// `isRoot` pour un onglet (pas de barre de navigation, le bandeau porte le titre) ; sinon la barre prend la couleur de l'ambiance.
struct PLTHeroScreen<Hero: View, Content: View, Bar: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pltBackdrop) private var backdrop
    private let title: String
    private let isRoot: Bool
    private let tone: PLTTone
    private let hero: Hero
    private let content: Content
    private let bar: Bar

    init(title: String, isRoot: Bool = false, tone: PLTTone = .neutral,
         @ViewBuilder hero: () -> Hero, @ViewBuilder content: () -> Content, @ViewBuilder bar: () -> Bar) {
        self.title = title
        self.isRoot = isRoot
        self.tone = tone
        self.hero = hero()
        self.content = content()
        self.bar = bar()
    }

    private var hasBar: Bool { return Bar.self != EmptyView.self }

    var body: some View {
        let base: Color = PLTHeroColors(tone: tone, palette: palette).base
        // En très grand texte, la barre du bas mangerait l'écran : elle rejoint le contenu.
        let inlineBar: Bool = typeSize.isAccessibilitySize
        return ScrollViewReader { (proxy: ScrollViewProxy) in
            page(base: base, inlineBar: inlineBar).modifier(PLTPartOpening(proxy: proxy))
        }
    }

    private func page(base: Color, inlineBar: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PLTHero(tone: tone) { hero }
                if hasBar && inlineBar {
                    // Dans le contenu, pas de fondu derrière : il ferait une bande sur la couleur du haut.
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) { bar }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.m)
                }
                VStack(alignment: .leading, spacing: 20) {
                    content
                    PLTRelated()
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.l)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            if isRoot { PLTTopStrip(color: base) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasBar && !inlineBar { PLTActionBar { bar } }
        }
        .background { if isRoot, let backdrop = backdrop { backdrop } }
        .background {
            // Le haut de l'écran dit l'état : vert au taf, rose en cours, bleu aux courses, neutre sinon.
            LinearGradient(stops: [Gradient.Stop(color: base, location: 0), Gradient.Stop(color: palette.background, location: 0.5)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
        .background(SwipeSupport())
        .modifier(PLTStill())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isRoot ? .hidden : .automatic, for: .navigationBar)
        .toolbarBackground(base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

extension PLTHeroScreen where Bar == EmptyView {
    init(title: String, isRoot: Bool = false, tone: PLTTone = .neutral,
         @ViewBuilder hero: () -> Hero, @ViewBuilder content: () -> Content) {
        self.init(title: title, isRoot: isRoot, tone: tone, hero: hero, content: content, bar: { EmptyView() })
    }
}

/// Barre d'action du bas, sous le pouce. Le message « Annuler » se pose au-dessus.
struct PLTActionBar<Content: View>: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var barID: UUID = UUID()
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
        .background {
            // Le contenu s'efface sous les boutons au lieu de buter sur une barre.
            // Fondu fini avant le premier bouton, même quand il y en a deux : un bouton éteint laissait voir la liste.
            VStack(spacing: 0) {
                LinearGradient(colors: [palette.background.opacity(0), palette.background], startPoint: .top, endPoint: .bottom)
                    .frame(height: Theme.Spacing.m)
                palette.background
            }
                // Jusqu'au bord de l'écran : sinon le contenu réapparaît sous les boutons.
                .ignoresSafeArea(.container, edges: .bottom)
                .allowsHitTesting(false)
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { undoCenter?.setBar(barID, height: proxy.size.height) }
                    .onChange(of: proxy.size.height) { (_: CGFloat, height: CGFloat) in
                        undoCenter?.setBar(barID, height: height)
                    }
            }
        }
        .onDisappear { undoCenter?.setBar(barID, height: nil) }
    }
}
