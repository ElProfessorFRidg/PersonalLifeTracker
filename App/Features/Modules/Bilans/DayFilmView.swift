import SwiftUI

/// Le film de la journée : tes lieux comme sur un plan, un point qui refait le chemin, le jour qui tombe.
struct DayFilmView: View {
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 210
    let film: DayFilm
    let hour: Double

    var body: some View {
        DayFilmDrawing(film: film, hour: hour)
            // Le plan ne grandit pas : au-delà, un nom couvre les lieux. La liste dessous les dit en grand.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(height: min(height, 300))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            // L'heure et le lieu sont écrits juste au-dessus.
            .accessibilityHidden(true)
    }
}

private struct DayFilmDrawing: View, Animatable {
    @Environment(\.palette) private var palette
    let film: DayFilm
    var hour: Double

    var animatableData: Double {
        get { return hour }
        set { hour = newValue }
    }

    private static let roads: [(width: CGFloat, from: CGPoint, to: CGPoint)] = [
        (9, CGPoint(x: 0, y: 0.30), CGPoint(x: 1, y: 0.18)), (9, CGPoint(x: 0.22, y: 0), CGPoint(x: 0.36, y: 1)),
        (6, CGPoint(x: 0.68, y: 0), CGPoint(x: 0.60, y: 1)), (6, CGPoint(x: 0, y: 0.66), CGPoint(x: 1, y: 0.50)),
        (5, CGPoint(x: 0.86, y: 0), CGPoint(x: 0.92, y: 1)), (5, CGPoint(x: 0, y: 0.02), CGPoint(x: 0.5, y: 1.1))
    ]
    private static let trees: [CGPoint] = [
        CGPoint(x: 0.08, y: 0.5), CGPoint(x: 0.12, y: 0.56), CGPoint(x: 0.47, y: 0.1), CGPoint(x: 0.52, y: 0.07),
        CGPoint(x: 0.78, y: 0.88), CGPoint(x: 0.8, y: 0.32), CGPoint(x: 0.75, y: 0.3)
    ]

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let ink: FilmInk = FilmInk(hour: hour)
            ground(&context, size: size, ink: ink)
            let points: [CGPoint] = film.spots.map { (spot: DayFilm.Spot) -> CGPoint in
                return CGPoint(x: 44 + spot.x * (size.width - 88), y: 46 + spot.y * (size.height - 108))
            }
            path(&context, points: points, ink: ink)
            for index in film.spots.indices {
                place(&context, index: index, at: points[index], ink: ink)
            }
            names(&context, points: points, size: size)
            walker(&context, points: points)
            star(&context, size: size, ink: ink)
        }
    }

    private func ground(_ context: inout GraphicsContext, size: CGSize, ink: FilmInk) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ink.ground))
        var river: Path = Path()
        river.move(to: CGPoint(x: -20, y: size.height * 0.86))
        river.addCurve(to: CGPoint(x: size.width + 20, y: size.height * 0.7),
                       control1: CGPoint(x: size.width * 0.3, y: size.height * 0.62), control2: CGPoint(x: size.width * 0.55, y: size.height * 1.12))
        context.stroke(river, with: .color(ink.water), lineWidth: 26)
        for road in DayFilmDrawing.roads {
            var line: Path = Path()
            line.move(to: CGPoint(x: road.from.x * size.width, y: road.from.y * size.height))
            line.addLine(to: CGPoint(x: road.to.x * size.width, y: road.to.y * size.height))
            context.stroke(line, with: .color(ink.road), lineWidth: road.width)
        }
        for tree in DayFilmDrawing.trees {
            context.fill(disc(CGPoint(x: tree.x * size.width, y: tree.y * size.height), 8), with: .color(ink.tree))
        }
    }

    private func disc(_ center: CGPoint, _ radius: CGFloat) -> Path {
        return Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private func bend(_ from: CGPoint, _ to: CGPoint) -> CGPoint {
        return CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2 - 26)
    }

    private func path(_ context: inout GraphicsContext, points: [CGPoint], ink: FilmInk) {
        for leg in film.legs(at: hour) {
            var line: Path = Path()
            line.move(to: points[leg.from])
            line.addQuadCurve(to: points[leg.to], control: bend(points[leg.from], points[leg.to]))
            context.stroke(line.trimmedPath(from: 0, to: leg.share), with: .color(ink.trail),
                           style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [1, 9]))
        }
    }

    private func place(_ context: inout GraphicsContext, index: Int, at point: CGPoint, ink: FilmInk) {
        let spot: DayFilm.Spot = film.spots[index]
        let tone: Color = spot.activity.tone.chart(palette)
        if ink.night > 0.1 {
            context.fill(disc(point, 56), with: .radialGradient(Gradient(colors: [Color(hex: 0xFFD678).opacity(0.55 * ink.night), Color(hex: 0xFFD678).opacity(0)]),
                                                                center: point, startRadius: 4, endRadius: 56))
        }
        context.fill(disc(point, 24), with: .color(.white))
        context.stroke(disc(point, 20.5), with: .color(tone.opacity(0.25)), lineWidth: 5)
        var ring: Path = Path()
        ring.addArc(center: point, radius: 20.5, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * film.share(of: index, at: hour)), clockwise: false)
        context.stroke(ring, with: .color(tone), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        var icon: GraphicsContext.ResolvedImage = context.resolve(Image(systemName: spot.activity.symbolName))
        icon.shading = .color(tone)
        let side: CGFloat = 17
        let ratio: CGFloat = icon.size.height > 0 ? icon.size.width / icon.size.height : 1
        let box: CGSize = ratio > 1 ? CGSize(width: side, height: side / ratio) : CGSize(width: side * ratio, height: side)
        context.draw(icon, in: CGRect(x: point.x - box.width / 2, y: point.y - box.height / 2, width: box.width, height: box.height))
    }

    /// Les noms passent après tous les lieux : aucun rond ne coupe un nom.
    private func names(_ context: inout GraphicsContext, points: [CGPoint], size: CGSize) {
        let texts: [GraphicsContext.ResolvedText] = film.spots.map { (spot: DayFilm.Spot) -> GraphicsContext.ResolvedText in
            return context.resolve(Text(spot.name).font(.caption.weight(.semibold)).foregroundStyle(Color.white))
        }
        let wanted: [CGSize] = texts.map { $0.measure(in: CGSize(width: size.width * 0.5, height: 24)) }
        let plates: [CGRect] = DayFilm.plates(points: points, sizes: wanted.map { CGSize(width: $0.width + 16, height: $0.height + 5) }, frame: size)
        for (index, plate) in plates.enumerated() {
            context.fill(Path(roundedRect: plate, cornerRadius: plate.height / 2, style: .continuous), with: .color(Color(hex: 0x141824).opacity(0.82)))
            context.draw(texts[index], in: CGRect(x: plate.minX + 8, y: plate.minY + 2.5, width: wanted[index].width, height: wanted[index].height))
        }
    }

    /// Sur le bord du lieu quand tu y es, sur la courbe quand tu bouges.
    private func walker(_ context: inout GraphicsContext, points: [CGPoint]) {
        func beside(_ index: Int) -> CGPoint { return CGPoint(x: points[index].x + 17, y: points[index].y - 17) }
        let spot: CGPoint
        let isSure: Bool
        switch film.moment(at: hour) {
        case .at(let index):
            spot = beside(index)
            isSure = true
        case .before(let index), .after(let index):
            spot = beside(index)
            isSure = false
        case .moving(let from, let to, let share, let isKnown):
            let start: CGPoint = beside(from)
            let end: CGPoint = beside(to)
            let middle: CGPoint = from == to ? start : bend(start, end)
            let t: CGFloat = CGFloat(share * share * (3 - 2 * share))
            let u: CGFloat = 1 - t
            spot = CGPoint(x: u * u * start.x + 2 * u * t * middle.x + t * t * end.x, y: u * u * start.y + 2 * u * t * middle.y + t * t * end.y)
            isSure = isKnown
        }
        var layer: GraphicsContext = context
        layer.addFilter(.shadow(color: .black.opacity(0.35), radius: 4, y: 1))
        layer.fill(disc(spot, 11), with: .color(.white))
        context.fill(disc(spot, 7.5), with: .color(Color(hex: 0xFF5A4E).opacity(isSure ? 1 : 0.35)))
    }

    private func star(_ context: inout GraphicsContext, size: CGSize, ink: FilmInk) {
        let isDay: Bool = hour >= 6.5 && hour < 20
        let share: Double = isDay ? (hour - 6.5) / 13.5 : (hour + 4).truncatingRemainder(dividingBy: 24) / 10.5
        let way: Double = min(1, share)
        let lift: Double = 8 * sin(Double.pi * way)
        let center: CGPoint = CGPoint(x: Double(size.width) * (0.06 + 0.88 * way), y: 22 - lift)
        context.fill(disc(center, 8), with: .color(Color(hex: isDay ? 0xFFDC5E : 0xE9EDFF)))
        if !isDay { context.fill(disc(CGPoint(x: center.x + 4, y: center.y - 3), 7), with: .color(ink.ground)) }
    }
}

/// Les couleurs du plan à une heure donnée.
private struct FilmInk {
    typealias RGB = (r: Double, g: Double, b: Double)

    let night: Double
    let ground: Color
    let water: Color
    let road: Color
    let tree: Color
    let trail: Color

    private static let stops: [(hour: Double, color: RGB)] = [
        (0, rgb(0x1B2342)), (5.5, rgb(0x1B2342)), (7, rgb(0xF0CDAE)), (9, rgb(0xCFE3C0)), (17, rgb(0xCFE3C0)),
        (19, rgb(0xE7A583)), (21, rgb(0x2A2C57)), (24, rgb(0x1B2342))
    ]

    init(hour: Double) {
        let dark: Double
        if hour < 5.5 || hour >= 21 {
            dark = 1
        } else if hour < 8 {
            dark = 1 - (hour - 5.5) / 2.5
        } else {
            dark = max(0, (hour - 18) / 3)
        }
        var base: RGB = FilmInk.stops[0].color
        for (one, next) in zip(FilmInk.stops, FilmInk.stops.dropFirst()) where hour >= one.hour && hour <= next.hour {
            base = FilmInk.mix(one.color, next.color, (hour - one.hour) / (next.hour - one.hour))
        }
        night = dark
        ground = FilmInk.color(base)
        water = FilmInk.color(FilmInk.mix(FilmInk.mix(base, FilmInk.rgb(0x6DB5E8), 0.6), FilmInk.rgb(0x1A3C6E), dark * 0.8))
        road = FilmInk.color(FilmInk.mix(base, (1, 1, 1), 0.45 - 0.34 * dark))
        tree = FilmInk.color(FilmInk.mix(FilmInk.mix(base, FilmInk.rgb(0x4E9A5B), 0.55), FilmInk.rgb(0x16203A), dark * 0.6))
        trail = FilmInk.color(FilmInk.mix(FilmInk.rgb(0x2B3040), (1, 1, 1), dark > 0.5 ? 1 : 0)).opacity(0.8)
    }

    private static func rgb(_ hex: UInt32) -> RGB {
        return (Double((hex >> 16) & 255) / 255, Double((hex >> 8) & 255) / 255, Double(hex & 255) / 255)
    }

    private static func mix(_ a: RGB, _ b: RGB, _ share: Double) -> RGB {
        return (a.r + (b.r - a.r) * share, a.g + (b.g - a.g) * share, a.b + (b.b - a.b) * share)
    }

    private static func color(_ value: RGB) -> Color {
        return Color(red: value.r, green: value.g, blue: value.b)
    }
}
