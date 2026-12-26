import SwiftUI

/// Demi-jauge à graduations : fait en plein, prévu en retrait, ce qui dépasse l'objectif en ambre. Le chiffre se pose au centre.
struct PLTArcGauge<Center: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    private let done: Double
    private let planned: Double
    private let target: Double?
    private let tone: PLTTone
    private let summary: String
    private let center: Center

    init(done: Double, planned: Double = 0, target: Double? = nil, tone: PLTTone = .work, summary: String,
         @ViewBuilder center: () -> Center) {
        self.done = max(0, done)
        self.planned = max(0, planned)
        self.target = target
        self.tone = tone
        self.summary = summary
        self.center = center()
    }

    var body: some View {
        let stacked: Bool = typeSize.isAccessibilitySize
        return VStack(spacing: Theme.Spacing.s) {
            ZStack {
                PLTGrow { (growth: Double) in
                    PLTArcTicks(done: done, planned: planned, target: target, vivid: PLTHeroColors(tone: tone, palette: palette).fill, growth: growth)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary)
                if !stacked { center.multilineTextAlignment(.center).frame(maxWidth: 190) }
            }
            .frame(width: 280, height: 216)
            if stacked { center }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Les graduations seules, qui s'allument une à une.
private struct PLTArcTicks: View, Animatable {
    @Environment(\.palette) private var palette
    let done: Double
    let planned: Double
    let target: Double?
    let vivid: Color
    var growth: Double

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    var body: some View {
        let scale: Double = PLTGauge.scale(done: done, planned: planned, target: target)
        let lit: Double = scale * growth
        return Canvas { (context: inout GraphicsContext, size: CGSize) in
            let middle: CGPoint = CGPoint(x: size.width / 2, y: 138)
            let count: Int = 61
            for index in 0..<count {
                let ratio: Double = Double(index) / Double(count - 1)
                let value: Double = ratio * scale
                let isDone: Bool = done > 0 && value <= min(done, lit)
                let isPlanned: Bool = !isDone && planned > 0 && value <= min(done + planned, lit)
                let isOver: Bool = target.map { value > $0 } ?? false
                let angle: Double = (-210 + ratio * 240) * .pi / 180
                let outer: Double = 130
                let inner: Double = isDone ? 105 : 111
                var line: Path = Path()
                line.move(to: CGPoint(x: middle.x + outer * cos(angle), y: middle.y + outer * sin(angle)))
                line.addLine(to: CGPoint(x: middle.x + inner * cos(angle), y: middle.y + inner * sin(angle)))
                let color: Color
                if isDone || isPlanned {
                    color = (isOver ? palette.warning : vivid).opacity(isDone ? 1 : 0.42)
                } else {
                    color = palette.fill
                }
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            }
        }
    }
}

/// Avancement entre deux heures, avec un curseur lumineux. Lecture seule.
struct PLTProgressTrack: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var heroTone
    let fraction: Double
    var tone: PLTTone = .work
    let summary: String

    var body: some View {
        let vivid: Color = PLTHeroColors(tone: tone, palette: palette).fill
        let track: Color = heroTone.map { PLTHeroColors(tone: $0, palette: palette).well } ?? palette.fill
        let ratio: CGFloat = CGFloat(min(max(fraction, 0), 1))
        return GeometryReader { proxy in
            let x: CGFloat = 11 + (proxy.size.width - 22) * ratio
            ZStack(alignment: .leading) {
                Capsule().fill(track).frame(height: 12)
                Capsule().fill(vivid).frame(width: x, height: 12)
                Circle()
                    .fill(palette.surfaceRaised)
                    .overlay { Circle().fill(palette.textPrimary).padding(3) }
                    .frame(width: 22, height: 22)
                    .shadow(color: vivid.opacity(0.7), radius: 8)
                    .offset(x: x - 11)
            }
            .frame(height: 22)
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }
}

/// Une barre de `PLTBarChart`.
struct PLTBarItem: Identifiable, Equatable {
    let id: Int
    let label: String
    let done: Double
    var planned: Double = 0
    /// Fait sans réponse : en pointillé orange, comme partout où des heures sont à confirmer.
    var waiting: Double = 0
    var isCurrent: Bool = false
    /// Une seule barre, plusieurs couleurs : de bas en haut. Vide : la couleur du graphique.
    var parts: [Part] = []
    /// Lu par VoiceOver : « lundi, 5 h ».
    let summary: String

    struct Part: Equatable {
        let tone: PLTTone
        let value: Double
    }
}

/// Barres arrondies : fait en plein, prévu en pointillé au-dessus. Toucher une barre la sélectionne.
struct PLTBarChart: View {
    @Environment(\.palette) private var palette
    let items: [PLTBarItem]
    var tone: PLTTone = .work
    var height: CGFloat = 116
    var selectedID: Int?
    var onSelect: ((Int) -> Void)?

    var body: some View {
        let top: Double = max(items.map { $0.done + $0.planned + $0.waiting }.max() ?? 0, 0.01)
        return PLTGrow { (growth: Double) in
            HStack(alignment: .bottom, spacing: items.count > 12 ? 3 : 8) {
                ForEach(items) { (item: PLTBarItem) in
                    column(item, top: top, growth: CGFloat(growth))
                }
            }
        }
    }

    private func column(_ item: PLTBarItem, top: Double, growth: CGFloat) -> some View {
        let radius: CGFloat = items.count > 12 ? 4 : 10
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let color: Color = tone.chart(palette)
        let doneHeight: CGFloat = CGFloat(item.done / top) * height * growth
        let plannedHeight: CGFloat = CGFloat(item.planned / top) * height * growth
        let waitingHeight: CGFloat = CGFloat(item.waiting / top) * height * growth
        let isDimmed: Bool = selectedID != nil && selectedID != item.id
        return VStack(spacing: Theme.Spacing.xs) {
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if item.planned > 0 {
                    shape.strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(height: max(6, plannedHeight - 2))
                }
                if item.waiting > 0 {
                    shape.fill(palette.warning.opacity(0.16))
                        .overlay { shape.strokeBorder(palette.warning, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
                        .frame(height: max(6, waitingHeight - 2))
                }
                if item.done > 0 {
                    if item.parts.count > 1 {
                        VStack(spacing: 0) {
                            ForEach(Array(item.parts.enumerated().reversed()), id: \.offset) { (_: Int, part: PLTBarItem.Part) in
                                Rectangle().fill(part.tone.chart(palette))
                                    .frame(height: max(6, doneHeight) * CGFloat(part.value / max(item.done, 0.01)))
                            }
                        }
                        .clipShape(shape)
                    } else {
                        shape.fill(item.parts.first?.tone.chart(palette) ?? color).frame(height: max(6, doneHeight))
                    }
                } else if item.planned + item.waiting <= 0 {
                    Capsule().fill(palette.fill).frame(height: 6)
                }
            }
            // Une ou deux barres ne deviennent pas des blocs.
            .frame(maxWidth: 72)
            .frame(height: height)
            .opacity(isDimmed ? 0.45 : 1)
            if !item.label.isEmpty {
                Text(item.label)
                    .font(.caption.weight(item.isCurrent ? .bold : .medium))
                    .foregroundStyle(item.isCurrent ? palette.textPrimary : palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { onSelect?(item.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.summary)
        .accessibilityAddTraits(onSelect == nil ? [] : .isButton)
        .accessibilityAddTraits(onSelect != nil && selectedID == item.id ? .isSelected : [])
    }
}

/// Courbe qui monte jusqu'à aujourd'hui, puis en pointillé jusqu'à la fin prévue. `points` sont des cumuls.
struct PLTAreaCurve: View {
    @Environment(\.palette) private var palette
    let points: [Double]
    var projected: [Double] = []
    var tone: PLTTone = .work
    var height: CGFloat = 132
    let summary: String

    /// Positions en fraction du cadre (0 en haut à gauche). `count` : nombre total de pas sur la largeur.
    static func positions(_ values: [Double], from offset: Int, count: Int, top: Double) -> [CGPoint] {
        let steps: Double = Double(max(count - 1, 1))
        let ceiling: Double = max(top, 0.01)
        return values.enumerated().map { (item: (offset: Int, element: Double)) -> CGPoint in
            return CGPoint(x: Double(offset + item.offset) / steps, y: 1 - min(max(item.element / ceiling, 0), 1))
        }
    }

    var body: some View {
        let vivid: Color = PLTHeroColors(tone: tone, palette: palette).fill
        let count: Int = points.count + projected.count
        let top: Double = max(points.last ?? 0, projected.last ?? 0)
        let done: [CGPoint] = PLTAreaCurve.positions(points, from: 0, count: count, top: top)
        let next: [CGPoint] = PLTAreaCurve.positions(projected, from: points.count, count: count, top: top)
        return Canvas { (context: inout GraphicsContext, size: CGSize) in
            let box: CGRect = CGRect(x: 0, y: 12, width: size.width, height: size.height - 16)
            let real: [CGPoint] = done.map { place($0, in: box) }
            guard let last = real.last, let first = real.first else { return }
            let line: Path = path(real)
            var area: Path = line
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            let shade: Gradient = Gradient(colors: [vivid.opacity(0.38), vivid.opacity(0)])
            context.fill(area, with: .linearGradient(shade, startPoint: CGPoint(x: 0, y: last.y), endPoint: CGPoint(x: 0, y: size.height)))
            if !next.isEmpty {
                context.stroke(path([last] + next.map { place($0, in: box) }), with: .color(vivid.opacity(0.7)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 8]))
            }
            context.stroke(line, with: .color(vivid), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: last.x - 13, y: last.y - 13, width: 26, height: 26)), with: .color(vivid.opacity(0.28)))
            context.fill(Path(ellipseIn: CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)), with: .color(palette.textPrimary))
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    private func place(_ point: CGPoint, in box: CGRect) -> CGPoint {
        return CGPoint(x: box.minX + point.x * box.width, y: box.minY + point.y * box.height)
    }

    private func path(_ points: [CGPoint]) -> Path {
        var line: Path = Path()
        guard let first = points.first else { return line }
        line.move(to: first)
        for point in points.dropFirst() { line.addLine(to: point) }
        return line
    }
}

/// Panneau posé sur une image ou une carte : grands coins en haut, il recouvre ce qui est dessous.
struct PLTSheetPanel<Content: View>: View {
    @Environment(\.palette) private var palette
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let shape: UnevenRoundedRectangle = UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.sheet,
                                                                   topTrailingRadius: Theme.Radius.sheet, style: .continuous)
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.top, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.l)
        .background(palette.background, in: shape)
        .overlay(alignment: .top) {
            shape.stroke(palette.edge, lineWidth: 1).mask(LinearGradient(colors: [Color.black, Color.clear], startPoint: .top, endPoint: .center))
                .allowsHitTesting(false)
        }
    }
}
