import SwiftUI

/// Une plante en pot, de la graine à la fleur. La toucher la fait balancer.
struct PLTPlant: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let species: FocusSpecies
    let seed: Int
    let growth: Double
    var isTouchable: Bool = true

    @State private var sway: Double = 0
    @State private var touches: Int = 0

    var body: some View {
        ZStack {
            PlantCanvas(species: species, seed: seed, growth: growth)
                .rotationEffect(.degrees(sway), anchor: UnitPoint(x: 0.5, y: 1 - PlantCanvas.ground / PlantCanvas.box.height))
            Canvas { (context: inout GraphicsContext, size: CGSize) in PlantCanvas.pot(in: context, size: size, species: species) }
        }
        .aspectRatio(PlantCanvas.box.width / PlantCanvas.box.height, contentMode: .fit)
        .contentShape(Rectangle())
        .allowsHitTesting(isTouchable)
        .onTapGesture { swing() }
        .sensoryFeedback(.impact(weight: .light), trigger: touches)
        .accessibilityHidden(true)
    }

    private func swing() {
        touches += 1
        if reducesMotion || reducesAnimations { return }
        withAnimation(.easeOut(duration: 0.12)) { sway = touches % 2 == 0 ? 8 : -8 } completion: {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.28)) { sway = 0 }
        }
    }
}
