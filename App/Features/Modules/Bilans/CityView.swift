import SwiftUI

/// Le mois en ville : un immeuble par journée, des arbres pour le repos, des pointillés pour le prévu.
struct CityView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let blocks: [CityBlock]
    @Binding var selected: Date?

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let map: CityMap = CityMap(width: Double(proxy.size.width), blocks: blocks)
            ZStack {
                PLTGrow { (growth: Double) in
                    CityDrawing(growth: growth, blocks: blocks, map: map, selected: selected)
                }
                if let site = blocks.first(where: { $0.isRunning }) { crane(site, map: map) }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { (value: SpatialTapGesture.Value) in
                let point: CityPoint = CityPoint(x: Double(value.location.x), y: Double(value.location.y))
                if let block = map.hit(point, blocks: blocks) { selected = block.day }
            })
        }
        .aspectRatio(CGFloat(1 / CityMap.aspect), contentMode: .fit)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityAdjustableAction { (direction: AccessibilityAdjustmentDirection) in step(direction == .increment ? 1 : -1) }
    }

    /// La flèche balaie lentement pendant que ta session tourne.
    private func crane(_ site: CityBlock, map: CityMap) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        return TimelineView(.animation(minimumInterval: 1.0 / 20, paused: isStill)) { (context: TimelineViewDefaultContext) in
            let turn: Double = isStill ? 0.6 : 0.6 + 0.5 * sin(context.date.timeIntervalSinceReferenceDate / 2)
            CityCrane(site: site, map: map, turn: turn)
        }
        .allowsHitTesting(false)
    }

    /// VoiceOver : balayer vers le haut ou le bas change de jour.
    private func step(_ delta: Int) {
        let index: Int = blocks.firstIndex { $0.day == selected } ?? 0
        let next: Int = index + delta
        if blocks.indices.contains(next) { selected = blocks[next].day }
    }

    private var summary: String {
        let built: [CityBlock] = blocks.filter { $0.built > 0 }
        let total: Int = built.reduce(0) { $0 + $1.built }
        return "\(DonneesText.plural(built.count, "jour", "jours")) avec de l'activité, \(Formatting.duration(minutes: total))"
    }
}

/// Animable : les immeubles poussent du fond vers l'avant.
private struct CityDrawing: View, Animatable {
    @Environment(\.palette) private var palette
    var growth: Double
    let blocks: [CityBlock]
    let map: CityMap
    let selected: Date?

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    private static let lamp: Color = Color(hex: 0xFFD66B)
    private static let trunk: Color = Color(hex: 0x8A6242)
    private static let leaf: Color = Color(hex: 0x4AA873)
    private static let fir: Color = Color(hex: 0x3F8F68)
    private static let snow: Color = Color(hex: 0xE9F3EE)
    private static let parasol: Color = Color(hex: 0xF0705A)

    var body: some View {
        Canvas { (context: inout GraphicsContext, _: CGSize) in
            for block in CityMap.ordered(blocks) { draw(block, in: &context) }
            // Par-dessus ses voisins : le jour choisi se voit toujours en entier.
            if let chosen = blocks.first(where: { $0.day == selected }) { ring(chosen, width: 2.5, in: &context) }
        }
    }

    /// Chaque rangée part un peu après celle de derrière.
    private func share(_ block: CityBlock) -> Double {
        let rank: Double = Double(block.column + block.row) / 12
        return min(1, max(0, growth * 1.7 - rank * 0.7))
    }

    private func draw(_ block: CityBlock, in context: inout GraphicsContext) {
        let base: CityPoint = map.center(block)
        ground(block, at: base, in: &context)
        let grown: Double = share(block)
        var height: Double = 0
        if block.study > 0 {
            let floor: Double = map.height(minutes: block.study) * grown
            prism(base, height: floor, color: palette.chartStudy, block: block, isLit: block.isLate && block.work == 0, in: &context)
            height += floor
        }
        if block.work > 0 {
            let floor: Double = map.height(minutes: block.work) * grown
            prism(CityPoint(x: base.x, y: base.y - height), height: floor, color: palette.chartWork, block: block, isLit: block.isLate, in: &context)
            height += floor
        }
        if block.planned > 0 {
            let floor: Double = map.height(minutes: block.planned) * grown
            scaffold(CityPoint(x: base.x, y: base.y - height), height: floor, in: &context)
            height += floor
        }
        if !block.isBuilding && block.ground == .tree { trees(at: base, scale: grown, in: &context) }
        if !block.isBuilding && block.ground == .leave { umbrella(at: base, scale: grown, in: &context) }
        if block.isToday { ring(block, width: 1.5, in: &context) }
        if block.isBuilding || block.ground == .empty { number(block, at: base, height: height, in: &context) }
    }

    private func ring(_ block: CityBlock, width: CGFloat, in context: inout GraphicsContext) {
        let floors: [Int] = [block.study, block.work, block.planned]
        let height: Double = floors.reduce(0.0) { (sum: Double, minutes: Int) -> Double in sum + map.height(minutes: minutes) }
        context.stroke(outline(map.center(block), height: height * share(block)), with: .color(palette.textPrimary), style: StrokeStyle(lineWidth: width, lineJoin: .round))
    }

    // MARK: Sol

    private func ground(_ block: CityBlock, at base: CityPoint, in context: inout GraphicsContext) {
        let tile: Path = outline(base, height: 0)
        if block.isBuilding || block.ground == .empty {
            context.fill(tile, with: .color(palette.fill))
        } else if block.ground == .tree {
            context.fill(tile, with: .color(CityDrawing.leaf.opacity(0.25)))
        } else {
            context.fill(tile, with: .color(CityDrawing.lamp.opacity(0.4)))
        }
    }

    private func number(_ block: CityBlock, at base: CityPoint, height: Double, in context: inout GraphicsContext) {
        let isSolid: Bool = block.built > 0 && block.planned == 0
        let ink: Color = isSolid ? Color.white : palette.textSecondary
        let size: CGFloat = CGFloat(max(9, map.halfWidth * 0.34))
        let text: Text = Text("\(block.number)").font(.system(size: size, weight: .bold, design: .rounded)).foregroundStyle(ink)
        context.draw(text, at: CGPoint(x: base.x, y: base.y - height))
    }

    // MARK: Murs

    private func path(_ points: [(Double, Double)]) -> Path {
        var path: Path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    /// Le contour de l'immeuble, ou de la parcelle si la hauteur est nulle.
    private func outline(_ base: CityPoint, height: Double) -> Path {
        let (x, y, a, d): (Double, Double, Double, Double) = (base.x, base.y, map.wall, map.depth)
        return path([(x - a, y), (x, y + d), (x + a, y), (x + a, y - height), (x, y - d - height), (x - a, y - height)])
    }

    private func roof(_ base: CityPoint, height: Double) -> Path {
        return outline(CityPoint(x: base.x, y: base.y - height), height: 0)
    }

    private func wall(_ base: CityPoint, height: Double, side: Double) -> Path {
        let (x, y, a, d): (Double, Double, Double, Double) = (base.x, base.y, map.wall * side, map.depth)
        return path([(x + a, y), (x, y + d), (x, y + d - height), (x + a, y - height)])
    }

    private func prism(_ base: CityPoint, height: Double, color: Color, block: CityBlock, isLit: Bool, in context: inout GraphicsContext) {
        if height <= 0 { return }
        var layer: GraphicsContext = context
        // Heures pas encore confirmées : l'immeuble reste pâle.
        if block.isDoubtful { layer.opacity = 0.6 }
        let left: Path = wall(base, height: height, side: -1)
        let right: Path = wall(base, height: height, side: 1)
        let top: Path = roof(base, height: height)
        for face in [left, right, top] { layer.fill(face, with: .color(color)) }
        layer.fill(left, with: .color(Color.black.opacity(0.18)))
        layer.fill(right, with: .color(Color.black.opacity(0.38)))
        layer.fill(top, with: .color(Color.white.opacity(0.18)))
        windows(base, height: height, seed: block.number, isLit: isLit, in: &layer)
    }

    private func windows(_ base: CityPoint, height: Double, seed: Int, isLit: Bool, in context: inout GraphicsContext) {
        let story: Double = map.halfWidth * 0.3
        let pane: Double = story * 0.5
        let count: Int = max(0, Int((height - pane) / story))
        for floor in 0..<count {
            let low: Double = story * 0.35 + Double(floor) * story
            for column in 0..<2 {
                let from: Double = 0.18 + Double(column) * 0.4
                for side in [-1.0, 1.0] {
                    let near: CityPoint = along(base, share: from, side: side)
                    let far: CityPoint = along(base, share: from + 0.24, side: side)
                    let glass: Path = path([(near.x, near.y - low), (far.x, far.y - low), (far.x, far.y - low - pane), (near.x, near.y - low - pane)])
                    // Quelques fenêtres éteintes, toujours les mêmes.
                    let isOn: Bool = isLit && (floor * 3 + column * 5 + (side > 0 ? 1 : 0) + seed) % 4 != 0
                    context.fill(glass, with: .color(isOn ? CityDrawing.lamp : Color.white.opacity(0.2)))
                }
            }
        }
    }

    /// Un point au pied du mur, du coin de côté (0) au coin de devant (1).
    private func along(_ base: CityPoint, share: Double, side: Double) -> CityPoint {
        return CityPoint(x: base.x + side * map.wall * (1 - share), y: base.y + map.depth * share)
    }

    private func scaffold(_ base: CityPoint, height: Double, in context: inout GraphicsContext) {
        let shape: Path = outline(base, height: height)
        var edges: Path = shape
        edges.addLines([CGPoint(x: base.x - map.wall, y: base.y - height), CGPoint(x: base.x, y: base.y + map.depth - height),
                        CGPoint(x: base.x + map.wall, y: base.y - height)])
        edges.addLines([CGPoint(x: base.x, y: base.y + map.depth - height), CGPoint(x: base.x, y: base.y + map.depth)])
        context.fill(shape, with: .color(palette.chartWork.opacity(0.12)))
        context.stroke(edges, with: .color(palette.chartWork), style: StrokeStyle(lineWidth: 1.3, dash: [3, 3]))
    }

    // MARK: Repos

    private var isWinter: Bool {
        guard let first = blocks.first else { return false }
        let month: Int = Calendar.current.component(.month, from: first.day)
        return month == 12 || month <= 2
    }

    private func trees(at base: CityPoint, scale: Double, in context: inout GraphicsContext) {
        if scale <= 0 { return }
        let unit: Double = map.halfWidth / 27 * scale
        tree(at: CityPoint(x: base.x - map.wall * 0.28, y: base.y + 1), unit: unit * 0.8, in: &context)
        tree(at: CityPoint(x: base.x + map.wall * 0.24, y: base.y + 2), unit: unit, in: &context)
    }

    private func tree(at foot: CityPoint, unit: Double, in context: inout GraphicsContext) {
        let (x, y): (Double, Double) = (foot.x, foot.y)
        context.fill(Path(CGRect(x: x - unit, y: y - 4 * unit, width: 2 * unit, height: 4 * unit)), with: .color(CityDrawing.trunk))
        if isWinter {
            for level in 0..<3 {
                let step: Double = Double(level)
                let half: Double = (6 - 1.5 * step) * unit
                let bottom: Double = y - (3 + 4 * step) * unit
                let branch: Path = path([(x - half, bottom), (x + half, bottom), (x, bottom - 7 * unit)])
                context.fill(branch, with: .color(level == 2 ? CityDrawing.snow : CityDrawing.fir))
            }
        } else {
            context.fill(disc(x, y - 9 * unit, 6 * unit), with: .color(CityDrawing.leaf))
            context.fill(disc(x - 1.5 * unit, y - 11 * unit, 3 * unit), with: .color(Color.white.opacity(0.22)))
        }
    }

    private func disc(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        return Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }

    private func umbrella(at base: CityPoint, scale: Double, in context: inout GraphicsContext) {
        if scale <= 0 { return }
        let unit: Double = map.halfWidth / 27 * scale
        let pole: Path = Path { (p: inout Path) in
            p.move(to: CGPoint(x: base.x, y: base.y + 2 * unit))
            p.addLine(to: CGPoint(x: base.x, y: base.y - 16 * unit))
        }
        context.stroke(pole, with: .color(palette.textPrimary), lineWidth: 1.5)
        for slice in 0..<4 {
            let from: Double = base.x + (Double(slice) * 6 - 12) * unit
            let cloth: Path = path([(base.x, base.y - 20 * unit), (from, base.y - 11 * unit), (from + 6 * unit, base.y - 11 * unit)])
            context.fill(cloth, with: .color(slice % 2 == 0 ? CityDrawing.parasol : Color.white))
        }
    }
}

/// La grue d'aujourd'hui, posée sur ce qui est déjà construit.
private struct CityCrane: View {
    @Environment(\.palette) private var palette
    let site: CityBlock
    let map: CityMap
    let turn: Double

    var body: some View {
        Canvas { (context: inout GraphicsContext, _: CGSize) in
            let unit: Double = map.halfWidth / 27
            let base: CityPoint = map.center(site)
            let foot: Double = base.y - map.height(minutes: site.work) - map.height(minutes: site.study)
            let top: Double = foot - map.height(minutes: site.planned) - 20 * unit
            let reachX: Double = 30 * unit * cos(turn)
            let reachY: Double = -16 * unit * sin(turn)
            let hook: CGPoint = CGPoint(x: base.x + reachX * 0.8, y: top + reachY * 0.8)
            var steel: Path = Path()
            steel.move(to: CGPoint(x: base.x, y: foot))
            steel.addLine(to: CGPoint(x: base.x, y: top - 5 * unit))
            steel.move(to: CGPoint(x: base.x - reachX * 0.35, y: top - reachY * 0.35))
            steel.addLine(to: CGPoint(x: base.x + reachX, y: top + reachY))
            context.stroke(steel, with: .color(palette.warning), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            var cable: Path = Path()
            cable.move(to: CGPoint(x: base.x, y: top - 5 * unit))
            cable.addLine(to: hook)
            cable.addLine(to: CGPoint(x: hook.x, y: hook.y + 13 * unit))
            context.stroke(cable, with: .color(palette.warning), lineWidth: 1)
            let load: CGRect = CGRect(x: hook.x - 2.5 * unit, y: hook.y + 13 * unit, width: 5 * unit, height: 4 * unit)
            context.fill(Path(load), with: .color(palette.warning))
        }
    }
}

/// L'image envoyée : la ville à la tombée de la nuit, le mois et ses heures.
struct CityPoster: View {
    static let size: CGSize = CGSize(width: 360, height: 450)
    private static let city: Double = 312
    /// Des étoiles toujours au même endroit.
    private static let stars: [(x: Double, y: Double)] = [(0.1, 0.09), (0.24, 0.3), (0.42, 0.06), (0.57, 0.33), (0.71, 0.11), (0.84, 0.27), (0.93, 0.07), (0.05, 0.36)]

    let title: String
    let blocks: [CityBlock]

    var body: some View {
        let map: CityMap = CityMap(width: CityPoster.city, blocks: blocks)
        VStack(spacing: 4) {
            Text(title).font(.system(size: 32, weight: .heavy, design: .rounded))
            Text(hours).font(.system(size: 17, weight: .semibold, design: .rounded)).opacity(0.85)
            Spacer(minLength: 0)
            CityDrawing(growth: 1, blocks: calm, map: map, selected: nil)
                .frame(width: CGFloat(map.width), height: CGFloat(map.width * CityMap.aspect))
        }
        .foregroundStyle(Color(hex: 0xFFF6E3))
        .padding(.vertical, 34)
        .frame(width: CityPoster.size.width, height: CityPoster.size.height)
        .background { sky }
        .environment(\.palette, Theme.dark)
    }

    /// Sans le contour d'aujourd'hui : il ne parle qu'à toi.
    private var calm: [CityBlock] {
        return blocks.map { (block: CityBlock) -> CityBlock in
            var one: CityBlock = block
            one.isToday = false
            return one
        }
    }

    private var hours: String {
        let work: Int = blocks.reduce(0) { $0 + $1.work }
        let study: Int = blocks.reduce(0) { $0 + $1.study }
        let parts: [String?] = [work > 0 ? "\(Formatting.duration(minutes: work)) de taf" : nil, study > 0 ? "\(Formatting.duration(minutes: study)) de cours" : nil]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    private var sky: some View {
        LinearGradient(colors: [Color(hex: 0x241B4B), Color(hex: 0x5B3A78), Color(hex: 0xC46A6E)], startPoint: .top, endPoint: .bottom)
            .overlay {
                Canvas { (context: inout GraphicsContext, size: CGSize) in
                    for star in CityPoster.stars {
                        let spot: CGRect = CGRect(x: Double(size.width) * star.x, y: Double(size.height) * star.y, width: 2.5, height: 2.5)
                        context.fill(Path(ellipseIn: spot), with: .color(Color.white.opacity(0.8)))
                    }
                }
            }
    }

    /// Le fichier à partager, nil si l'image ne se fait pas.
    @MainActor
    static func file(title: String, blocks: [CityBlock]) -> URL? {
        let renderer: ImageRenderer<CityPoster> = ImageRenderer(content: CityPoster(title: title, blocks: blocks))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { return nil }
        let url: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Ma ville, \(title).png")
        return (try? data.write(to: url, options: .atomic)) == nil ? nil : url
    }
}

/// L'image prête, pour ouvrir la feuille de partage.
struct CityShot: Identifiable {
    let url: URL
    var id: String { return url.path }
}
