import SwiftUI

/// S'entraîner comme en caisse : le produit s'affiche, tu tapes son code, le ticket s'allonge.
struct TillQuizView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let codes: [TillCode]
    /// Une seule réponse par produit et par partie : la première.
    let answered: (String, Bool) -> Void

    @State private var queue: [TillCode] = []
    @State private var total: Int = 0
    @State private var missed: Set<String> = []
    @State private var typed: String = ""
    @State private var lines: [TillReceipt.Line] = []
    /// Le bon code, montré après une erreur.
    @State private var isShowing: Bool = false
    @State private var isWaiting: Bool = false
    @State private var rights: Int = 0
    @State private var wrongs: Int = 0

    init(codes: [TillCode], answered: @escaping (String, Bool) -> Void) {
        self.codes = codes
        self.answered = answered
    }

    private var isOver: Bool { return total > 0 && queue.isEmpty }

    var body: some View {
        PLTHeroScreen(title: "Entraînement", tone: .work) {
            TillReceipt(lines: lines)
            display
                .modifier(TillShake(trigger: wrongs))
        } content: {
            if !isOver { keypad }
        } bar: {
            if isOver {
                HStack(spacing: Theme.Spacing.s) {
                    Button("Encore") { deal() }.buttonStyle(.pltSecondary)
                    Button("Terminé") { dismiss() }.buttonStyle(.pltPrimary)
                }
            }
        }
        .onAppear { if total == 0 { deal() } }
        .sensoryFeedback(.success, trigger: rights)
        .sensoryFeedback(.error, trigger: wrongs)
    }

    private var display: some View {
        let isGood: Bool = missed.isEmpty
        return TillDisplay(title: isOver ? (isGood ? "Sans faute" : "Partie finie") : (queue.first?.name ?? ""),
                           digits: isOver ? "\(total - missed.count)/\(total)" : (isShowing ? (queue.first?.code ?? "") : typed),
                           note: isOver ? nil : (isShowing ? "C'était ça" : "\(queue.count) à taper"), isWrong: isShowing)
            .pltAnimation(.snappy(duration: 0.2), value: typed)
            .pltAnimation(.snappy(duration: 0.3), value: isShowing)
    }

    // MARK: Le pavé

    private var keypad: some View {
        Grid(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.s) {
            ForEach([1, 4, 7], id: \.self) { (first: Int) in
                GridRow {
                    ForEach(first..<(first + 3), id: \.self) { (digit: Int) in key("\(digit)") { press("\(digit)") } }
                }
            }
            GridRow {
                key("eye", isSymbol: true, label: "Voir le code") { fail() }
                key("0") { press("0") }
                key("delete.left", isSymbol: true, label: "Effacer") { if !isWaiting { typed = String(typed.dropLast()) } }
            }
        }
    }

    private func key(_ name: String, isSymbol: Bool = false, label: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if isSymbol { Image(systemName: name) } else { Text(name).monospacedDigit() }
            }
            .font(.title2.weight(.semibold))
            .foregroundStyle(isSymbol ? palette.textSecondary : palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(isSymbol ? palette.fill : palette.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(label ?? name)
    }

    // MARK: Jouer

    private func deal() {
        var random: SystemRandomNumberGenerator = SystemRandomNumberGenerator()
        let round: [TillCode] = TillCodes.round(codes, using: &random)
        withAnimation(.snappy) {
            queue = round
            total = round.count
            missed = []
            lines = []
            typed = ""
        }
    }

    private func press(_ digit: String) {
        guard !isWaiting, let current = queue.first else { return }
        typed += digit
        if typed.count < current.code.count { return }
        if typed == current.code { succeed(current) } else { fail() }
    }

    private func succeed(_ current: TillCode) {
        rights += 1
        if !missed.contains(current.id) { answered(current.id, true) }
        isWaiting = true
        Task { @MainActor in
            // Le temps de lire le dernier chiffre.
            try? await Task.sleep(for: .milliseconds(320))
            withAnimation(.spring(duration: 0.4, bounce: 0.2)) {
                lines.append(TillReceipt.Line(id: lines.count, name: current.name, code: current.code, isRight: !missed.contains(current.id)))
                queue.removeAll { $0.id == current.id }
            }
            typed = ""
            isWaiting = false
            if isOver && missed.isEmpty { NotificationCenter.default.post(name: .pltRain, object: nil) }
        }
    }

    /// Le bon code reste un instant, et le produit repasse à la fin.
    private func fail() {
        guard !isWaiting, let current = queue.first else { return }
        wrongs += 1
        if missed.insert(current.id).inserted { answered(current.id, false) }
        isWaiting = true
        isShowing = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            typed = ""
            isShowing = false
            queue.append(queue.removeFirst())
            isWaiting = false
        }
    }
}

/// Le papier qui sort au-dessus de l'écran. Les trois derniers articles restent visibles.
struct TillReceipt: View {
    struct Line: Identifiable, Equatable {
        let id: Int
        let name: String
        let code: String
        let isRight: Bool
    }

    private static let ink: Color = Color(hex: 0x23262E)
    private static let paper: Color = Color(hex: 0xFFFDF6)
    @ScaledMetric(relativeTo: .subheadline) private var row: CGFloat = 26
    let lines: [Line]

    var body: some View {
        let shown: [Line] = Array(lines.suffix(3))
        VStack(spacing: 0) {
            ForEach(shown) { (line: Line) in
                HStack(spacing: Theme.Spacing.s) {
                    Text(line.name).lineLimit(1)
                    Spacer(minLength: Theme.Spacing.s)
                    Text(line.code).fixedSize()
                    Image(systemName: line.isRight ? "checkmark" : "arrow.counterclockwise").font(.caption.weight(.bold)).accessibilityLabel(line.isRight ? "Su" : "À revoir")
                }
                .font(.system(.subheadline, design: .monospaced))
                .frame(height: row)
                .accessibilityElement(children: .combine)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .foregroundStyle(TillReceipt.ink)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.top, 14)
        .padding(.bottom, Theme.Spacing.xs)
        .frame(maxWidth: .infinity)
        .background(TillReceipt.paper, in: TornPaper())
        .clipped()
        .padding(.horizontal, Theme.Spacing.l)
        // La place des trois lignes est tenue : l'écran et le pavé ne bougent pas.
        .frame(height: row * 3 + 24, alignment: .bottom)
        // Le papier sort de derrière l'écran.
        .padding(.bottom, -Theme.Spacing.m)
    }
}

/// Un bord déchiré en haut.
private struct TornPaper: Shape {
    func path(in rect: CGRect) -> Path {
        let count: Int = 24
        let step: CGFloat = rect.width / CGFloat(count)
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + 6))
        for index in 0..<count {
            let x: CGFloat = rect.minX + step * CGFloat(index)
            path.addLine(to: CGPoint(x: x + step / 2, y: rect.minY))
            path.addLine(to: CGPoint(x: x + step, y: rect.minY + 6))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Non de la tête.
private struct TillShake: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let trigger: Int

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: reducesMotion || reducesAnimations ? 0 : trigger) { (view, shift: Double) in
            view.offset(x: shift)
        } keyframes: { (_: Double) in
            KeyframeTrack {
                CubicKeyframe(-9, duration: 0.06)
                CubicKeyframe(8, duration: 0.1)
                CubicKeyframe(-5, duration: 0.1)
                SpringKeyframe(0, duration: 0.3, spring: Spring(duration: 0.25, bounce: 0.3))
            }
        }
    }
}
