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

    private static let fallTime: Double = 0.75
    private static let gap: Double = 0.07
    private static let lidTime: Double = 0.4
    private static let hopTime: Double = 0.5
    /// Largeur et hauteur du dessin, dans la largeur intérieure du bocal.
    private static let box: CGSize = CGSize(width: 1.14, height: 1.68)

    private var count: Int { return CoinJar.count(savedCents: savedCents, targetCents: targetCents) }
    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isMoving)) { timeline in
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                draw(in: &context, size: size, now: isMoving ? timeline.date : Date.distantFuture)
            }
        }
        .aspectRatio(PLTCoinJar.box.width / PLTCoinJar.box.height, contentMode: .fit)
        .contentShape(Rectangle())
        .onTapGesture { shake() }
        .onChange(of: savedCents) { (old: Int, new: Int) in
            if new > old { pour(from: old) }
        }
        .task(id: move) {
            guard move > 0 else { return }
            try? await Task.sleep(for: .seconds(PLTCoinJar.fallTime + PLTCoinJar.gap * Double(falling) + PLTCoinJar.lidTime))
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

    // MARK: Dessin

    private func draw(in context: inout GraphicsContext, size: CGSize, now: Date) {
        let unit: CGFloat = min(size.width / PLTCoinJar.box.width, size.height / PLTCoinJar.box.height)
        let origin: CGPoint = CGPoint(x: (size.width - unit) / 2, y: size.height - 0.06 * unit)
        func point(_ x: Double, _ y: Double) -> CGPoint { return CGPoint(x: origin.x + x * unit, y: origin.y - y * unit) }
        func rect(_ x: Double, _ top: Double, _ width: Double, _ height: Double) -> CGRect {
            return CGRect(origin: point(x, top), size: CGSize(width: width * unit, height: height * unit))
        }
        let glass: Path = PLTCoinJar.glass(point)
        context.fill(glass, with: .color(palette.textPrimary.opacity(0.06)))

        let sinceFall: Double = now.timeIntervalSince(fallStart)
        let sinceHop: Double = now.timeIntervalSince(hopStart)
        let euro: GraphicsContext.ResolvedText = context.resolve(
            Text(symbol).font(.system(size: CoinJar.radius * unit * min(1, 1.5 / Double(max(1, symbol.count))), weight: .heavy, design: .rounded)).foregroundStyle(PLTCoinJar.goldInk))
        for index in 0..<count {
            let spot: CoinJar.Spot = CoinJar.spots[index]
            var x: Double = spot.x
            var lift: Double = 0
            let rank: Int = index - (count - falling)
            if rank >= 0 {
                let progress: Double = (sinceFall - Double(rank) * PLTCoinJar.gap) / PLTCoinJar.fallTime
                if progress <= 0 { continue }
                let left: Double = CoinJar.drop(progress)
                lift = left * (1.75 - spot.y)
                // Elle entre par le goulot, puis va vers sa place.
                x = 0.5 + (spot.x - 0.5) * (1 - 0.6 * min(1, left))
            } else {
                let progress: Double = (sinceHop - CoinJar.noise(index, 5) * 0.06) / PLTCoinJar.hopTime
                lift = CoinJar.hop(progress) * (0.03 + 0.16 * CoinJar.noise(index, 6)) * (0.4 + spot.y / CoinJar.height)
            }
            coin(in: context, at: point(x, spot.y + lift), radius: CoinJar.radius * unit, angle: spot.angle + lift * 90, isSilver: spot.isSilver, euro: euro)
        }

        context.stroke(glass, with: .color(palette.textPrimary.opacity(0.36)), lineWidth: max(1.2, unit * 0.022))
        var shine: Path = Path()
        shine.move(to: point(0.06, 1.12))
        shine.addLine(to: point(0.06, 0.42))
        shine.move(to: point(0.06, 0.3))
        shine.addLine(to: point(0.06, 0.27))
        context.stroke(shine, with: .color(Color.white.opacity(0.4)), style: StrokeStyle(lineWidth: unit * 0.045, lineCap: .round))
        context.fill(Path(roundedRect: rect(0.12, 1.49, 0.76, 0.09), cornerRadius: 0.04 * unit), with: .color(palette.textPrimary.opacity(0.22)))
        if savedCents >= targetCents && targetCents > 0 { lid(in: context, unit: unit, sinceFall: sinceFall, rect: rect) }
    }

    /// Le couvercle descend quand la dernière pièce est posée.
    private func lid(in context: GraphicsContext, unit: CGFloat, sinceFall: Double, rect: (Double, Double, Double, Double) -> CGRect) {
        let wait: Double = falling == 0 ? 0 : PLTCoinJar.fallTime + PLTCoinJar.gap * Double(falling - 1)
        let progress: Double = min(1, max(0, (sinceFall - wait) / PLTCoinJar.lidTime))
        if progress <= 0 { return }
        let left: Double = (1 - progress) * (1 - progress)
        var layer: GraphicsContext = context
        layer.opacity = min(1, progress * 3)
        let cap: CGRect = rect(0.07, 1.6 + left * 0.3, 0.86, 0.17)
        layer.fill(Path(roundedRect: cap, cornerRadius: 0.05 * unit), with: .color(palette.work))
        var grooves: Path = Path()
        for step in 1..<12 {
            let x: CGFloat = cap.minX + cap.width * CGFloat(step) / 12
            grooves.move(to: CGPoint(x: x, y: cap.minY + cap.height * 0.25))
            grooves.addLine(to: CGPoint(x: x, y: cap.maxY - cap.height * 0.2))
        }
        layer.stroke(grooves, with: .color(Color.black.opacity(0.25)), lineWidth: max(0.8, unit * 0.012))
    }

    private func coin(in context: GraphicsContext, at center: CGPoint, radius: CGFloat, angle: Double, isSilver: Bool, euro: GraphicsContext.ResolvedText) {
        var layer: GraphicsContext = context
        layer.translateBy(x: center.x, y: center.y)
        layer.rotate(by: .degrees(angle))
        func disc(_ r: CGFloat, dy: CGFloat = 0) -> Path { return Path(ellipseIn: CGRect(x: -r, y: dy - r, width: 2 * r, height: 2 * r)) }
        layer.fill(disc(radius, dy: radius * 0.12), with: .color(isSilver ? PLTCoinJar.silverEdge : PLTCoinJar.goldEdge))
        layer.fill(disc(radius), with: .linearGradient(Gradient(colors: isSilver ? PLTCoinJar.silver : PLTCoinJar.gold),
                                                       startPoint: CGPoint(x: -radius, y: -radius), endPoint: CGPoint(x: radius, y: radius)))
        layer.stroke(disc(radius * 0.74), with: .color((isSilver ? PLTCoinJar.silverEdge : PLTCoinJar.goldEdge).opacity(0.55)), lineWidth: radius * 0.1)
        layer.draw(euro, at: .zero)
    }

    static let gold: [Color] = [Color(red: 1, green: 0.9, blue: 0.54), Color(red: 0.93, green: 0.65, blue: 0.11)]
    private static let goldEdge: Color = Color(red: 0.6, green: 0.37, blue: 0.04)
    private static let goldInk: Color = Color(red: 0.5, green: 0.31, blue: 0.05)
    static let silver: [Color] = [Color(red: 0.98, green: 0.99, blue: 1), Color(red: 0.67, green: 0.71, blue: 0.76)]
    private static let silverEdge: Color = Color(red: 0.49, green: 0.53, blue: 0.59)

    /// Épaules rondes, fond arrondi, goulot en haut.
    private static func glass(_ point: (Double, Double) -> CGPoint) -> Path {
        var path: Path = Path()
        path.move(to: point(0.16, 1.4))
        path.addLine(to: point(0.84, 1.4))
        path.addQuadCurve(to: point(1.04, 1.2), control: point(1.04, 1.4))
        path.addLine(to: point(1.04, 0.16))
        path.addQuadCurve(to: point(0.84, -0.04), control: point(1.04, -0.04))
        path.addLine(to: point(0.16, -0.04))
        path.addQuadCurve(to: point(-0.04, 0.16), control: point(-0.04, -0.04))
        path.addLine(to: point(-0.04, 1.2))
        path.addQuadCurve(to: point(0.16, 1.4), control: point(-0.04, 1.4))
        path.closeSubpath()
        return path
    }
}
