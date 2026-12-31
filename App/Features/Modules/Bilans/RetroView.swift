import Observation
import SwiftUI

/// Une rétro en plein écran, comme une story : ça avance tout seul, on touche à droite ou à gauche, on reste appuyé pour arrêter,
/// on glisse vers le bas pour fermer. Avec VoiceOver, le contrôle de sélection ou un très grand texte : des boutons, et rien ne bouge seul.
struct RetroView: View {
    let retro: Retro
    /// Tout fixe et déjà affiché.
    private let isStill: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pltReduceAnimations) private var reduceAnimations
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var hasSwitchControl
    @AccessibilityFocusState private var isPageFocused: Bool
    @GestureState private var isTouching: Bool = false
    @State private var index: Int
    @State private var clock: RetroClock = RetroClock()
    @State private var show: RetroShow
    @State private var answer: RetroChoice? = nil
    @State private var poster: UIImage? = nil

    init(retro: Retro, page: Int = 0, isStill: Bool = false) {
        self.retro = retro
        self.isStill = isStill
        _index = State(initialValue: page)
        _show = State(initialValue: RetroShow(theme: retro.theme))
    }

    private var page: RetroPage { return retro.pages[index] }
    private var last: Int { return retro.pages.count - 1 }
    private var font: RetroFont { return retro.theme.font }
    private var ink: Color { return Color(hex: page.look.ink) }
    private var paper: Color { return Color(hex: page.look.background) }
    private var isLarge: Bool { return typeSize.isAccessibilitySize }
    private var isCalm: Bool { return isStill || reduceMotion || reduceAnimations }
    private var hasButtons: Bool { return hasVoiceOver || hasSwitchControl || isLarge }

    var body: some View {
        GeometryReader { (root: GeometryProxy) in
            ZStack {
                if !hasButtons { touchZones(root.size) }
                VStack(spacing: 0) {
                    top
                    if isLarge {
                        GeometryReader { (room: GeometryProxy) in
                            ScrollView { story(root.size.width).frame(minHeight: room.size.height) }
                                .scrollBounceBehavior(.basedOnSize)
                        }
                    } else {
                        story(root.size.width)
                    }
                    if hasButtons { steps }
                }
            }
        }
        .foregroundStyle(ink)
        .backgroundPreferenceValue(RetroZoneKey.self) { (zone: Anchor<CGRect>?) in
            GeometryReader { (screen: GeometryProxy) in
                // En très grand texte, la page défile : le dessin est dedans.
                if let zone, !isLarge {
                    RetroCanvas(page: page, index: index, jar: retro.jar, zone: place(screen[zone], in: screen.size), isStill: isCalm,
                                isRunning: scenePhase == .active, show: show)
                }
            }
            .ignoresSafeArea()
        }
        .background { paper.ignoresSafeArea() }
        .statusBarHidden(true)
        .sensoryFeedback(.selection, trigger: index)
        .sensoryFeedback(trigger: answer) { (_: RetroChoice?, new: RetroChoice?) -> SensoryFeedback? in
            guard let new else { return nil }
            return new.isRight ? .success : .error
        }
        .task(id: RetroRun(index: index, isAuto: !isCalm && !hasButtons)) { await play() }
        .task {
            if isStill || poster != nil { return }
            let jar: RetroJar = retro.jar
            poster = await Task.detached(priority: .utility) { RetroPoster.image(jar) }.value
        }
        .onAppear { show.listen(!isCalm) }
        .onDisappear { show.listen(false) }
        .onChange(of: scenePhase) { _, phase in
            clock.isAway = phase != .active
            show.listen(phase == .active && !isCalm)
        }
    }

    /// Les pièces remplissent la place laissée libre par le texte, jusqu'en bas de l'écran pour les grands tas.
    private func place(_ zone: CGRect, in screen: CGSize) -> RetroZone {
        return RetroZone(width: Double(screen.width), top: Double(zone.minY), bottom: Double(zone.maxY),
                         floor: Double(page.art.isFullBleed && !hasButtons ? screen.height : zone.maxY), screen: Double(screen.height))
    }

    // MARK: Haut et bas

    private var top: some View {
        VStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(retro.pages.indices, id: \.self) { (i: Int) in
                    RetroBar(clock: clock, ink: ink, isDone: i < index, isCurrent: i == index)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Page \(index + 1) sur \(retro.pages.count)")
            HStack {
                Text(retro.title)
                    .font(RetroType.styled(.subheadline, .heavy, font))
                    .padding(.vertical, Theme.Spacing.xs)
                    .padding(.horizontal, Theme.Spacing.s)
                    .background(paper, in: Capsule())
                    .padding(.leading, -Theme.Spacing.s)
                    .allowsHitTesting(false)
                Spacer(minLength: Theme.Spacing.s)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.bold))
                        .frame(width: 44, height: 44)
                        .background(paper, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -Theme.Spacing.s)
                .accessibilityLabel("Fermer")
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
    }

    private func story(_ width: CGFloat) -> some View {
        RetroSheet(page: page, index: index, jar: retro.jar, poster: poster, show: show, width: width - Theme.Spacing.l * 2, isStill: isCalm, answer: answer,
                   choose: choose, replay: { move(-last) })
            .id(index)
            .transition(.identity)
            .accessibilityFocused($isPageFocused)
    }

    private var steps: some View {
        SessionButtonPair {
            if index > 0 {
                Button("Retour") { move(-1) }
                    .buttonStyle(RetroButtonStyle(ink: ink, paper: paper, font: font, isFilled: false))
            }
            if index < last {
                Button("Suivant") { move(1) }
                    .buttonStyle(RetroButtonStyle(ink: ink, paper: paper, font: font))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.s)
    }

    // MARK: Avancer

    private func move(_ step: Int) {
        let next: Int = min(last, max(0, index + step))
        if next == index { return }
        answer = nil
        clock.isAnswered = false
        clock.progress = 0
        index = next
        isPageFocused = true
    }

    private func play() async {
        if isCalm || hasButtons || index == last {
            clock.progress = 1
            return
        }
        let shown: Int = index
        let length: Double = page.choices.isEmpty ? 7 : 14
        var spent: Double = 0
        var before: Date = Date()
        clock.progress = 0
        while spent < length {
            try? await Task.sleep(for: .milliseconds(33))
            if Task.isCancelled { return }
            let now: Date = Date()
            if !clock.isPaused { spent += min(0.1, now.timeIntervalSince(before)) }
            before = now
            clock.progress = min(1, spent / length)
        }
        if index == shown { move(1) }
    }

    /// Le temps de voir la bonne réponse, puis la page qui la raconte.
    private func choose(_ choice: RetroChoice) {
        if answer != nil { return }
        answer = choice
        if choice.isRight { show.cheer() }
        if hasButtons { return }
        let shown: Int = index
        clock.isAnswered = true
        Task {
            try? await Task.sleep(for: .seconds(1.3))
            clock.isAnswered = false
            if index == shown { move(1) }
        }
    }

    // MARK: Doigt

    private func touchZones(_ size: CGSize) -> some View {
        HStack(spacing: 0) {
            touchZone("Page précédente", step: -1).frame(width: size.width * 0.32)
            touchZone("Page suivante", step: 1)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouching) { (_: DragGesture.Value, state: inout Bool, _: inout Transaction) in state = true }
            .onChanged { (value: DragGesture.Value) in hold(value) }
            .onEnded { (value: DragGesture.Value) in release(value, size) })
        .onChange(of: isTouching) { _, now in
            if !now { letGo() }
        }
        .ignoresSafeArea()
    }

    private func touchZone(_ label: String, step: Int) -> some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { move(step) }
    }

    /// Les pièces s'écartent du doigt et le regardent.
    private func hold(_ value: DragGesture.Value) {
        if clock.touchedAt == nil { clock.touchedAt = value.time }
        show.finger = value.location
    }

    private func release(_ value: DragGesture.Value, _ size: CGSize) {
        let x: CGFloat = value.translation.width
        let y: CGFloat = value.translation.height
        let held: Double = value.time.timeIntervalSince(clock.touchedAt ?? value.time)
        if y > 110 && y > abs(x) * 1.2 {
            dismiss()
        } else if abs(x) > 50 && abs(x) > abs(y) {
            move(x < 0 ? 1 : -1)
        } else if held < 0.3 && abs(x) < 12 && abs(y) < 12 {
            move(value.location.x < size.width * 0.32 ? -1 : 1)
        }
    }

    private func letGo() {
        clock.touchedAt = nil
        show.finger = nil
    }
}

private struct RetroRun: Equatable {
    let index: Int
    let isAuto: Bool
}

/// L'avancée de la page. À part : seule la barre du haut se redessine.
@Observable
private final class RetroClock {
    var progress: Double = 0
    @ObservationIgnored var touchedAt: Date? = nil
    @ObservationIgnored var isAnswered: Bool = false
    @ObservationIgnored var isAway: Bool = false

    var isPaused: Bool { return touchedAt != nil || isAnswered || isAway }
}

private struct RetroBar: View {
    let clock: RetroClock
    let ink: Color
    let isDone: Bool
    let isCurrent: Bool

    var body: some View {
        Capsule()
            .fill(ink.opacity(0.25))
            .overlay {
                Rectangle()
                    .fill(ink)
                    .scaleEffect(x: isDone ? 1 : isCurrent ? clock.progress : 0, anchor: .leading)
            }
            .clipShape(Capsule())
            .frame(height: 4)
            .allowsHitTesting(false)
    }
}

/// La place des pièces, entre les textes.
private struct RetroZoneKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

private struct RetroButtonStyle: ButtonStyle {
    let ink: Color
    let paper: Color
    let font: RetroFont
    var isFilled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(RetroType.styled(.body, .heavy, font))
            .multilineTextAlignment(.center)
            .foregroundStyle(isFilled ? paper : ink)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                if isFilled { Capsule().fill(ink) } else { Capsule().strokeBorder(ink, lineWidth: 2) }
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: - Une page

private struct RetroSheet: View {
    let page: RetroPage
    let index: Int
    let jar: RetroJar
    let poster: UIImage?
    let show: RetroShow
    let width: CGFloat
    let isStill: Bool
    let answer: RetroChoice?
    let choose: (RetroChoice) -> Void
    let replay: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1
    @State private var isShown: Bool

    init(page: RetroPage, index: Int, jar: RetroJar, poster: UIImage?, show: RetroShow, width: CGFloat, isStill: Bool, answer: RetroChoice?,
         choose: @escaping (RetroChoice) -> Void, replay: @escaping () -> Void) {
        self.page = page
        self.index = index
        self.jar = jar
        self.poster = poster
        self.show = show
        self.width = width
        self.isStill = isStill
        self.answer = answer
        self.choose = choose
        self.replay = replay
        _isShown = State(initialValue: isStill)
    }

    private var ink: Color { return Color(hex: page.look.ink) }
    private var paper: Color { return Color(hex: page.look.background) }
    private var isLarge: Bool { return typeSize.isAccessibilitySize }
    private var isCounting: Bool { return page.minutes != nil }
    private var font: RetroFont { return jar.theme.font }
    /// Les ballons occupent le haut : le texte passe dessous.
    private var isUnder: Bool { return jar.theme.isRising && page.art.hangs }
    private var side: HorizontalAlignment { return jar.theme.isCentered ? .center : .leading }
    private var edge: Alignment { return jar.theme.isCentered ? .center : .leading }

    /// Le texte en haut et les pièces en dessous, ou l'inverse quand elles montent.
    var body: some View {
        VStack(alignment: side, spacing: Theme.Spacing.m) {
            if !page.isJar && !isUnder { head }
            slot
            if !page.isJar && isUnder { head }
            VStack(alignment: side, spacing: Theme.Spacing.m) {
                if !page.axis.isEmpty { axis }
                if !page.rows.isEmpty { if page.isSideBySide && !isLarge { captions } else { rows } }
                if !page.choices.isEmpty { choices }
                if page.isJar {
                    kicker
                    jarButtons
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: edge)
        .multilineTextAlignment(jar.theme.isCentered ? .center : .leading)
        .foregroundStyle(ink)
        .modifier(RetroSpoken(text: page.choices.isEmpty && !page.isJar ? page.spoken : nil))
        .onAppear { isShown = true }
    }

    // MARK: Textes

    private var head: some View {
        VStack(alignment: side, spacing: Theme.Spacing.xs) {
            kicker
            figures
            title
            words
        }
    }

    @ViewBuilder
    private var kicker: some View {
        if !page.kicker.isEmpty {
            Text(page.kicker)
                .font(RetroType.styled(.title3, .heavy, font))
                .fixedSize(horizontal: false, vertical: true)
                .modifier(reveal(page.isJar ? 0.6 : 0.05))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var figures: some View {
        if !page.big.isEmpty {
            let ceiling: CGFloat = index == 0 ? 150 : 104
            let maximum: CGFloat = ceiling * min(1, scale)
            let size: CGFloat = page.big.map { RetroType.fitted(isCounting ? tabular($0) : $0, width: width * 0.98, maximum: maximum, font: font) }.min() ?? maximum
            VStack(alignment: side, spacing: -size * tightness) {
                ForEach(Array(page.big.enumerated()), id: \.offset) { (i: Int, line: String) in
                    Group {
                        if let minutes = page.minutes {
                            RetroCounter(value: isShown ? Double(minutes) : 0, total: minutes)
                                .animation(isStill ? nil : .timingCurve(0.1, 0.7, 0.2, 1, duration: 1.5), value: isShown)
                        } else {
                            Text(line)
                        }
                    }
                    .font(isCounting ? RetroType.sized(size, .black, font).monospacedDigit() : RetroType.sized(size, .black, font))
                    .lineLimit(1)
                    .fixedSize()
                    .modifier(reveal(0.1 + Double(i) * 0.08))
                }
            }
            .padding(.vertical, -size * 0.06)
            .allowsHitTesting(false)
        }
    }

    /// L'écart entre deux grandes lignes : l'écriture à la main prend plus de place en hauteur.
    private var tightness: CGFloat { return font == .hand ? 0.32 : 0.2 }

    /// Les chiffres ont tous la largeur du zéro : le nombre ne tremble pas en montant.
    private func tabular(_ text: String) -> String { return String(text.map { $0.isNumber ? Character("0") : $0 }) }

    @ViewBuilder
    private var title: some View {
        if !page.title.isEmpty {
            Text(page.title)
                .font(RetroType.sized(RetroType.fitted(page.title, width: width * 0.96, maximum: 36 * min(scale, 1.7), font: font, byWord: true), .black, font))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .modifier(reveal(0.08))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var words: some View {
        if !page.text.isEmpty {
            let options: AttributedString.MarkdownParsingOptions = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            Text((try? AttributedString(markdown: page.text, options: options)) ?? AttributedString(page.text))
                .font(RetroType.styled(.title3, .medium, font))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, page.title.isEmpty ? 0 : Theme.Spacing.xs)
                .modifier(reveal(0.4))
                .allowsHitTesting(false)
        }
        if !page.unit.isEmpty {
            Text(page.unit)
                .font(RetroType.styled(.subheadline, .bold, font))
                .opacity(0.85)
                .padding(.top, Theme.Spacing.xs)
                .modifier(reveal(0.5))
                .allowsHitTesting(false)
        }
    }

    private var axis: some View {
        HStack(spacing: 0) {
            ForEach(Array(page.axis.enumerated()), id: \.offset) { (i: Int, label: String) in
                Text(label)
                    .font(RetroType.styled(.footnote, i == page.peak ? .black : .bold, font))
                    .opacity(i == page.peak ? 1 : 0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .modifier(reveal(0.3))
        .allowsHitTesting(false)
    }

    // MARK: Liste

    /// Chaque chiffre sous sa colonne.
    private var captions: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(page.rows) { (row: RetroRow) in
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.value)
                        .font(RetroType.styled(.title3, .black, font).monospacedDigit())
                    Text([row.title, row.detail].filter { !$0.isEmpty }.joined(separator: " "))
                        .font(RetroType.styled(.footnote, .bold, font))
                        .opacity(0.85)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .modifier(reveal(0.4))
        .allowsHitTesting(false)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(page.rows) { (row: RetroRow) in
                VStack(spacing: Theme.Spacing.s) {
                    Capsule()
                        .frame(height: 2)
                        .opacity(0.2)
                        .scaleEffect(x: isShown ? 1 : 0, anchor: .leading)
                        .animation(isStill ? nil : .easeOut(duration: 0.6).delay(0.3 + Double(row.id) * 0.1), value: isShown)
                    line(row)
                        .padding(.bottom, Theme.Spacing.s)
                        .modifier(reveal(0.4 + Double(row.id) * 0.1))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func line(_ row: RetroRow) -> some View {
        let layout: AnyLayout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
                                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.m))
        return layout {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(row.title)
                    .font(RetroType.styled(.body, .heavy, font))
                    .lineLimit(isLarge ? 3 : 1)
                if !row.detail.isEmpty {
                    Text(row.detail)
                        .font(RetroType.styled(.footnote, .semibold, font))
                        .opacity(0.85)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.value)
                .font(RetroType.styled(.body, .heavy, font).monospacedDigit())
        }
    }

    // MARK: Devinette

    private var choices: some View {
        VStack(spacing: Theme.Spacing.s) {
            ForEach(Array(page.choices.enumerated()), id: \.element.id) { (i: Int, choice: RetroChoice) in
                let isRevealed: Bool = answer != nil && (choice.isRight || choice == answer)
                Button { choose(choice) } label: {
                    HStack(spacing: Theme.Spacing.s) {
                        if isRevealed { Image(systemName: choice.isRight ? "checkmark" : "xmark") }
                        Text(choice.title)
                    }
                }
                .buttonStyle(RetroButtonStyle(ink: ink, paper: paper, font: font))
                .opacity(answer == nil || isRevealed ? 1 : 0.45)
                .accessibilityLabel(isRevealed ? "\(choice.title), \(choice.isRight ? "bonne réponse" : "raté")" : choice.title)
                .modifier(reveal(0.3 + Double(i) * 0.08))
            }
        }
        .animation(isStill ? nil : .easeOut(duration: 0.25), value: answer)
    }

    // MARK: Place des pièces

    private var slot: some View {
        GeometryReader { (room: GeometryProxy) in
            if isLarge {
                RetroCanvas(page: page, index: index, jar: jar, zone: RetroZone(width: Double(width + Theme.Spacing.l * 2), top: 0, bottom: Double(room.size.height),
                                                                                floor: Double(room.size.height)), isStill: true, isRunning: false, show: show)
                    .padding(.horizontal, -Theme.Spacing.l)
            }
            if !page.city.isEmpty { town(room.size) }
            if page.isJar {
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(jarText)
            }
        }
        .frame(maxWidth: .infinity, minHeight: isLarge ? (page.isJar ? 480 : 280) : 60, maxHeight: .infinity)
        .anchorPreference(key: RetroZoneKey.self, value: .bounds) { (bounds: Anchor<CGRect>) -> Anchor<CGRect>? in bounds }
        .allowsHitTesting(false)
    }

    /// Trois mois par ligne, ou quatre quand la place manque en hauteur.
    private func town(_ room: CGSize) -> some View {
        let cell: Double = Double(room.width) / 3
        let isTall: Bool = Double(room.height) >= 4 * (cell * CityMap.aspect + 32)
        return CityYearGrid(districts: page.city, palette: Theme.dark, ink: ink, faded: ink.opacity(0.75), plot: Color.white.opacity(0.14),
                            columns: isTall ? 3 : 4, showsHours: false, growth: isShown ? 1 : 0)
            .animation(isStill ? nil : .easeOut(duration: 2.6), value: isShown)
            .dynamicTypeSize(.large)
            .frame(width: room.width, height: room.height)
    }

    private var jarText: String {
        return (["\(jar.value) \(jar.caption)"] + jar.facts.map { "\($0.title) : \($0.value)" }).joined(separator: ". ")
    }

    private var jarButtons: some View {
        HStack(spacing: Theme.Spacing.s) {
            if let poster {
                let image: Image = Image(uiImage: poster)
                ShareLink(item: image, preview: SharePreview("Mon récap", image: image)) { Text(jar.theme.keep) }
                    .buttonStyle(RetroButtonStyle(ink: ink, paper: paper, font: font))
            } else {
                // L'image se dessine : le bouton est déjà à sa place.
                Button(jar.theme.keep) {}
                    .buttonStyle(RetroButtonStyle(ink: ink, paper: paper, font: font))
                    .disabled(true)
            }
            Button(action: replay) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.body.weight(.bold))
                    .frame(width: 52, height: 52)
                    .background { Circle().strokeBorder(ink.opacity(0.6), lineWidth: 2) }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Revoir")
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .trailing)
        .modifier(reveal(0.7))
    }

    private func reveal(_ delay: Double) -> RetroReveal { return RetroReveal(isShown: isShown, delay: delay, isStill: isStill) }
}

/// Le texte monte à sa place, l'un après l'autre.
private struct RetroReveal: ViewModifier {
    let isShown: Bool
    let delay: Double
    let isStill: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown ? 0 : 28)
            .animation(isStill ? nil : .spring(duration: 0.55, bounce: 0.1).delay(delay), value: isShown)
    }
}

/// VoiceOver lit la page d'un seul coup.
private struct RetroSpoken: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text {
            content.accessibilityElement(children: .ignore).accessibilityLabel(text)
        } else {
            content.accessibilityElement(children: .contain)
        }
    }
}

/// Les heures montent jusqu'au total, sans minutes en chemin dès dix heures.
private struct RetroCounter: View, Animatable {
    var value: Double
    let total: Int

    var animatableData: Double {
        get { return value }
        set { value = newValue }
    }

    var body: some View {
        let now: Int = min(total, Int(value.rounded()))
        Text(RetroPages.hours(now >= total || total < 600 ? now : max(60, now / 60 * 60)))
    }
}

// MARK: - Ailleurs

/// L'entrée d'une rétro : la première page en petit, avec ce qu'on remplit à la fin.
struct RetroCover: View {
    let retro: Retro
    let action: () -> Void

    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1
    /// Place du titre à gauche du récipient, mesurée : sur un petit écran, un mot ne se coupe pas.
    @State private var room: CGFloat = 180

    private var look: RetroLook { return retro.theme.cover }
    private var font: RetroFont { return retro.theme.font }
    /// « Ton mois de » tient sur une ligne, le nom du mois sur la suivante.
    private var titleSize: CGFloat {
        let largest: CGFloat = 30 * min(scale, 1.5)
        return min(RetroType.fitted("Ton mois de", width: 180, maximum: largest, font: font), RetroType.fitted(retro.title, width: min(180, max(60, room - 4)), maximum: largest, font: font, byWord: true))
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(retro.title)
                    .font(RetroType.sized(titleSize, .black, font))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Color(hex: look.background))
                    .frame(width: 44, height: 44)
                    .background(Color(hex: look.ink), in: Circle())
            }
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { room = proxy.size.width }
                        .onChange(of: proxy.size.width) { (_: CGFloat, width: CGFloat) in room = width }
                }
            }
            .padding(.trailing, 140)
            .padding(Theme.Spacing.m)
            .foregroundStyle(Color(hex: look.ink))
            .background { art }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(retro.title), voir en plein écran")
    }

    /// Le récipient déjà rempli, à droite.
    private var art: some View { return RetroVesselArt(theme: retro.theme, activities: retro.activities, isCentered: false) }
}

/// Un mois dans la liste des récaps : son récipient et son nom.
struct RetroMonthCard: View {
    let theme: RetroTheme
    /// « Ton mois de mars »
    let title: String
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        Button(action: action) {
            Text(theme.name)
                .font(RetroType.sized(RetroType.fitted(theme.name, width: 92, maximum: 19 * min(scale, 1.4), font: theme.font), .black, theme.font))
                .foregroundStyle(Color(hex: theme.cover.ink))
                .lineLimit(1)
                .padding(.vertical, Theme.Spacing.s)
                .frame(maxWidth: .infinity)
                .padding(.top, RetroVesselArt.size.height * 0.8)
                .background { RetroVesselArt(theme: theme, activities: [.work, .education, .shopping], isCentered: true) }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), voir en plein écran")
    }
}

/// Le décor d'un univers et son récipient déjà rempli. Sans étiquette : le total se découvre dans le récap.
private struct RetroVesselArt: View {
    static let size: CGSize = CGSize(width: 150, height: 164)

    let theme: RetroTheme
    let activities: [ActivityType]
    /// Au milieu en haut, ou à droite.
    let isCentered: Bool

    var body: some View {
        let key: String = RetroCovers.key(theme, activities)
        let stage: RetroStage? = RetroCovers.shared.stage(key)
        ZStack {
            Canvas { (context: inout GraphicsContext, room: CGSize) in
                RetroScenery.draw(theme, theme.cover, width: Double(room.width), height: Double(room.height), time: 1, RetroScreenBrush(context: context, font: theme.font))
            }
            if let stage = stage { vessel(stage).transition(.opacity) }
        }
        .background(Color(hex: theme.cover.background))
        .animation(.easeOut(duration: 0.3), value: stage != nil)
        .task(id: key) {
            await RetroCovers.shared.prepare(theme, activities, width: Double(RetroVesselArt.size.width), height: Double(RetroVesselArt.size.height))
        }
        .accessibilityHidden(true)
    }

    private func vessel(_ stage: RetroStage) -> some View {
        let empty: RetroJar = RetroJar(value: "", caption: "", facts: [], stacks: [], theme: theme)
        return Canvas { (context: inout GraphicsContext, room: CGSize) in
            let zoom: CGFloat = isCentered ? min(0.78, room.width / RetroVesselArt.size.width) : 1
            var side: GraphicsContext = context
            side.translateBy(x: isCentered ? (room.width - RetroVesselArt.size.width * zoom) / 2 : room.width - RetroVesselArt.size.width,
                             y: isCentered ? 2 : (room.height - RetroVesselArt.size.height) / 2)
            side.scaleBy(x: zoom, y: zoom)
            RetroPaint.draw(stage, look: theme.cover, jar: empty, top: 0, size: nil, with: RetroScreenBrush(context: side, font: theme.font))
        }
    }
}

/// Le brut d'une rétro, seulement avec la Paie active et les montants visibles.
enum RetroMoney {
    /// Le récap d'une période avec les réglages du moment. Nil sans assez de sessions confirmées.
    @MainActor
    static func retro(_ kind: RetroKind, _ interval: DateInterval, facts: AppFacts, settings: AppSettings, modules: ModuleStore) -> Retro? {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        return RetroRules.make(kind, interval: interval, facts: facts,
                               gross: gross(facts, interval: interval, settings: settings, isPayActive: modules.isActive("pay"), now: now, calendar: calendar),
                               tips: tips(interval, settings: settings, isActive: modules.isActive("tips")), now: now, calendar: calendar)
    }

    /// Un contrat entier, avec sa paie.
    @MainActor
    static func retro(_ contract: ContractFact, facts: AppFacts, settings: AppSettings, modules: ModuleStore) -> Retro? {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        guard let interval = RetroJob.interval(contract, calendar: calendar) else { return nil }
        let own: AppFacts = RetroJob.facts(contract, in: facts, calendar: calendar)
        return RetroRules.make(contract: contract, facts: facts, gross: gross(own, interval: interval, settings: settings, isPayActive: modules.isActive("pay"), now: now, calendar: calendar),
                               tips: tips(interval, settings: settings, isActive: modules.isActive("tips")), now: now, calendar: calendar)
    }

    /// Les pourboires notés pendant la période.
    static func tips(_ interval: DateInterval, settings: AppSettings, isActive: Bool) -> String? {
        if !isActive || UserDefaults.standard.bool(forKey: PayPreferences.Key.hideAmounts) { return nil }
        let cents: Int = Tips.total(TipsData.load().tips, in: interval)
        return cents > 0 ? settings.formatMoney(PayMath.units(fromCents: cents)) : nil
    }

    static func gross(_ facts: AppFacts, interval: DateInterval, settings: AppSettings, isPayActive: Bool, now: Date, calendar: Calendar) -> String? {
        if !isPayActive || UserDefaults.standard.bool(forKey: PayPreferences.Key.hideAmounts) { return nil }
        guard let amount = facts.confirmed.grossEstimate(in: interval, now: now, calendar: calendar), amount > 0 else { return nil }
        return "≈\u{00A0}" + settings.roughMoney(amount)
    }
}
