import SwiftUI

/// Page d'une fonction : la réponse en grand en tête, le calcul dessous, les réglages dans une feuille ouverte par une icône.
struct FonctionPage<Hero: View, Content: View, Options: View>: View {
    @State private var showsSettings: Bool = false
    private let title: String
    private let hero: Hero
    private let content: Content
    private let settings: () -> Options

    init(title: String, @ViewBuilder hero: () -> Hero, @ViewBuilder content: () -> Content,
         @ViewBuilder settings: @escaping () -> Options) {
        self.title = title
        self.hero = hero()
        self.content = content()
        self.settings = settings
    }

    private var hasSettings: Bool { return Options.self != EmptyView.self }

    var body: some View {
        PLTHeroScreen(title: title, hero: { hero }, content: { content })
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if hasSettings {
                        Button {
                            showsSettings = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Réglages de \(title)")
                    }
                }
            }
            .sheet(isPresented: $showsSettings) {
                NavigationStack {
                    PLTScreen(title: "Réglages") {
                        settings()
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("OK") { showsSettings = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
    }
}

extension FonctionPage where Options == EmptyView {
    init(title: String, @ViewBuilder hero: () -> Hero, @ViewBuilder content: () -> Content) {
        self.init(title: title, hero: hero, content: content, settings: { EmptyView() })
    }
}

/// La réponse d'une fonction : libellé, très grand chiffre, précision, et une alerte ambre s'il y en a une.
struct ReponseHero: View {
    @Environment(\.palette) private var palette
    let label: String
    let value: String
    var note: String? = nil
    var alert: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            PLTHeroCaption(label)
            GrandChiffre(value)
            if let note = note { PLTHeroCaption(note) }
            if let alert = alert {
                Text(alert)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(palette.heroOver)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Chiffre géant : les nombres en gras arrondi, les unités (h, min, €, ≈) plus petites et en gris.
struct GrandChiffre: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var heroTone
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1
    private let value: String
    private let size: CGFloat

    init(_ value: String, size: CGFloat = 64) {
        self.value = value
        self.size = size
    }

    private var parts: [String] {
        return value.replacingOccurrences(of: "\u{00A0}", with: " ").split(separator: " ").map { String($0) }
    }

    private static func isFigure(_ part: String) -> Bool {
        return part.contains(where: { (c: Character) -> Bool in c.isNumber || c == "•" })
    }

    private var composed: Text {
        let words: [String] = parts
        let hasFigure: Bool = words.contains(where: { GrandChiffre.isFigure($0) })
        // Une réponse en toutes lettres (« Aucun ») reste plus petite qu'un chiffre.
        let points: CGFloat = min(size * scale, 96) * (hasFigure ? 1 : 0.55)
        let big: Font = Font.system(size: points, weight: .bold, design: .rounded).monospacedDigit()
        let small: Font = Font.system(size: points * 0.46, weight: .semibold, design: .rounded)
        let ink: Color = heroTone == nil ? palette.textPrimary : palette.heroOn
        let unit: Color = heroTone.map { PLTHeroColors(tone: $0, palette: palette).secondary } ?? palette.textSecondary
        var text: Text = Text(verbatim: "")
        for (index, word) in words.enumerated() {
            let isBig: Bool = !hasFigure || GrandChiffre.isFigure(word)
            // Un chiffre et son unité restent ensemble, une phrase peut passer à la ligne.
            // En toutes lettres, l'arrondi gras resserre trop l'espace : les mots se collent.
            if index > 0 { text = text + (hasFigure ? Text(verbatim: "\u{00A0}").font(small) : Text(verbatim: " ").font(big).kerning(points * 0.1)) }
            let piece: Text = Text(verbatim: word)
                .font(isBig ? big : small)
                .foregroundColor(isBig ? ink : unit)
            text = text + piece
        }
        return text
    }

    var body: some View {
        composed
            .contentTransition(.numericText())
            .lineLimit(value.contains(where: { $0.isNumber || $0 == "•" }) ? 1 : 3)
            .minimumScaleFactor(0.45)
            .accessibilityLabel(value)
    }
}

/// Titre de carte et contenu, sans carte dans une carte.
struct CarteTitre<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        PLTCard {
            Text(title)
                .font(.system(.headline, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}
