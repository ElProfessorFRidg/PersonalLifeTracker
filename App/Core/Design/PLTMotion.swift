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
        // L'animation reste dans le dessin : lancée avec `withAnimation`, elle ferait aussi glisser la mise en page de l'écran qui s'ouvre.
        content(isStill || isGrown ? 1 : 0)
            .animation(isStill ? nil : .smooth(duration: 0.6), value: isGrown)
            .onAppear { isGrown = true }
    }
}

/// Les deux réglages d'un seul coup : aucun `withAnimation` ne passe outre. Posé à la racine et sur chaque écran, une feuille n'hérite pas de la racine.
struct PLTStill: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations

    func body(content: Content) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        content.transaction { (change: inout Transaction) in
            if isStill { change.animation = nil }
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

/// La tuile touchée grandit jusqu'à devenir l'écran, et l'écran y retourne. À partir d'iOS 26, où le retour en glissant suit le même mouvement.
private struct PLTZoom: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let id: String
    let space: Namespace.ID
    let isSource: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reducesMotion, !reducesAnimations {
            if isSource {
                content.matchedTransitionSource(id: id, in: space)
            } else {
                content.navigationTransition(.zoom(sourceID: id, in: space))
            }
        } else {
            content
        }
    }
}

extension View {
    /// Sur la tuile.
    func pltZoomSource(_ id: String, in space: Namespace.ID) -> some View {
        return modifier(PLTZoom(id: id, space: space, isSource: true))
    }

    /// Sur l'écran qu'elle ouvre.
    func pltZoomTarget(_ id: String, in space: Namespace.ID) -> some View {
        return modifier(PLTZoom(id: id, space: space, isSource: false))
    }

    func pltAnimation<Value: Equatable>(_ animation: Animation = .smooth(duration: 0.35), value: Value) -> some View {
        return modifier(PLTAnimated(animation: animation, value: value))
    }

    func pltRise() -> some View {
        return modifier(PLTRise())
    }
}
