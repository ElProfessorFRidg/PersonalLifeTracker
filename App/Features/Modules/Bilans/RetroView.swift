import SwiftUI

/// Une rétro en plein écran : une page, un chiffre. On avance au bouton ou en balayant, rien ne défile tout seul.
struct RetroView: View {
    let retro: Retro

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pltReduceAnimations) private var reduceAnimations
    @AccessibilityFocusState private var isPageFocused: Bool
    @State private var index: Int
    @State private var image: Image? = nil

    init(retro: Retro, page: Int = 0) {
        self.retro = retro
        _index = State(initialValue: page)
    }

    private var count: Int { return retro.pages.count + 1 }
    private var page: RetroPage? { return index < retro.pages.count ? retro.pages[index] : nil }
    private var tone: PLTTone { return page?.tone ?? .neutral }

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    top
                    Spacer(minLength: Theme.Spacing.l)
                    middle
                        .id(index)
                        .transition(.opacity)
                        .accessibilityElement(children: .combine)
                        .accessibilityFocused($isPageFocused)
                    Spacer(minLength: Theme.Spacing.l)
                    buttons
                }
                .padding(Theme.Spacing.m)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(palette.heroOn)
        .environment(\.pltHeroTone, tone)
        .background { PLTHeroColors(tone: tone, palette: palette).base.ignoresSafeArea() }
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { (value: DragGesture.Value) in
            if abs(value.translation.width) > abs(value.translation.height) * 1.5 { move(value.translation.width < 0 ? 1 : -1) }
        })
        .animation(reduceMotion || reduceAnimations ? nil : .easeInOut(duration: 0.25), value: index)
        .sensoryFeedback(.selection, trigger: index)
        .task { image = RetroShareCard.image(retro, palette: palette) }
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack {
                Text(retro.title)
                    .font(.system(.headline, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                Button { dismiss() } label: { PLTHeroIcon(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fermer")
            }
            PLTSegmentBar(done: index + 1, total: count)
        }
    }

    @ViewBuilder
    private var middle: some View {
        if let shown = page {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(shown.label)
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                PLTHeroFigure(shown.value, size: .timer)
                Text(shown.text)
                    .font(.system(.title2, design: .rounded))
                    .foregroundStyle(PLTHeroColors(tone: tone, palette: palette).secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text(retro.ending)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                RetroSummary(lines: retro.summary, palette: palette)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        SessionButtonPair {
            if page == nil {
                Button("Fermer") { dismiss() }
                    .buttonStyle(PLTHeroButtonStyle(tone: tone))
                if let image {
                    ShareLink(item: image, preview: SharePreview(retro.title, image: image)) { Text("Partager") }
                        .buttonStyle(PLTHeroButtonStyle(tone: tone, isPrimary: true))
                }
            } else {
                if index > 0 {
                    Button("Retour") { move(-1) }
                        .buttonStyle(PLTHeroButtonStyle(tone: tone))
                }
                Button("Suivant") { move(1) }
                    .buttonStyle(PLTHeroButtonStyle(tone: tone, isPrimary: true))
            }
        }
    }

    private func move(_ step: Int) {
        let next: Int = min(count - 1, max(0, index + step))
        if next == index { return }
        index = next
        isPageFocused = true
    }
}

/// Les lignes du résumé, à l'écran et sur l'image. Reçoit sa palette : le rendu en image n'a pas l'environnement de l'écran.
private struct RetroSummary: View {
    let lines: [RetroLine]
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(lines) { (line: RetroLine) in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(line.title)
                        .font(.body)
                        .foregroundStyle(PLTHeroColors(tone: .neutral, palette: palette).secondary)
                    Spacer(minLength: Theme.Spacing.s)
                    Text(line.value)
                        .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(palette.heroOn)
                }
            }
        }
    }
}

/// L'image qui part au partage : des heures et des jours, jamais de lieu ni d'argent.
private struct RetroShareCard: View {
    let retro: Retro
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(retro.title)
                .font(.system(.title, design: .rounded).weight(.bold))
                .foregroundStyle(palette.heroOn)
            RetroSummary(lines: retro.summary, palette: palette)
            Text("Life Tracker")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(PLTHeroColors(tone: .neutral, palette: palette).secondary)
        }
        .padding(Theme.Spacing.l)
        .frame(width: 380, alignment: .leading)
        .background(PLTHeroColors(tone: .neutral, palette: palette).base)
    }

    @MainActor
    static func image(_ retro: Retro, palette: Palette) -> Image? {
        let renderer = ImageRenderer(content: RetroShareCard(retro: retro, palette: palette))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// Le brut d'une rétro, seulement avec la Paie active et les montants visibles.
enum RetroMoney {
    static func gross(_ facts: AppFacts, interval: DateInterval, settings: AppSettings, isPayActive: Bool, now: Date, calendar: Calendar) -> String? {
        if !isPayActive || UserDefaults.standard.bool(forKey: PayPreferences.Key.hideAmounts) { return nil }
        var kept: AppFacts = facts
        kept.sessions = facts.sessions.filter { $0.isConfirmed && $0.end != nil }
        guard let amount = kept.grossEstimate(in: interval, now: now, calendar: calendar), amount > 0 else { return nil }
        return "≈\u{00A0}" + settings.formatMoney(amount)
    }
}
