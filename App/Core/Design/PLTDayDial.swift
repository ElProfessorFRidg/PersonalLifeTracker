import SwiftUI

/// Un morceau de journée sur le cadran, en heures décimales (18.5 = 18 h 30).
struct DialSegment: Equatable {
    let startHour: Double
    let endHour: Double
    let tone: PLTTone
    /// Prévu mais pas encore fait : même couleur, en retrait.
    var isPlanned: Bool = false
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
    private let center: Center

    /// `summary` est lu par VoiceOver à la place du dessin.
    init(segments: [DialSegment], nowHour: Double?, summary: String, @ViewBuilder center: () -> Center) {
        self.segments = segments
        self.nowHour = nowHour
        self.summary = summary
        self.center = center()
    }

    var body: some View {
        let stacked: Bool = typeSize.isAccessibilitySize
        return VStack(spacing: Theme.Spacing.m) {
            ZStack {
                PLTGrow { (growth: Double) in DialFace(segments: segments, nowHour: nowHour, growth: growth) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(summary)
                if !stacked {
                    center
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 206)
                }
            }
            .frame(maxWidth: stacked ? 220 : 332)
            .aspectRatio(1, contentMode: .fit)
            if stacked { center }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Le dessin seul. Il ne change qu'une fois par minute : à garder hors de la vue qui bat la seconde.
struct DialFace: View, Animatable {
    @Environment(\.palette) private var palette
    let segments: [DialSegment]
    let nowHour: Double?
    /// De 0 à 1 : les morceaux se déroulent depuis leur début.
    var growth: Double = 1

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
            if let hour = nowHour {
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
        context.stroke(arc, with: .color(color.opacity(segment.isPlanned ? 0.32 : 1)),
                       style: StrokeStyle(lineWidth: band, lineCap: .round))
    }

    private func fillDot(_ context: inout GraphicsContext, at point: CGPoint, radius: Double, color: Color) {
        let box: CGRect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: box), with: .color(color))
    }
}
