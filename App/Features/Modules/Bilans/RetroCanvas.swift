import CoreMotion
import SwiftUI
import UIKit

// Les deux pinceaux des rétros, puis le spectacle à l'écran.

/// Sur l'écran.
struct RetroScreenBrush: RetroBrush {
    let context: GraphicsContext
    let font: RetroFont

    func fill(_ path: Path, _ hex: UInt32, _ alpha: Double) {
        context.fill(path, with: .color(Color(hex: hex).opacity(alpha)))
    }

    func stroke(_ path: Path, _ hex: UInt32, width: Double, _ alpha: Double) {
        context.stroke(path, with: .color(Color(hex: hex).opacity(alpha)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    func write(_ text: String, at point: CGPoint, size: Double, isStrong: Bool, isLeading: Bool, _ hex: UInt32, _ alpha: Double, angle: Double) {
        var turned: GraphicsContext = context
        turned.translateBy(x: point.x, y: point.y)
        turned.rotate(by: .radians(angle))
        turned.draw(Text(text).font(RetroType.sized(CGFloat(size), isStrong ? .black : .bold, font)).foregroundColor(Color(hex: hex).opacity(alpha)),
                    at: .zero, anchor: isLeading ? .leading : .center)
    }
}

/// Dans une image, hors de l'écran.
struct RetroImageBrush: RetroBrush {
    let context: CGContext
    let font: RetroFont

    private func color(_ hex: UInt32, _ alpha: Double) -> UIColor {
        return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: CGFloat(alpha))
    }

    func fill(_ path: Path, _ hex: UInt32, _ alpha: Double) {
        context.setFillColor(color(hex, alpha).cgColor)
        context.addPath(path.cgPath)
        context.fillPath()
    }

    func stroke(_ path: Path, _ hex: UInt32, width: Double, _ alpha: Double) {
        context.setStrokeColor(color(hex, alpha).cgColor)
        context.setLineWidth(CGFloat(width))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(path.cgPath)
        context.strokePath()
    }

    func write(_ text: String, at point: CGPoint, size: Double, isStrong: Bool, isLeading: Bool, _ hex: UInt32, _ alpha: Double, angle: Double) {
        let attributes: [NSAttributedString.Key: Any] = [.font: RetroType.font(CGFloat(size), isStrong ? .black : .bold, font), .foregroundColor: color(hex, alpha)]
        let room: CGSize = (text as NSString).size(withAttributes: attributes)
        context.saveGState()
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: CGFloat(angle))
        (text as NSString).draw(at: CGPoint(x: isLeading ? 0 : -room.width / 2, y: -room.height / 2), withAttributes: attributes)
        context.restoreGState()
    }
}

// MARK: - À l'écran

/// Le spectacle en cours : l'horloge, l'inclinaison du téléphone et les petits chocs qu'on sent dans la main.
@MainActor
final class RetroShow {
    private struct Place: Equatable {
        let page: Int
        let zone: RetroZone
    }

    /// Où se pose le doigt, lu à chaque image sans redessiner l'écran.
    var finger: CGPoint? = nil

    private let theme: RetroTheme
    private let stage: RetroStage
    private var place: Place? = nil
    private var last: Date? = nil
    private var still: (place: Place, stage: RetroStage)? = nil
    private let motion: CMMotionManager = CMMotionManager()
    private lazy var tap: UIImpactFeedbackGenerator = UIImpactFeedbackGenerator(style: .soft)
    private var quietUntil: Double = 0

    init(theme: RetroTheme) {
        self.theme = theme
        stage = RetroStage(theme: theme)
    }

    /// Lit la gravité pendant que la page est ouverte. Aucune autorisation demandée, rien n'est gardé.
    func listen(_ isOn: Bool) {
        if !isOn {
            motion.stopDeviceMotionUpdates()
        } else if motion.isDeviceMotionAvailable && !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates()
        }
    }

    func cheer() { stage.cheer() }

    func advance(to date: Date, page: Int, art: RetroArt, zone: RetroZone) -> RetroStage {
        let next: Place = Place(page: page, zone: zone)
        if place != next {
            let scene: RetroScene = RetroPlan.scene(art, in: zone, theme: theme)
            if place?.page == page { stage.adjust(scene) } else { stage.show(scene) }
            place = next
        }
        let seconds: Double = last.map { date.timeIntervalSince($0) } ?? 0
        last = date
        if seconds <= 0 { return stage }
        if let gravity = motion.deviceMotion?.gravity {
            // Le tas penche avec le téléphone, sans jamais se vider sur le côté.
            let side: Double = max(-0.5, min(0.5, gravity.x))
            // Un ballon va du côté le plus haut.
            let lean: SIMD2<Double> = SIMD2(stage.axis == nil ? side : -side, 1)
            stage.down = lean / (lean * lean).sum().squareRoot()
        }
        stage.finger = finger.map { SIMD2(Double($0.x), Double($0.y)) }
        stage.step(seconds)
        if stage.knock > 420 && stage.time > quietUntil {
            tap.impactOccurred(intensity: CGFloat(min(0.8, stage.knock / 1800)))
            quietUntil = stage.time + 0.08
        }
        return stage
    }

    /// La page déjà posée. Gardée en mémoire : le tas ne se recalcule pas à chaque dessin.
    func settled(page: Int, art: RetroArt, zone: RetroZone) -> RetroStage {
        let wanted: Place = Place(page: page, zone: zone)
        if let still, still.place == wanted { return still.stage }
        let new: RetroStage = RetroStage.settled(RetroPlan.scene(art, in: zone, theme: theme), theme: theme)
        still = (wanted, new)
        return new
    }
}

/// Les pièces d'une page, sur tout l'écran. Posées d'avance quand les animations sont réduites.
struct RetroCanvas: View {
    let page: RetroPage
    let index: Int
    let jar: RetroJar
    let zone: RetroZone
    let isStill: Bool
    let isRunning: Bool
    let show: RetroShow

    var body: some View {
        Group {
            if isStill {
                Canvas { (context: inout GraphicsContext, size: CGSize) in
                    paint(show.settled(page: index, art: page.art, zone: zone), context, size)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isRunning)) { timeline in
                    let now: Date = timeline.date
                    Canvas { (context: inout GraphicsContext, size: CGSize) in
                        paint(show.advance(to: now, page: index, art: page.art, zone: zone), context, size)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func paint(_ stage: RetroStage, _ context: GraphicsContext, _ size: CGSize) {
        RetroPaint.draw(stage, look: page.look, jar: jar, top: zone.top - 8, size: size, with: RetroScreenBrush(context: context, font: jar.theme.font))
    }
}
