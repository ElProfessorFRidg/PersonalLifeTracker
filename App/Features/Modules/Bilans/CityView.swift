import SwiftUI

/// Le mois en ville : un immeuble par journée, des arbres pour le repos, des pointillés pour le prévu.
struct CityView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.palette) private var palette
    let blocks: [CityBlock]
    @Binding var selected: Date?
    /// L'heure du départ quand le mois se rejoue.
    @Binding var replay: Date?

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let map: CityMap = CityMap(width: Double(proxy.size.width), blocks: blocks)
            ZStack {
                PLTGrow { (growth: Double) in
                    CityDrawing(palette: palette, growth: growth, blocks: blocks, map: map, selected: selected)
                }
                .opacity(replay == nil ? 1 : 0)
                if let start = replay {
                    replayed(from: start, map: map)
                } else if let site = blocks.first(where: { $0.isRunning }) {
                    crane(site, map: map)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { (value: SpatialTapGesture.Value) in
                let point: CityPoint = CityPoint(x: Double(value.location.x), y: Double(value.location.y))
                if let block = map.hit(point, blocks: blocks) { selected = block.day }
            })
        }
        .aspectRatio(CGFloat(1 / CityMap.aspect), contentMode: .fit)
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.success, trigger: replay) { (old: Date?, new: Date?) in old != nil && new == nil }
        .task(id: replay) {
            guard let start = replay else { return }
            let left: TimeInterval = CityReplay.length(days: blocks.count) - Date().timeIntervalSince(start)
            try? await Task.sleep(for: .seconds(max(0, left)))
            if !Task.isCancelled { replay = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityAdjustableAction { (direction: AccessibilityAdjustmentDirection) in step(direction == .increment ? 1 : -1) }
    }

    /// La flèche balaie lentement pendant que ta session tourne.
    private func crane(_ site: CityBlock, map: CityMap) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        return TimelineView(.animation(minimumInterval: 1.0 / 20, paused: isStill)) { (context: TimelineViewDefaultContext) in
            let turn: Double = isStill ? 0.6 : 0.6 + 0.5 * sin(context.date.timeIntervalSinceReferenceDate / 2)
            CityCrane(palette: palette, site: site, map: map, turn: turn)
        }
        .allowsHitTesting(false)
    }

    /// La grue passe d'un jour à l'autre, les heures s'additionnent.
    private func replayed(from start: Date, map: CityMap) -> some View {
        TimelineView(.animation) { (context: TimelineViewDefaultContext) in
            let progress: Double = CityReplay.progress(elapsed: context.date.timeIntervalSince(start), days: blocks.count)
            CityReplayFrame(blocks: blocks, map: map, progress: progress)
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

/// Une image du mois rejoué.
struct CityReplayFrame: View {
    @Environment(\.palette) private var palette
    let blocks: [CityBlock]
    let map: CityMap
    let progress: Double

    var body: some View {
        let state: (block: CityBlock?, minutes: Int) = CityReplay.state(blocks, progress: progress)
        ZStack(alignment: .topLeading) {
            CityDrawing(palette: palette, isByDay: true, growth: progress, blocks: blocks, map: map, selected: nil)
            if progress < 1, let site = state.block, site.built > 0 { CityCrane(palette: palette, site: site, map: map, turn: 0.6 + sin(progress * 40) * 0.4) }
            VStack(alignment: .leading, spacing: 0) {
                Text(state.block.map { "\($0.number)" } ?? "").font(.system(.largeTitle, design: .rounded).weight(.heavy))
                Text(Formatting.duration(minutes: state.minutes)).font(.system(.subheadline, design: .rounded).weight(.semibold))
            }
            .monospacedDigit()
            .foregroundStyle(palette.textPrimary)
        }
    }
}

/// L'image envoyée : la ville à la tombée de la nuit, le mois et ses heures.
struct CityPoster: View {
    static let size: CGSize = CGSize(width: 360, height: 450)
    private static let city: Double = 312

    let title: String
    let blocks: [CityBlock]

    var body: some View {
        let map: CityMap = CityMap(width: CityPoster.city, blocks: blocks)
        VStack(spacing: 4) {
            Text(title).font(.system(size: 32, weight: .heavy, design: .rounded))
            Text(CityPoster.hours(work: blocks.reduce(0) { $0 + $1.work }, study: blocks.reduce(0) { $0 + $1.study })).font(.system(size: 17, weight: .semibold, design: .rounded)).opacity(0.85)
            Spacer(minLength: 0)
            CityDrawing(palette: Theme.dark, growth: 1, blocks: calm, map: map, selected: nil)
                .frame(width: CGFloat(map.width), height: CGFloat(map.width * CityMap.aspect))
        }
        .foregroundStyle(Color(hex: 0xFFF6E3))
        .padding(.vertical, 34)
        .frame(width: CityPoster.size.width, height: CityPoster.size.height)
        .background { CitySky(hour: 20) }
    }

    /// Sans le contour d'aujourd'hui : il ne parle qu'à toi.
    private var calm: [CityBlock] {
        return blocks.map { (block: CityBlock) -> CityBlock in
            var one: CityBlock = block
            one.isToday = false
            return one
        }
    }

    static func hours(work: Int, study: Int) -> String {
        let parts: [String?] = [work > 0 ? "\(Formatting.duration(minutes: work)) de taf" : nil, study > 0 ? "\(Formatting.duration(minutes: study)) de cours" : nil]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    @MainActor
    static func file(title: String, blocks: [CityBlock]) -> URL? { return file(CityPoster(title: title, blocks: blocks), title: title) }

    /// Le fichier à partager, nil si l'image ne se fait pas.
    @MainActor
    static func file<Poster: View>(_ poster: Poster, title: String) -> URL? {
        let renderer: ImageRenderer<Poster> = ImageRenderer(content: poster)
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
