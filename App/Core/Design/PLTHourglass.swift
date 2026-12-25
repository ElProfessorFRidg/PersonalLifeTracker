import CoreMotion
import SwiftUI

/// Le temps d'une session en sable : il coule de l'arrivée à la fin. Le toucher le retourne, et ce qui est fait passe en haut.
struct PLTHourglass: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let start: Date
    let end: Date
    let tone: PLTTone
    /// Retourné : le sable du haut est le temps fait.
    let isTurned: Bool
    /// Faux quand c'est le téléphone lui-même qui s'est retourné : le verre a déjà bougé.
    var turnsOnScreen: Bool = true

    @State private var turnStart: Date = Date.distantPast
    private static let turnTime: Double = 0.7

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        TimelineView(.animation(minimumInterval: isStill ? 30 : 1.0 / 30.0)) { timeline in
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                draw(in: context, size: size, now: timeline.date)
            }
        }
        .aspectRatio(1.16 / 1.76, contentMode: .fit)
        .onChange(of: isTurned) { (_: Bool, _: Bool) in
            if turnsOnScreen && !isStill { turnStart = Date() }
        }
        .accessibilityHidden(true)
    }

    private func draw(in base: GraphicsContext, size: CGSize, now: Date) {
        let left: Double = Hourglass.left(start: start, end: end, now: now)
        let progress: Double = min(1, max(0, now.timeIntervalSince(turnStart) / PLTHourglass.turnTime))
        let eased: Double = progress * progress * (3 - 2 * progress)
        // À mi-chemin le verre est couché : c'est là que le sable change de sens.
        let showsNew: Bool = eased >= 0.5
        let share: Double = isTurned == showsNew ? 1 - left : left
        var context: GraphicsContext = base
        context.translateBy(x: size.width / 2, y: size.height / 2)
        context.rotate(by: .degrees(showsNew ? eased * 180 - 180 : eased * 180))
        let unit: CGFloat = min(size.width / 1.16, size.height / 1.76)
        let glass: Path = PLTHourglass.path(Hourglass.outline, unit: unit)
        let color: Color = tone.color(palette)
        context.fill(glass, with: .color(palette.textPrimary.opacity(0.06)))

        var sand: GraphicsContext = context
        sand.clip(to: glass)
        let height: CGFloat = CGFloat(Hourglass.bulb) * unit
        let shade: GraphicsContext.Shading = .linearGradient(Gradient(colors: [color, color.opacity(0.72)]), startPoint: CGPoint(x: 0, y: -height), endPoint: CGPoint(x: 0, y: height))
        sand.fill(PLTHourglass.path(Hourglass.top(left: share), unit: unit), with: shade)
        sand.fill(PLTHourglass.path(Hourglass.bottom(left: share), unit: unit), with: shade)
        if left > 0 && left < 1 && progress >= 1 { stream(in: sand, unit: unit, share: share, color: color, now: now) }

        context.stroke(glass, with: .color(palette.textPrimary.opacity(0.4)), lineWidth: max(1.5, unit * 0.018))
        var shine: Path = Path()
        shine.move(to: CGPoint(x: -0.36 * unit, y: -0.62 * unit))
        shine.addQuadCurve(to: CGPoint(x: -0.3 * unit, y: -0.3 * unit), control: CGPoint(x: -0.4 * unit, y: -0.45 * unit))
        context.stroke(shine, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: unit * 0.035, lineCap: .round))
        for y in [-CGFloat(Hourglass.bulb) - 0.055, CGFloat(Hourglass.bulb) - 0.02] {
            let cap: CGRect = CGRect(x: -0.56 * unit, y: y * unit, width: 1.12 * unit, height: 0.075 * unit)
            context.fill(Path(roundedRect: cap, cornerRadius: 0.03 * unit), with: .color(palette.edge))
            context.fill(Path(roundedRect: cap, cornerRadius: 0.03 * unit), with: .color(palette.textPrimary.opacity(0.22)))
        }
    }

    /// Le filet, et des grains qui tombent dedans.
    private func stream(in context: GraphicsContext, unit: CGFloat, share: Double, color: Color, now: Date) {
        let floor: CGFloat = CGFloat(min(1, Hourglass.bottomLevel(left: share)) * Hourglass.bulb) * unit
        context.fill(Path(CGRect(x: -unit * 0.006, y: 0, width: unit * 0.012, height: floor)), with: .color(color.opacity(0.55)))
        let time: Double = now.timeIntervalSinceReferenceDate
        for index in 0..<9 {
            let fall: Double = (time * 1.3 + Double(index) / 9).truncatingRemainder(dividingBy: 1)
            let side: CGFloat = CGFloat(CoinJar.noise(index, 8) - 0.5) * unit * 0.03
            let size: CGFloat = unit * 0.018
            context.fill(Path(ellipseIn: CGRect(x: side - size / 2, y: CGFloat(fall * fall) * floor, width: size, height: size)), with: .color(color))
        }
    }

    private static func path(_ spots: [Hourglass.Spot], unit: CGFloat) -> Path {
        var path: Path = Path()
        for (index, spot) in spots.enumerated() {
            let point: CGPoint = CGPoint(x: spot.x * unit, y: -spot.y * unit)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// Le téléphone tenu la tête en bas. Lu dans la gravité, sans autorisation, seulement quand l'écran est ouvert.
@MainActor
@Observable
final class PhoneFlip {
    private(set) var isUpsideDown: Bool = false
    @ObservationIgnored private let motion: CMMotionManager = CMMotionManager()

    func listen(_ isOn: Bool) {
        if !isOn {
            motion.stopDeviceMotionUpdates()
            isUpsideDown = false
        } else if motion.isDeviceMotionAvailable && !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 0.2
            motion.startDeviceMotionUpdates(to: .main) { [weak self] (data: CMDeviceMotion?, _: Error?) in
                guard let up = data?.gravity.y else { return }
                MainActor.assumeIsolated { self?.feel(up) }
            }
        }
    }

    /// Deux seuils : à plat ou penché, rien ne change.
    private func feel(_ up: Double) {
        if up > 0.75 && !isUpsideDown { isUpsideDown = true }
        if up < 0.2 && isUpsideDown { isUpsideDown = false }
    }
}
