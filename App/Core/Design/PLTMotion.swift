import SwiftUI

// Le mouvement de l'app, au même endroit. Rien ne bouge si le téléphone ou l'app demandent moins d'animations.

/// Donne 0 puis 1 à la première apparition : jauges, cadran et barres se remplissent sous les yeux.
struct PLTGrow<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isGrown: Bool = false
    private let content: (Double) -> Content

    init(@ViewBuilder content: @escaping (Double) -> Content) { self.content = content }

    var body: some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        content(isStill || isGrown ? 1 : 0)
            .onAppear {
                if isGrown { return }
                withAnimation(isStill ? nil : .smooth(duration: 0.6)) { isGrown = true }
            }
    }
}

/// `.animation(_:value:)` qui respecte les deux réglages.
private struct PLTAnimated<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let animation: Animation
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reducesMotion || reducesAnimations ? nil : animation, value: value)
    }
}

/// Une carte qui arrive par le bas monte et s'éclaire. Jamais invisible : au pire, elle reste un peu estompée au bord de l'écran.
private struct PLTRise: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations

    func body(content: Content) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        content.scrollTransition(topLeading: .identity, bottomTrailing: .animated(.smooth(duration: 0.35)).threshold(.visible(0.1)),
                                 axis: .vertical) { (view: EmptyVisualEffect, phase: ScrollTransitionPhase) in
            let isIn: Bool = isStill || phase.isIdentity
            return view.opacity(isIn ? 1 : 0.35).scaleEffect(isIn ? 1 : 0.96).offset(y: isIn ? 0 : 16)
        }
    }
}

extension View {
    func pltAnimation<Value: Equatable>(_ animation: Animation = .smooth(duration: 0.35), value: Value) -> some View {
        return modifier(PLTAnimated(animation: animation, value: value))
    }

    func pltRise() -> some View {
        return modifier(PLTRise())
    }
}
