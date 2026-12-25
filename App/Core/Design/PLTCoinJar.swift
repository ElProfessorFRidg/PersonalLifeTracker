import SwiftUI

/// Le bocal d'un objectif. Mettre de côté fait tomber des pièces, l'objectif atteint pose le couvercle, taper le verre fait tout sauter.
struct PLTCoinJar: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let savedCents: Int
    let targetCents: Int
    /// Gravé sur chaque pièce.
    var symbol: String = "€"
    /// Le montant monte tout seul : une pièce ne tombe que quand il y en a une de plus.
    var isLive: Bool = false

    /// Pièces en train de tomber, et depuis quand.
    @State private var falling: Int = 0
    @State private var fallStart: Date = Date.distantPast
    @State private var hopStart: Date = Date.distantPast
    @State private var isMoving: Bool = false
    /// Un mouvement chasse le précédent : seul le dernier arrête l'animation.
    @State private var move: Int = 0

    private var count: Int { return CoinJar.count(savedCents: savedCents, targetCents: targetCents) }
    private var isStill: Bool { return reducesMotion || reducesAnimations }

    private var drawing: CoinJarDrawing {
        return CoinJarDrawing(count: count, isFull: targetCents > 0 && savedCents >= targetCents, symbol: symbol, line: palette.textPrimary, lid: palette.work)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isMoving)) { timeline in
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                let now: Date = isMoving ? timeline.date : Date.distantFuture
                drawing.draw(in: context, size: size, falling: falling, sinceFall: now.timeIntervalSince(fallStart), sinceHop: now.timeIntervalSince(hopStart))
            }
        }
        .aspectRatio(CoinJarDrawing.box.width / CoinJarDrawing.box.height, contentMode: .fit)
        .contentShape(Rectangle())
        .onTapGesture { shake() }
        .onChange(of: savedCents) { (old: Int, new: Int) in
            if new > old { pour(from: old) }
        }
        .task(id: move) {
            guard move > 0 else { return }
            try? await Task.sleep(for: .seconds(CoinJarDrawing.fallTime + CoinJarDrawing.gap * Double(falling) + CoinJarDrawing.lidTime))
            if !Task.isCancelled {
                falling = 0
                isMoving = false
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: move)
        .accessibilityHidden(true)
    }

    private func pour(from old: Int) {
        let more: Int = count - CoinJar.count(savedCents: old, targetCents: targetCents)
        if isStill || (isLive && more < 1) { return }
        falling = min(14, max(1, more))
        fallStart = Date()
        isMoving = true
        move += 1
    }

    private func shake() {
        if isStill || count == 0 || falling > 0 { return }
        hopStart = Date()
        isMoving = true
        move += 1
    }
}
