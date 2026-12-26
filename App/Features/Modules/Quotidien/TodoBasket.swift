import SwiftUI

/// La prochaine chose à faire sur une feuille, la corbeille à côté. Faite, la feuille se froisse et vole dedans.
/// Une boule par chose faite cette semaine. La liste dessous dit la même chose : le dessin est muet pour VoiceOver.
struct TodoBasket: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let next: Todo?
    let detail: String?
    /// Boules de la semaine.
    let balls: Int
    /// Un lancer de plus : une boule s'envole.
    let throwCount: Int
    @State private var shakes: Int = 0

    private static let size: CGSize = CGSize(width: 320, height: 190)
    private static let spots: [CGPoint] = [
        CGPoint(x: 246, y: 164), CGPoint(x: 268, y: 166), CGPoint(x: 257, y: 148), CGPoint(x: 280, y: 150), CGPoint(x: 238, y: 145),
        CGPoint(x: 249, y: 129), CGPoint(x: 272, y: 131), CGPoint(x: 290, y: 130), CGPoint(x: 260, y: 113)
    ]

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        ZStack {
            if let next = next {
                TodoSheet(text: next.text, detail: detail)
                    .frame(width: 190, height: 150)
                    .rotationEffect(.degrees(-2))
                    .position(x: 102, y: 100)
                    .id(next.id + "\(next.day?.timeIntervalSince1970 ?? 0)")
                    .transition(.asymmetric(insertion: .offset(y: -190).combined(with: .opacity), removal: .scale(scale: 0.2).combined(with: .opacity)))
            }
            ZStack {
                basket
                    .contentShape(Rectangle())
                    .onTapGesture { shakes += 1 }
                if !isStill { TodoThrow(count: throwCount) }
            }
            // Sans feuille, la corbeille prend le milieu.
            .offset(x: next == nil ? -104 : 0)
        }
        .frame(width: TodoBasket.size.width, height: TodoBasket.size.height)
        .frame(height: next == nil ? 104 : TodoBasket.size.height, alignment: .bottom)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: shakes)
        .accessibilityHidden(true)
    }

    private var basket: some View {
        ZStack {
            BasketRim().fill(palette.heroOn.opacity(0.14))
            ForEach(0..<min(balls, TodoBasket.spots.count), id: \.self) { (index: Int) in
                PaperBall(turn: Double(index * 47))
                    .frame(width: 27, height: 26)
                    .position(TodoBasket.spots[index])
                    // La boule qui vole arrive d'abord.
                    .transition(.asymmetric(insertion: .opacity.animation(.linear(duration: 0.05).delay(isStill ? 0 : 0.84)), removal: .opacity))
            }
            BasketMesh().stroke(palette.heroOn.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            BasketFrame().stroke(palette.heroOn.opacity(0.8), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        // Un doigt la secoue tout de suite, une boule au bout de 0,8 s.
        .modifier(BasketWobble(trigger: isStill ? 0 : shakes, wait: 0.01))
        .modifier(BasketWobble(trigger: isStill ? 0 : throwCount, wait: 0.8))
    }
}

private struct BasketWobble: ViewModifier {
    let trigger: Int
    let wait: Double

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { (view, angle: Double) in
            view.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.82, y: 0.96))
        } keyframes: { (_: Double) in
            KeyframeTrack {
                LinearKeyframe(0, duration: wait)
                CubicKeyframe(5, duration: 0.08)
                CubicKeyframe(-4, duration: 0.12)
                SpringKeyframe(0, duration: 0.4, spring: Spring(duration: 0.3, bounce: 0.4))
            }
        }
    }
}

/// Une feuille de bloc, arrachée en haut.
private struct TodoSheet: View {
    let text: String
    let detail: String?

    private static let ink: Color = Color(hex: 0x23262E)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.custom("Noteworthy-Bold", fixedSize: 21))
                .lineLimit(3)
                .minimumScaleFactor(0.6)
            if let detail = detail {
                Text(detail)
                    .font(.custom("Noteworthy-Light", fixedSize: 14))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .opacity(0.75)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(TodoSheet.ink)
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            TornSheet().fill(Color(hex: 0xFFF6D6)).shadow(color: .black.opacity(0.18), radius: 7, y: 4)
        }
    }
}

/// Le haut garde les trous du bloc.
private struct TornSheet: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        let teeth: Int = 12
        let step: CGFloat = rect.width / CGFloat(teeth)
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + 5))
        for index in 0..<teeth {
            let x: CGFloat = rect.minX + CGFloat(index) * step
            path.addLine(to: CGPoint(x: x + step * 0.3, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: x + step * 0.8, y: rect.minY), control: CGPoint(x: x + step * 0.55, y: rect.minY + 13))
            path.addLine(to: CGPoint(x: x + step, y: rect.minY + 4))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Du papier froissé : un contour cabossé et trois plis.
private struct PaperBall: View {
    let turn: Double

    var body: some View {
        ZStack {
            CrumpleShape().fill(Color(hex: 0xFFF6D6))
            CrumpleFolds().stroke(Color(hex: 0xB79F5C).opacity(0.75), lineWidth: 1)
            CrumpleShape().stroke(Color(hex: 0xB79F5C), lineWidth: 1)
        }
        .rotationEffect(.degrees(turn))
    }
}

private struct CrumpleShape: Shape {
    private static let radii: [CGFloat] = [1, 0.86, 0.98, 0.84, 1, 0.9, 0.96, 0.82, 0.99, 0.88]

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        let count: Int = CrumpleShape.radii.count
        for index in 0..<count {
            let angle: Double = Double(index) / Double(count) * 2 * Double.pi
            let reach: CGFloat = CrumpleShape.radii[index]
            let point: CGPoint = CGPoint(x: rect.midX + CGFloat(cos(angle)) * rect.width / 2 * reach, y: rect.midY + CGFloat(sin(angle)) * rect.height / 2 * reach)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

private struct CrumpleFolds: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { return CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        var path: Path = Path()
        path.addLines([at(0.12, 0.4), at(0.45, 0.52), at(0.36, 0.86)])
        path.addLines([at(0.45, 0.52), at(0.7, 0.3), at(0.62, 0.08)])
        path.addLines([at(0.7, 0.3), at(0.92, 0.6)])
        return path
    }
}

// MARK: La corbeille

private enum Basket {
    static let top: CGFloat = 104
    static let bottom: CGFloat = 182
    static let left: CGFloat = 216
    static let right: CGFloat = 312
    static let inset: CGFloat = 13
}

private struct BasketRim: Shape {
    func path(in rect: CGRect) -> Path { return Path(ellipseIn: CGRect(x: Basket.left, y: Basket.top - 9, width: Basket.right - Basket.left, height: 18)) }
}

private struct BasketFrame: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path(ellipseIn: CGRect(x: Basket.left, y: Basket.top - 9, width: Basket.right - Basket.left, height: 18))
        path.move(to: CGPoint(x: Basket.left, y: Basket.top))
        path.addLine(to: CGPoint(x: Basket.left + Basket.inset, y: Basket.bottom))
        path.addQuadCurve(to: CGPoint(x: Basket.right - Basket.inset, y: Basket.bottom), control: CGPoint(x: (Basket.left + Basket.right) / 2, y: Basket.bottom + 9))
        path.addLine(to: CGPoint(x: Basket.right, y: Basket.top))
        return path
    }
}

/// Le grillage : des fils qui se croisent.
private struct BasketMesh: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        let count: Int = 7
        for index in 0...count {
            let part: CGFloat = CGFloat(index) / CGFloat(count)
            let high: CGFloat = Basket.left + (Basket.right - Basket.left) * part
            let low: CGFloat = Basket.left + Basket.inset + (Basket.right - Basket.left - 2 * Basket.inset) * part
            path.addLines([CGPoint(x: high, y: Basket.top + 7), CGPoint(x: low, y: Basket.bottom + 2)])
        }
        // Les fils qui se croisent, deux mailles plus loin.
        for index in 0...(count - 2) {
            func high(_ step: Int) -> CGFloat { return Basket.left + (Basket.right - Basket.left) * CGFloat(step) / CGFloat(count) }
            func low(_ step: Int) -> CGFloat { return Basket.left + Basket.inset + (Basket.right - Basket.left - 2 * Basket.inset) * CGFloat(step) / CGFloat(count) }
            path.addLines([CGPoint(x: high(index), y: Basket.top + 7), CGPoint(x: low(index + 2), y: Basket.bottom + 2)])
            path.addLines([CGPoint(x: high(index + 2), y: Basket.top + 7), CGPoint(x: low(index), y: Basket.bottom + 2)])
        }
        return path
    }
}

/// Une boule monte, tourne et retombe dans la corbeille.
private struct TodoThrow: View {
    let count: Int

    private struct Flight {
        var x: CGFloat = 102
        var y: CGFloat = 100
        var scale: CGFloat = 2.4
        var angle: Double = 0
        var opacity: Double = 0
    }

    var body: some View {
        Color.clear
            .keyframeAnimator(initialValue: Flight(), trigger: count) { (view, flight: Flight) in
                view.overlay {
                    PaperBall(turn: flight.angle)
                        .frame(width: 27, height: 26)
                        .scaleEffect(flight.scale)
                        .opacity(flight.opacity)
                        .position(x: flight.x, y: flight.y)
                }
            } keyframes: { (_: Flight) in
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0, duration: 0.12)
                    LinearKeyframe(1, duration: 0.08)
                    LinearKeyframe(1, duration: 0.65)
                    LinearKeyframe(0, duration: 0.05)
                }
                KeyframeTrack(\.scale) {
                    LinearKeyframe(2.4, duration: 0.15)
                    CubicKeyframe(1.2, duration: 0.2)
                    CubicKeyframe(1, duration: 0.5)
                }
                KeyframeTrack(\.x) {
                    LinearKeyframe(102, duration: 0.28)
                    LinearKeyframe(262, duration: 0.55)
                }
                KeyframeTrack(\.y) {
                    LinearKeyframe(100, duration: 0.28)
                    CubicKeyframe(22, duration: 0.26)
                    CubicKeyframe(124, duration: 0.29)
                }
                KeyframeTrack(\.angle) {
                    LinearKeyframe(0, duration: 0.28)
                    LinearKeyframe(520, duration: 0.55)
                }
            }
            .allowsHitTesting(false)
    }
}
