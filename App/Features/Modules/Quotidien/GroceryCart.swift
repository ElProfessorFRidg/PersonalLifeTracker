import SwiftUI

/// Le caddie : chaque article coché tombe dedans. Payé, il part, et un vide arrive.
/// La liste dessous dit la même chose, ce dessin est donc muet pour VoiceOver.
struct GroceryCart: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let items: [GroceryItem]
    /// Nombre de passages en caisse : le caddie roule à chaque fois.
    let trips: Int

    private static let size: CGSize = CGSize(width: 230, height: 178)
    /// Les places dans le caddie, du fond vers le dessus.
    private static let spots: [CGPoint] = [
        CGPoint(x: 90, y: 104), CGPoint(x: 122, y: 105), CGPoint(x: 154, y: 104), CGPoint(x: 186, y: 105),
        CGPoint(x: 76, y: 78), CGPoint(x: 106, y: 76), CGPoint(x: 138, y: 78), CGPoint(x: 170, y: 76), CGPoint(x: 200, y: 78),
        CGPoint(x: 92, y: 51), CGPoint(x: 122, y: 49), CGPoint(x: 154, y: 50), CGPoint(x: 184, y: 49), CGPoint(x: 138, y: 24)
    ]

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        ZStack {
            ForEach(Array(items.prefix(GroceryCart.spots.count).enumerated()), id: \.element.id) { (index: Int, item: GroceryItem) in
                GroceryPiece(aisle: Groceries.aisle(item.name))
                    .modifier(GroceryFall(angle: Double((index * 37) % 23) - 11))
                    .position(GroceryCart.spots[index])
                    .transition(.asymmetric(insertion: .identity, removal: .offset(y: -160).combined(with: .opacity)))
            }
            CartWires().stroke(palette.heroOn.opacity(0.30), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            CartFrame().stroke(palette.heroOn.opacity(0.75), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            wheel.position(x: 98, y: 164)
            wheel.position(x: 184, y: 164)
        }
        .frame(width: GroceryCart.size.width, height: GroceryCart.size.height)
        .modifier(CartRoll(trips: trips, isStill: isStill))
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .medium), trigger: items.count) { (old: Int, new: Int) in new > old }
        .accessibilityHidden(true)
    }

    private var wheel: some View {
        Circle().fill(palette.heroOn.opacity(0.75))
            .overlay { Circle().fill(palette.background).padding(6) }
            .frame(width: 20, height: 20)
    }
}

/// Il part à droite, puis revient par la gauche.
private struct CartRoll: ViewModifier {
    let trips: Int
    let isStill: Bool

    func body(content: Content) -> some View {
        if isStill {
            content
        } else {
            content.keyframeAnimator(initialValue: CGFloat.zero, trigger: trips) { view, x in
                view.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(-14, duration: 0.14)
                    CubicKeyframe(420, duration: 0.42)
                    MoveKeyframe(-420)
                    SpringKeyframe(0, duration: 0.7, spring: Spring(duration: 0.5, bounce: 0.2))
                }
            }
        }
    }
}

/// La chute, une fois, à l'arrivée. Mouvement réduit : l'article est déjà posé.
private struct GroceryFall: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isDown: Bool = false
    let angle: Double

    func body(content: Content) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let isPlaced: Bool = isDown || isStill
        return content
            .rotationEffect(.degrees(isPlaced ? angle : angle + 120))
            .offset(y: isPlaced ? 0 : -210)
            .animation(isStill ? nil : .spring(duration: 0.55, bounce: 0.35), value: isDown)
            .onAppear { isDown = true }
    }
}

/// Un article : la couleur et le dessin de son rayon.
struct GroceryPiece: View {
    let aisle: GroceryAisle

    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color(hex: GroceryPiece.tone(aisle)))
            .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.black.opacity(0.16), lineWidth: 1) }
            .overlay {
                Image(systemName: aisle.symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1D2230))
            }
            .frame(width: 32, height: 32)
    }

    static func tone(_ aisle: GroceryAisle) -> UInt32 {
        switch aisle {
        case .produce: return 0x8FD07A
        case .bakery: return 0xF1C27B
        case .fish: return 0xF59A8B
        case .dairy: return 0xF7EFD6
        case .pantry: return 0xF2A65A
        case .drinks: return 0x7CC4EE
        case .hygiene: return 0xC7A8F0
        case .home: return 0x74D3C0
        case .other: return 0xC9CFDB
        case .frozen: return 0xBFE4F7
        }
    }
}

/// La poignée, le panier et le châssis, d'un trait.
private struct CartFrame: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX + 8, y: rect.minY + 40))
        path.addLine(to: CGPoint(x: rect.minX + 38, y: rect.minY + 40))
        path.addLine(to: CGPoint(x: rect.minX + 68, y: rect.minY + 124))
        path.addLine(to: CGPoint(x: rect.minX + 208, y: rect.minY + 124))
        path.addLine(to: CGPoint(x: rect.minX + 224, y: rect.minY + 58))
        path.addLine(to: CGPoint(x: rect.minX + 45, y: rect.minY + 58))
        path.move(to: CGPoint(x: rect.minX + 68, y: rect.minY + 124))
        path.addLine(to: CGPoint(x: rect.minX + 78, y: rect.minY + 146))
        path.addLine(to: CGPoint(x: rect.minX + 204, y: rect.minY + 146))
        return path
    }
}

private struct CartWires: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        for step in 1...5 {
            let share: CGFloat = CGFloat(step) / 6
            path.move(to: CGPoint(x: rect.minX + 45 + 179 * share, y: rect.minY + 58))
            path.addLine(to: CGPoint(x: rect.minX + 68 + 140 * share, y: rect.minY + 124))
        }
        for step in 1...2 {
            let share: CGFloat = CGFloat(step) / 3
            path.move(to: CGPoint(x: rect.minX + 45 + 23 * share, y: rect.minY + 58 + 66 * share))
            path.addLine(to: CGPoint(x: rect.minX + 224 - 16 * share, y: rect.minY + 58 + 66 * share))
        }
        return path
    }
}
