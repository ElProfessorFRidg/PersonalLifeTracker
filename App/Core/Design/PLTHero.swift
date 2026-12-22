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

/// Bandeau pleine largeur en haut d'un écran, dans la couleur de l'activité. Un seul par écran.
struct PLTHero<Content: View>: View {
    @Environment(\.palette) private var palette
    private let tone: PLTTone
    private let content: Content

    init(tone: PLTTone = .neutral, @ViewBuilder content: () -> Content) {
        self.tone = tone
        self.content = content()
    }

    var body: some View {
        let colors: PLTHeroColors = PLTHeroColors(tone: tone, palette: palette)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.m)
        .buttonStyle(PLTHeroButtonStyle(tone: tone))
        .foregroundStyle(palette.heroOn)
        .environment(\.pltHeroTone, tone)
        .background(colors.base)
        .background(alignment: .top) {
            // Couvre la barre d'état et le rebond du défilement vers le bas.
            colors.base.frame(height: 900).offset(y: -899)
        }
    }
}

/// Texte secondaire d'un bandeau (hors bandeau : texte secondaire normal).
struct PLTHeroCaption: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var tone
    private let text: String

    init(_ text: String) { self.text = text }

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
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 68
    @ScaledMetric(relativeTo: .largeTitle) private var figureSize: CGFloat = 50
    private let value: String
    private let suffix: String?
    private let size: Size

    init(_ value: String, suffix: String? = nil, size: Size = .figure) {
        self.value = value
        self.suffix = suffix
        self.size = size
    }

    var body: some View {
        let points: CGFloat = min(size == .timer ? timerSize : figureSize, 96)
        return HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Text(value.replacingOccurrences(of: " ", with: "\u{00A0}"))
                .font(.system(size: points, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let suffix = suffix {
                Text(suffix.replacingOccurrences(of: " ", with: "\u{00A0}"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tone.map { PLTHeroColors(tone: $0, palette: palette).secondary } ?? palette.textSecondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Bouton posé sur un bandeau : puits plus foncé, texte blanc. `isPrimary` : l'inverse.
struct PLTHeroButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    let tone: PLTTone
    /// L'action principale du bandeau (« Arrêter ») : fond clair plein.
    var isPrimary: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isPrimary ? PLTHeroColors(tone: tone, palette: palette).well : palette.heroOn)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, Theme.Spacing.s)
            .background(isPrimary ? palette.heroOn : PLTHeroColors(tone: tone, palette: palette).well,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
    }
}

/// Bouton icône d'un bandeau (44 pt), sans fond.
struct PLTHeroIcon: View {
    @Environment(\.palette) private var palette
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.title3.weight(.medium))
            .foregroundStyle(palette.heroOn)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// Écran avec bandeau : bandeau pleine largeur, contenu en groupes, barre d'action en bas.
/// `isRoot` pour un onglet (pas de barre de navigation, le bandeau porte le titre) ; sinon la barre prend la couleur du bandeau.
struct PLTHeroScreen<Hero: View, Content: View, Bar: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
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
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PLTHero(tone: tone) { hero }
                if hasBar && inlineBar { PLTActionBar { bar } }
                VStack(alignment: .leading, spacing: 20) {
                    content
                }
                .environment(\.pltBand, true)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.l)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // Bande sous l'heure et la batterie : le texte qui défile ne passe jamais dessous.
            base.frame(height: isRoot ? 1 : 0).background(base.ignoresSafeArea(edges: .top))
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasBar && !inlineBar { PLTActionBar { bar } }
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isRoot ? .hidden : .automatic, for: .navigationBar)
        .toolbarBackground(base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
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
        .padding(.vertical, Theme.Spacing.s + Theme.Spacing.xs)
        .background(palette.surface)
        .overlay(alignment: .top) { palette.separator.frame(height: 0.5) }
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
