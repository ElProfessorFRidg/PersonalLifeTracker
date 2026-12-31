import SwiftUI
import UIKit

/// Un morceau de journée sur le cadran, en heures décimales (18.5 = 18 h 30).
struct DialSegment: Equatable {
    let startHour: Double
    let endHour: Double
    let tone: PLTTone
    /// Prévu mais pas encore fait : même couleur, en retrait.
    var isPlanned: Bool = false
}

/// Ce qui se lit à une heure du cadran, sous le doigt.
struct DialReading: Equatable {
    /// « 14:30 »
    let clock: String
    let title: String
    var caption: String = ""
    var tone: PLTTone? = nil
}

/// Géométrie du cadran 24 h, sans SwiftUI : midi en haut, minuit en bas, sens des aiguilles d'une montre.
enum DialMath {
    /// Angle en degrés, 0 à droite, croissant dans le sens horaire (repère de l'écran).
    static func degrees(hour: Double) -> Double {
        return hour / 24 * 360 + 90
    }

    static func point(hour: Double, radius: Double, center: CGPoint) -> CGPoint {
        let radians: Double = degrees(hour: hour) * .pi / 180
        return CGPoint(x: center.x + radius * cos(radians), y: center.y + radius * sin(radians))
    }

    /// L'heure sous un point, de cinq en cinq minutes. L'inverse de `point`.
    static func hour(at point: CGPoint, center: CGPoint) -> Double {
        let degrees: Double = atan2(Double(point.y - center.y), Double(point.x - center.x)) * 180 / .pi
        let turn: Double = (degrees - 90).truncatingRemainder(dividingBy: 360)
        let steps: Double = ((turn < 0 ? turn + 360 : turn) / 360 * 288).rounded()
        return steps >= 288 ? 0 : steps / 12
    }

    /// Le doigt se pose sur l'anneau : le milieu garde ses boutons, les coins défilent.
    static func isOnRing(_ point: CGPoint, size: CGSize) -> Bool {
        let side: Double = Double(min(size.width, size.height))
        let distance: Double = hypot(Double(point.x - size.width / 2), Double(point.y - size.height / 2))
        return distance > side * 0.36 && distance < side * 0.54
    }

    /// Morceau ramené dans la journée, nil s'il est vide ou entièrement dehors.
    static func clamped(_ segment: DialSegment) -> (start: Double, end: Double)? {
        let start: Double = min(max(segment.startHour, 0), 24)
        let end: Double = min(max(segment.endHour, 0), 24)
        return end > start ? (start, end) : nil
    }

    /// Heure décimale de `date` dans la journée `day`. Hors de la journée : 0 ou 24.
    static func hour(of date: Date, day: Date, calendar: Calendar) -> Double {
        let start: Date = calendar.startOfDay(for: day)
        guard let next = calendar.date(byAdding: .day, value: 1, to: start) else { return 0 }
        if date <= start { return 0 }
        if date >= next { return 24 }
        let parts: DateComponents = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600
    }
}

/// La journée sur un cadran : ce qui est fait en plein, ce qui est prévu en retrait, un point blanc pour maintenant.
/// Le contenu (chrono, prochain taf) se pose au centre. En très grand texte, il passe dessous.
struct PLTDayDial<Center: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    private let segments: [DialSegment]
    private let nowHour: Double?
    private let summary: String
    private let read: (Double) -> DialReading
    private let center: Center
    /// L'heure sous le doigt, nil quand personne ne touche.
    @State private var touched: Double?

    /// `summary` est lu par VoiceOver à la place du dessin. `read` répond à un doigt posé sur l'anneau.
    init(segments: [DialSegment], nowHour: Double?, summary: String, touched: Double? = nil,
         read: @escaping (Double) -> DialReading, @ViewBuilder center: () -> Center) {
        self.segments = segments
        self.nowHour = nowHour
        self.summary = summary
        self.read = read
        self.center = center()
        _touched = State(initialValue: touched)
    }

    var body: some View {
        let stacked: Bool = typeSize.isAccessibilitySize
        let reading: DialReading? = touched.map(read)
        return VStack(spacing: Theme.Spacing.m) {
            ZStack {
                PLTGrow { (growth: Double) in DialFace(segments: segments, nowHour: nowHour, growth: growth, touched: touched) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(summary)
                DialTouch { (hour: Double?) in touched = hour }
                    .accessibilityHidden(true)
                if !stacked {
                    middle(reading)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 206)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: stacked ? 220 : 332)
            if stacked { middle(reading) }
        }
        .frame(maxWidth: .infinity)
        // Un cran à chaque heure et à chaque changement de morceau.
        .sensoryFeedback(.selection, trigger: Tick(hour: touched.map { Int($0) }, title: reading?.title)) { (old: Tick, new: Tick) in
            new.hour != nil && old != new
        }
    }

    private struct Tick: Equatable {
        let hour: Int?
        let title: String?
    }

    /// Le contenu habituel reste en place, invisible : le cadran ne bouge pas sous le doigt.
    private func middle(_ reading: DialReading?) -> some View {
        center
            // Toute la largeur du cadran : la lecture ne se coupe pas quand le contenu habituel est court.
            .frame(maxWidth: .infinity)
            .opacity(reading == nil ? 1 : 0)
            .overlay {
                if let reading = reading {
                    VStack(spacing: Theme.Spacing.xs) {
                        Text(reading.title)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(reading.tone.map { PLTHeroColors(tone: $0, palette: palette).fill } ?? palette.textSecondary)
                            .lineLimit(2)
                        PLTHeroFigure(reading.clock)
                        if !reading.caption.isEmpty { PLTHeroCaption(reading.caption) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: reading == nil)
    }
}

/// Un appui maintenu sur l'anneau, puis le doigt tourne. Un geste plus court laisse défiler l'écran.
private struct DialTouch: UIViewRepresentable {
    let move: (Double?) -> Void

    final class Ring: UIView {
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            return DialMath.isOnRing(point, size: bounds.size)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var move: (Double?) -> Void

        init(move: @escaping (Double?) -> Void) { self.move = move }

        @objc func pressed(_ press: UILongPressGestureRecognizer) {
            guard let ring = press.view else { return }
            switch press.state {
            case .began, .changed:
                move(DialMath.hour(at: press.location(in: ring), center: CGPoint(x: ring.bounds.midX, y: ring.bounds.midY)))
            default:
                move(nil)
            }
        }
    }

    func makeCoordinator() -> Coordinator { return Coordinator(move: move) }

    func makeUIView(context: Context) -> Ring {
        let ring: Ring = Ring()
        ring.backgroundColor = .clear
        let press: UILongPressGestureRecognizer = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = 0.18
        ring.addGestureRecognizer(press)
        return ring
    }

    func updateUIView(_ ring: Ring, context: Context) {
        context.coordinator.move = move
    }
}

/// Le dessin seul. Il ne change qu'une fois par minute : à garder hors de la vue qui bat la seconde.
struct DialFace: View, Animatable {
    @Environment(\.palette) private var palette
    let segments: [DialSegment]
    let nowHour: Double?
    /// De 0 à 1 : les morceaux se déroulent depuis leur début.
    var growth: Double = 1
    /// L'heure sous le doigt : son morceau reste vif, les autres s'effacent.
    var touched: Double? = nil

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let side: Double = Double(min(size.width, size.height))
            let center: CGPoint = CGPoint(x: size.width / 2, y: size.height / 2)
            let band: Double = side * 0.068
            let radius: Double = side / 2 - band * 0.95
            drawTrack(&context, center: center, radius: radius, band: band)
            drawTicks(&context, center: center, radius: radius - band, side: side)
            for segment in segments where segment.isPlanned {
                drawSegment(segment, in: &context, center: center, radius: radius, band: band)
            }
            for segment in segments where !segment.isPlanned {
                drawSegment(segment, in: &context, center: center, radius: radius, band: band)
            }
            if let hour = touched {
                let spot: CGPoint = DialMath.point(hour: hour, radius: radius, center: center)
                fillDot(&context, at: spot, radius: band * 0.95, color: palette.background)
                fillDot(&context, at: spot, radius: band * 0.78, color: palette.textPrimary)
            } else if let hour = nowHour {
                let spot: CGPoint = DialMath.point(hour: hour, radius: radius, center: center)
                fillDot(&context, at: spot, radius: band * 0.42, color: palette.background)
                fillDot(&context, at: spot, radius: band * 0.30, color: palette.textPrimary)
            }
        }
    }

    private func drawTrack(_ context: inout GraphicsContext, center: CGPoint, radius: Double, band: Double) {
        var ring: Path = Path()
        ring.addArc(center: center, radius: radius, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
        context.stroke(ring, with: .color(palette.fill.opacity(0.6)), lineWidth: band)
    }

    private func drawTicks(_ context: inout GraphicsContext, center: CGPoint, radius: Double, side: Double) {
        for index in 0..<96 {
            let hour: Double = Double(index) / 4
            let isMain: Bool = index % 24 == 0
            let isHour: Bool = index % 4 == 0
            let length: Double = side * (isMain ? 0.036 : (isHour ? 0.022 : 0.012))
            var line: Path = Path()
            line.move(to: DialMath.point(hour: hour, radius: radius, center: center))
            line.addLine(to: DialMath.point(hour: hour, radius: radius - length, center: center))
            let isPast: Bool = nowHour.map { hour <= $0 } ?? true
            let opacity: Double = isMain ? 0.9 : (isPast ? 0.5 : 0.22)
            context.stroke(line, with: .color(palette.textSecondary.opacity(opacity)),
                           style: StrokeStyle(lineWidth: isMain ? 2.5 : 1.5, lineCap: .round))
        }
        for hour in [0, 6, 12, 18] {
            let label: Text = Text("\(hour)")
                .font(.system(size: side * 0.04, weight: .semibold, design: .rounded))
                .foregroundColor(palette.textSecondary)
            context.draw(label, at: DialMath.point(hour: Double(hour), radius: radius - side * 0.075, center: center))
        }
    }

    private func drawSegment(_ segment: DialSegment, in context: inout GraphicsContext,
                             center: CGPoint, radius: Double, band: Double) {
        guard let hours = DialMath.clamped(segment) else { return }
        // Bouts ronds dessinés dans la durée, pas en plus : un taf de 3 h couvre 3 h.
        let cap: Double = band / 2 / radius * 180 / .pi
        var from: Double = DialMath.degrees(hour: hours.start) + cap
        var to: Double = DialMath.degrees(hour: hours.start + (hours.end - hours.start) * growth) - cap
        if to < from {
            let middle: Double = (from + to) / 2
            from = middle - 0.01
            to = middle + 0.01
        }
        var arc: Path = Path()
        arc.addArc(center: center, radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        let color: Color = PLTHeroColors(tone: segment.tone, palette: palette).fill
        let isAway: Bool = touched.map { $0 < hours.start || $0 >= hours.end } ?? false
        context.stroke(arc, with: .color(color.opacity((segment.isPlanned ? 0.32 : 1) * (isAway ? 0.4 : 1))),
                       style: StrokeStyle(lineWidth: band, lineCap: .round))
    }

    private func fillDot(_ context: inout GraphicsContext, at point: CGPoint, radius: Double, color: Color) {
        let box: CGRect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: box), with: .color(color))
    }
}
