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
    @State private var touch: RetroTouch = RetroTouch()
    @State private var answer: RetroChoice? = nil
    @State private var tilt: CGSize = .zero
    @State private var images: RetroTicketImages?

    init(retro: Retro, page: Int = 0, isStill: Bool = false) {
        self.retro = retro
        self.isStill = isStill
        _index = State(initialValue: page)
        _images = State(initialValue: isStill ? RetroTicketImages(retro.ticket) : nil)
    }

    private var page: RetroPage { return retro.pages[index] }
    private var last: Int { return retro.pages.count - 1 }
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
                RetroCanvas(plate: plate(screen.size, zone: zone.map { screen[$0] }), page: index, isStill: isCalm,
                            isRunning: scenePhase == .active, touch: touch)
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
            guard images == nil else { return }
            let ticket: RetroTicket = retro.ticket
            images = await Task.detached(priority: .userInitiated) { RetroTicketImages(ticket) }.value
        }
        .onChange(of: scenePhase) { _, phase in clock.isAway = phase != .active }
    }

    /// Le motif remplit la place laissée libre par le texte.
    private func plate(_ size: CGSize, zone: CGRect?) -> RetroPlate {
        let top: Double = zone.map { Double($0.minY) } ?? Double(size.height) * 0.3
        let bottom: Double = zone.map { Double($0.maxY) } ?? Double(size.height) * 0.75
        return RetroArtMath.plate(page.art, look: page.look, width: Double(size.width), height: Double(size.height), top: top, bottom: bottom, pulse: retro.pulse)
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
                    .font(.subheadline.weight(.bold))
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
        RetroSheet(page: page, ticket: retro.ticket, images: images, width: width - Theme.Spacing.l * 2, isStill: isCalm, tilt: tilt, answer: answer,
                   choose: choose, replay: { move(-last) })
            .id(index)
            .transition(.identity)
            .accessibilityFocused($isPageFocused)
    }

    private var steps: some View {
        SessionButtonPair {
            if index > 0 {
                Button("Retour") { move(-1) }
                    .buttonStyle(RetroButtonStyle(ink: ink, paper: paper, isFilled: false))
            }
            if index < last {
                Button("Suivant") { move(1) }
                    .buttonStyle(RetroButtonStyle(ink: ink, paper: paper))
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
            .onChanged { (value: DragGesture.Value) in hold(value, size) }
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

    private func hold(_ value: DragGesture.Value, _ size: CGSize) {
        if clock.touchedAt == nil { clock.touchedAt = value.time }
        touch.finger = value.location
        if page.isTicket && !isCalm {
            withAnimation(.interactiveSpring()) {
                tilt = CGSize(width: value.location.x / max(1, size.width) - 0.5, height: value.location.y / max(1, size.height) - 0.5)
            }
        }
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
        touch.finger = nil
        if tilt != .zero { withAnimation(.spring(duration: 0.6, bounce: 0.3)) { tilt = .zero } }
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
            .fill(ink.opacity(0.35))
            .overlay {
                Rectangle()
                    .fill(ink)
                    .scaleEffect(x: isDone ? 1 : isCurrent ? clock.progress : 0, anchor: .leading)
            }
            .clipShape(Capsule())
            .frame(height: 3)
            .allowsHitTesting(false)
    }
}

/// La place du motif, entre les textes.
private struct RetroZoneKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

private struct RetroButtonStyle: ButtonStyle {
    let ink: Color
    let paper: Color
    var isFilled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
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
    let ticket: RetroTicket
    let images: RetroTicketImages?
    let width: CGFloat
    let isStill: Bool
    let tilt: CGSize
    let answer: RetroChoice?
    let choose: (RetroChoice) -> Void
    let replay: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1
    @State private var isShown: Bool

    init(page: RetroPage, ticket: RetroTicket, images: RetroTicketImages?, width: CGFloat, isStill: Bool, tilt: CGSize, answer: RetroChoice?,
         choose: @escaping (RetroChoice) -> Void, replay: @escaping () -> Void) {
        self.page = page
        self.ticket = ticket
        self.images = images
        self.width = width
        self.isStill = isStill
        self.tilt = tilt
        self.answer = answer
        self.choose = choose
        self.replay = replay
        _isShown = State(initialValue: isStill)
    }

    private var ink: Color { return Color(hex: page.look.ink) }
    private var paper: Color { return Color(hex: page.look.background) }
    private var isOpening: Bool { return page.art == .opening }
    private var isLarge: Bool { return typeSize.isAccessibilitySize }
    /// Le jour record et le mot de la fin se lisent en bas, au-dessus de ce qu'ils annoncent.
    private var isKickerLow: Bool { return page.isTicket || (!page.kicker.isEmpty && !page.rows.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if !isOpening {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    if !isKickerLow { kicker }
                    figures
                    title
                }
            }
            slot
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                if !page.axis.isEmpty { axis }
                if isKickerLow { kicker }
                if isOpening { figures }
                if !page.rows.isEmpty { rows }
                words
                if !page.choices.isEmpty { choices }
                if page.isTicket { ticketButtons }
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, page.isTicket ? 0 : Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(ink)
        .modifier(RetroSpoken(text: page.choices.isEmpty && !page.isTicket ? page.spoken : nil))
        .onAppear { isShown = true }
    }

    // MARK: Textes

    @ViewBuilder
    private var kicker: some View {
        if !page.kicker.isEmpty {
            Text(page.kicker)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .modifier(reveal(page.isTicket ? 0.6 : 0.05))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var figures: some View {
        if !page.big.isEmpty {
            let ceiling: CGFloat = isOpening ? 88 : 80
            let maximum: CGFloat = ceiling * min(1, scale)
            let size: CGFloat = page.big.map { RetroType.fitted(tabular($0), width: width * 0.98, maximum: maximum) }.min() ?? maximum
            VStack(alignment: .leading, spacing: -size * 0.12) {
                ForEach(Array(page.big.enumerated()), id: \.offset) { (i: Int, line: String) in
                    Group {
                        if let minutes = page.minutes {
                            RetroCount(value: isShown ? Double(minutes) : 0, total: minutes)
                                .animation(isStill ? nil : .timingCurve(0.1, 0.7, 0.2, 1, duration: 1.5), value: isShown)
                        } else {
                            Text(line)
                        }
                    }
                    .font(.system(size: size, weight: .black).width(.expanded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
                    .modifier(reveal(0.1 + Double(i) * 0.08))
                }
            }
            .allowsHitTesting(false)
        }
    }

    /// Les chiffres ont tous la largeur du zéro : le nombre ne tremble pas en montant.
    private func tabular(_ text: String) -> String { return String(text.map { $0.isNumber ? Character("0") : $0 }) }

    @ViewBuilder
    private var title: some View {
        if !page.title.isEmpty {
            Text(page.title)
                .font(.system(size: RetroType.fitted(page.title, width: width * 0.96, maximum: 33 * min(scale, 1.7), byWord: true), weight: .heavy).width(.expanded))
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
                .font(.title3.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .modifier(reveal(0.4))
                .allowsHitTesting(false)
        }
    }

    private var axis: some View {
        HStack(spacing: 0) {
            ForEach(Array(page.axis.enumerated()), id: \.offset) { (i: Int, label: String) in
                Text(label)
                    .font(.footnote.weight(i == page.peak ? .black : .semibold))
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

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(page.rows) { (row: RetroRow) in
                VStack(spacing: Theme.Spacing.s) {
                    Rectangle()
                        .frame(height: 1)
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
                    .font(.body.weight(.bold))
                    .lineLimit(isLarge ? 3 : 1)
                if !row.detail.isEmpty {
                    Text(row.detail)
                        .font(.footnote.weight(.medium))
                        .opacity(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.value)
                .font(.body.weight(.bold).monospacedDigit())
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
                .buttonStyle(RetroButtonStyle(ink: ink, paper: paper))
                .opacity(answer == nil || isRevealed ? 1 : 0.45)
                .accessibilityLabel(isRevealed ? "\(choice.title), \(choice.isRight ? "bonne réponse" : "raté")" : choice.title)
                .modifier(reveal(0.3 + Double(i) * 0.08))
            }
        }
        .animation(isStill ? nil : .easeOut(duration: 0.25), value: answer)
    }

    // MARK: Place du motif

    private var slot: some View {
        GeometryReader { (room: GeometryProxy) in
            if case .dial = page.art { dialHours(room.size) }
            if page.isTicket { ticketView(room.size) }
        }
        .frame(maxWidth: .infinity, minHeight: isLarge ? (page.isTicket ? 520 : 240) : 60, maxHeight: .infinity)
        .anchorPreference(key: RetroZoneKey.self, value: .bounds) { (bounds: Anchor<CGRect>) -> Anchor<CGRect>? in bounds }
        .allowsHitTesting(false)
    }

    /// Midi en haut, comme le cadran de l'Accueil.
    private func dialHours(_ size: CGSize) -> some View {
        let radius: CGFloat = CGFloat(RetroArtMath.dialRadius(width: Float(width + Theme.Spacing.l * 2), zone: Float(size.height))) * 0.44 * 0.68
        return ZStack {
            Text("12\u{00A0}h").offset(y: -radius)
            Text("18\u{00A0}h").offset(x: radius)
            Text("0\u{00A0}h").offset(y: radius)
            Text("6\u{00A0}h").offset(x: -radius)
        }
        .font(.footnote.weight(.bold))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(width: size.width, height: size.height)
        .modifier(reveal(0.7))
    }

    @ViewBuilder
    private func ticketView(_ size: CGSize) -> some View {
        if let images {
            let height: CGFloat = min(size.height, (width + Theme.Spacing.s * 2) * 1.9)
            Image(uiImage: images.ticket)
                .resizable()
                .scaledToFit()
                .frame(height: height)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                .rotation3DEffect(.degrees(-Double(tilt.height) * 14), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(Double(tilt.width) * 18), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .offset(y: isShown ? 0 : 900)
                .animation(isStill ? nil : .timingCurve(0.16, 0.84, 0.3, 1, duration: 1.3).delay(0.25), value: isShown)
                .frame(width: size.width, height: size.height)
                .accessibilityLabel(ticketText)
        }
    }

    private var ticketText: String {
        return (["Ton ticket : \(ticket.value) \(ticket.caption)"] + ticket.facts.map { "\($0.title) : \($0.value)" }).joined(separator: ". ")
    }

    private var ticketButtons: some View {
        HStack(spacing: Theme.Spacing.s) {
            if let images {
                let poster: Image = Image(uiImage: images.poster)
                ShareLink(item: poster, preview: SharePreview("Mon ticket", image: poster)) { Text("Garder mon ticket") }
                    .buttonStyle(RetroButtonStyle(ink: ink, paper: paper))
            }
            Button(action: replay) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.body.weight(.bold))
                    .frame(width: 52, height: 52)
                    .background { Circle().fill(paper).overlay { Circle().strokeBorder(ink.opacity(0.6), lineWidth: 1.5) } }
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
private struct RetroCount: View, Animatable {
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

/// L'entrée d'une rétro : la première page en petit.
struct RetroCover: View {
    let retro: Retro
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.m) {
                Text(retro.title)
                    .font(.system(.title2, weight: .heavy).width(.expanded))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill")
                    .font(.title3)
                    .foregroundStyle(Color(hex: RetroLook.opening.background))
                    .frame(width: 52, height: 52)
                    .background(Color(hex: RetroLook.opening.ink), in: Circle())
            }
            .padding(Theme.Spacing.m)
            .frame(minHeight: 132)
            .foregroundStyle(Color(hex: RetroLook.opening.ink))
            .background { art }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(retro.title), voir en plein écran")
    }

    /// La rosace dépasse à droite, le titre reste sur la couleur unie.
    private var art: some View {
        GeometryReader { (room: GeometryProxy) in
            RetroStillCanvas(plate: RetroArtMath.plate(.opening, look: .opening, width: Double(room.size.width), height: 380, top: 0, bottom: 380,
                                                       pulse: retro.pulse), steps: 240)
                .frame(height: 380)
                .offset(x: room.size.width * 0.3, y: room.size.height / 2 - 152)
        }
        .background(Color(hex: RetroLook.opening.background))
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
