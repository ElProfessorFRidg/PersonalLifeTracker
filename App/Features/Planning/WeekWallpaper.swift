import SwiftUI

/// Le fond d'écran de la semaine. L'heure de l'iPhone se pose en haut, ses deux boutons en bas : rien n'est écrit là.
struct WeekWallpaper: View, Animatable {
    static let size: CGSize = CGSize(width: 390, height: 844)

    let relief: WeekRelief
    let scene: WallpaperScene
    var progress: Double = 1

    var animatableData: Double {
        get { return progress }
        set { progress = newValue }
    }

    private struct Look {
        let sky: [UInt32]
        let far: UInt32
        let study: UInt32
        let work: UInt32
        let ground: UInt32
        let star: UInt32
    }

    private var look: Look {
        switch scene {
        case .dawn: return Look(sky: [0x7FA3D9, 0xF6B7A6, 0xFFE3B8], far: 0xD798A5, study: 0xA9688F, work: 0x5F4376, ground: 0x2E2447, star: 0xFFF3D0)
        case .day: return Look(sky: [0x3F9BE0, 0x9BD5F2, 0xF2F4DA], far: 0x8CC3BF, study: 0x4E9E93, work: 0x2C7463, ground: 0x143F3B, star: 0xFFE37A)
        case .dusk: return Look(sky: [0x35245F, 0xC8476B, 0xFFA24F], far: 0xA83E63, study: 0x74305F, work: 0x452250, ground: 0x1F1233, star: 0xFFD27A)
        case .night: return Look(sky: [0x070B1E, 0x14244A, 0x2F4F7A], far: 0x25406A, study: 0x1C3157, work: 0x122241, ground: 0x080F22, star: 0xF1F4FF)
        }
    }

    // MARK: Les repères

    private static let base: CGFloat = 668
    private static let column: CGFloat = 50

    private static func x(_ index: Int) -> CGFloat { return 45 + CGFloat(index) * column }

    /// Chaque montagne monte à son tour.
    private func rise(_ index: Int) -> CGFloat {
        let local: Double = WeekPosterView.step(progress, index, of: 7, overlap: 0.55)
        return CGFloat(1 - pow(1 - local, 3))
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            sky(&context, size: size)
            astre(&context)
            context.fill(ridge(size: size) { (index: Int) -> CGFloat in 96 + 40 * CGFloat(sin(Double(index) * 1.9 + 0.6)) }, with: .color(Color(hex: look.far).opacity(0.75)))
            context.fill(ridge(size: size) { (index: Int) -> CGFloat in 40 + 14 * CGFloat(sin(Double(index) * 2.4)) }, with: .color(Color(hex: look.study).opacity(0.55)))
            for index in tallestFirst({ $0.study }) {
                mountain(&context, index: index, height: 30 + 170 * CGFloat(relief.days[index].study), color: Color(hex: look.study), shade: 0.1, isSnowy: false)
            }
            for index in tallestFirst({ $0.work }) {
                let work: Double = relief.days[index].work
                mountain(&context, index: index, height: 26 + 210 * CGFloat(work), color: Color(hex: look.work), shade: 0.2, isSnowy: work >= 0.6)
            }
            context.fill(ridge(size: size) { (index: Int) -> CGFloat in 13 + 5 * CGFloat(sin(Double(index) * 2.1 + 1)) }, with: .color(Color(hex: look.ground)))
            context.fill(Path(CGRect(x: 0, y: WeekWallpaper.base, width: size.width, height: size.height - WeekWallpaper.base)), with: .color(Color(hex: look.ground)))
            for index in relief.days.indices where relief.days[index].isFree { trees(&context, index: index) }
            for index in relief.days.indices { label(&context, index: index) }
        }
        .frame(width: WeekWallpaper.size.width, height: WeekWallpaper.size.height)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ta semaine en paysage, ciel \(scene.title.lowercased())")
        .accessibilityAddTraits(.isImage)
    }

    // MARK: Le ciel

    private func sky(_ context: inout GraphicsContext, size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: look.sky.map { Color(hex: $0) }), startPoint: .zero,
                                                                                    endPoint: CGPoint(x: 0, y: WeekWallpaper.base)))
        if scene == .night || scene == .dusk {
            for index in 0..<(scene == .night ? 60 : 18) {
                let x: CGFloat = CGFloat((index * 137 + 23) % 390)
                let y: CGFloat = CGFloat((index * 89 + 31) % (scene == .night ? 470 : 230))
                let radius: CGFloat = index % 7 == 0 ? 1.6 : 0.9
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(index % 3 == 0 ? 0.85 : 0.45)))
            }
        } else {
            let clouds: [(CGFloat, CGFloat, CGFloat)] = [(58, 352, 92), (262, 318, 116), (176, 404, 70)]
            for (x, y, width) in clouds { cloud(&context, x: x, y: y, width: width) }
        }
    }

    private func cloud(_ context: inout GraphicsContext, x: CGFloat, y: CGFloat, width: CGFloat) {
        let height: CGFloat = width * 0.2
        var shape: Path = Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: height / 2)
        shape.addEllipse(in: CGRect(x: x + width * 0.2, y: y - height * 0.7, width: width * 0.34, height: width * 0.34))
        shape.addEllipse(in: CGRect(x: x + width * 0.45, y: y - height * 0.4, width: width * 0.28, height: width * 0.28))
        context.drawLayer { (layer: inout GraphicsContext) in
            layer.opacity = 0.55
            layer.fill(shape, with: .color(.white))
        }
    }

    /// Il se lève derrière ton jour le plus libre.
    private func astre(_ context: inout GraphicsContext) {
        let up: CGFloat = CGFloat(1 - pow(1 - min(1, progress * 1.3), 3))
        let radius: CGFloat = scene == .night ? 30 : 40
        let center: CGPoint = CGPoint(x: WeekWallpaper.x(relief.sunny), y: WeekWallpaper.base - 60 - 122 * up)
        let glow: CGRect = CGRect(x: center.x - radius * 3, y: center.y - radius * 3, width: radius * 6, height: radius * 6)
        let color: Color = Color(hex: look.star)
        context.fill(Path(ellipseIn: glow), with: .radialGradient(Gradient(colors: [color.opacity(0.55), color.opacity(0)]), center: center, startRadius: radius * 0.6, endRadius: radius * 3))
        let disc: CGRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: disc), with: .color(color))
        if scene == .night {
            let craters: [(CGFloat, CGFloat, CGFloat)] = [(-12, -8, 11), (7, 3, 15), (-6, 13, 7)]
            for (dx, dy, size) in craters {
                context.fill(Path(ellipseIn: CGRect(x: center.x + dx - size / 2, y: center.y + dy - size / 2, width: size, height: size)), with: .color(Color(hex: 0xC9D2EA)))
            }
        }
    }

    // MARK: Les montagnes

    /// Les plus hautes derrière : une petite journée reste visible devant une grosse.
    private func tallestFirst(_ part: (WeekRelief.Day) -> Double) -> [Int] {
        return relief.days.indices.filter { part(relief.days[$0]) > 0 }.sorted { part(relief.days[$0]) > part(relief.days[$1]) }
    }

    /// Des pentes un peu cassées, un côté à l'ombre selon l'astre, de la neige sur les grosses journées.
    private func mountain(_ context: inout GraphicsContext, index: Int, height full: CGFloat, color: Color, shade: Double, isSnowy: Bool) {
        let height: CGFloat = full * rise(index)
        if height < 2 { return }
        let x: CGFloat = WeekWallpaper.x(index)
        let base: CGFloat = WeekWallpaper.base
        let half: CGFloat = 30 + height * 0.36
        let top: CGPoint = CGPoint(x: x, y: base - height)
        func jag(_ step: Int) -> CGFloat { return CGFloat((index * 31 + step * 17) % 9 - 4) / 4 }
        func spot(_ side: CGFloat, _ part: CGFloat, _ step: Int, _ reach: CGFloat) -> CGPoint { return CGPoint(x: x + half * side + jag(step) * reach, y: base - height * part) }
        let left: [CGPoint] = [CGPoint(x: x - half, y: base + 2), spot(-0.62, 0.3, 1, 3), spot(-0.42, 0.55, 2, 3), spot(-0.16, 0.84, 3, 2), top]
        let right: [CGPoint] = [spot(0.2, 0.8, 4, 2), spot(0.38, 0.58, 5, 3), spot(0.66, 0.27, 6, 3), CGPoint(x: x + half, y: base + 2)]
        let spine: [CGPoint] = [CGPoint(x: x + half * 0.06, y: base - height * 0.72), CGPoint(x: x - half * 0.1, y: base - height * 0.5),
                                CGPoint(x: x + half * 0.1, y: base - height * 0.25), CGPoint(x: x - half * 0.04, y: base + 2)]
        context.fill(shape(left + right), with: .color(color))
        var dark: [CGPoint] = [top]
        if relief.sunny > index {
            dark.append(contentsOf: spine)
            dark.append(contentsOf: left.prefix(4))
        } else {
            dark.append(contentsOf: right)
            dark.append(contentsOf: spine.reversed())
        }
        context.fill(shape(dark), with: .color(.black.opacity(shade)))
        if !isSnowy { return }
        let deep: CGFloat = height * 0.24
        let wide: CGFloat = half * 0.27
        let edge: [(CGFloat, CGFloat)] = [(0.95, 0.9), (0.5, 0.72), (0.2, 1.15), (-0.2, 0.75), (-0.5, 1.05), (-0.85, 0.82)]
        var cap: [CGPoint] = [CGPoint(x: x, y: top.y - 1)]
        for (dx, dy) in edge { cap.append(CGPoint(x: x + wide * dx, y: top.y + deep * dy)) }
        context.fill(shape(cap), with: .color(Color(hex: scene == .night ? 0xBFD0F2 : 0xFFF8F0)))
    }

    private func shape(_ points: [CGPoint]) -> Path {
        return Path { (path: inout Path) in
            path.addLines(points)
            path.closeSubpath()
        }
    }

    /// Une crête qui passe par les sept jours, avec un creux entre chacun.
    private func ridge(size: CGSize, height: (Int) -> CGFloat) -> Path {
        let tops: [CGPoint] = relief.days.indices.map { CGPoint(x: WeekWallpaper.x($0), y: WeekWallpaper.base - height($0)) }
        guard let first = tops.first, let last = tops.last else { return Path() }
        var points: [CGPoint] = [CGPoint(x: -8, y: first.y + (WeekWallpaper.base - first.y) * 0.4)]
        for (index, top) in tops.enumerated() {
            points.append(top)
            if index + 1 < tops.count {
                let lower: CGFloat = max(top.y, tops[index + 1].y)
                points.append(CGPoint(x: top.x + WeekWallpaper.column / 2, y: lower + (WeekWallpaper.base - lower) * 0.3))
            }
        }
        points.append(CGPoint(x: size.width + 8, y: last.y + (WeekWallpaper.base - last.y) * 0.4))
        return Path { (path: inout Path) in
            path.move(to: CGPoint(x: points[0].x, y: WeekWallpaper.base + 2))
            path.addLine(to: points[0])
            for index in 1..<points.count {
                let from: CGPoint = points[index - 1]
                let to: CGPoint = points[index]
                let half: CGFloat = (to.x - from.x) * 0.42
                path.addCurve(to: to, control1: CGPoint(x: from.x + half, y: from.y), control2: CGPoint(x: to.x - half, y: to.y))
            }
            path.addLine(to: CGPoint(x: points[points.count - 1].x, y: WeekWallpaper.base + 2))
            path.closeSubpath()
        }
    }

    /// Un jour libre : trois sapins au lieu d'une montagne.
    private func trees(_ context: inout GraphicsContext, index: Int) {
        let grown: CGFloat = rise(index)
        let pines: [(CGFloat, CGFloat)] = [(-13, 24), (12, 28), (0, 37)]
        for (dx, tall) in pines {
            let foot: CGPoint = CGPoint(x: WeekWallpaper.x(index) + dx, y: WeekWallpaper.base + 1)
            let height: CGFloat = tall * grown
            let tree: Path = Path { (path: inout Path) in
                for level in 0..<3 {
                    let bottom: CGFloat = foot.y - height * CGFloat(level) * 0.27
                    let half: CGFloat = height * (0.27 - CGFloat(level) * 0.06)
                    path.move(to: CGPoint(x: foot.x - half, y: bottom))
                    path.addLine(to: CGPoint(x: foot.x, y: bottom - height * 0.46))
                    path.addLine(to: CGPoint(x: foot.x + half, y: bottom))
                    path.closeSubpath()
                }
            }
            context.fill(tree, with: .color(Color(hex: look.ground)))
        }
    }

    // MARK: Les heures

    private func label(_ context: inout GraphicsContext, index: Int) {
        let day: WeekRelief.Day = relief.days[index]
        let x: CGFloat = WeekWallpaper.x(index)
        func write(_ text: String, size: CGFloat, weight: Font.Weight, y: CGFloat, opacity: Double) {
            context.draw(Text(text).font(.system(size: size, weight: weight, design: .rounded)).foregroundColor(.white.opacity(opacity)), at: CGPoint(x: x, y: y))
        }
        write(day.name, size: 12, weight: .bold, y: WeekWallpaper.base + 16, opacity: 0.6)
        write(day.number, size: 17, weight: .heavy, y: WeekWallpaper.base + 34, opacity: 1)
        for (line, hours) in day.hours.enumerated() {
            let size: CGFloat = hours.count > 9 ? 8 : (hours.count > 6 ? 10 : 12)
            write(hours, size: size, weight: .bold, y: WeekWallpaper.base + 53 + CGFloat(line) * 14, opacity: day.work > 0 ? 0.95 : 0.55)
        }
    }
}

/// Choisir le ciel, voir l'écran verrouillé, enregistrer.
struct WeekWallpaperView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let relief: WeekRelief

    @State private var scene: WallpaperScene = WeekRelief.scene(hour: Calendar.current.component(.hour, from: Date()))
    @State private var progress: Double = 0
    @State private var image: Image? = nil

    private var isStill: Bool { return systemReducesMotion || reducesAnimations }

    var body: some View {
        PLTScreen(title: "Fond d'écran") {
            phone
            Picker("Ciel", selection: $scene) {
                ForEach(WallpaperScene.allCases) { (one: WallpaperScene) in Text(one.title).tag(one) }
            }
            .pickerStyle(.segmented)
            if let image {
                ShareLink(item: image, preview: SharePreview("Ma semaine", image: image)) { Label("Enregistrer l'image", systemImage: "square.and.arrow.down") }
                    .buttonStyle(.pltPrimary)
            }
        }
        .sensoryFeedback(.selection, trigger: scene)
        .task(id: scene) {
            image = WeekWallpaperView.render(relief, scene: scene).map { Image(uiImage: $0) }
            await play()
        }
    }

    private var phone: some View {
        GeometryReader { (geo: GeometryProxy) in
            let scale: CGFloat = geo.size.width / WeekWallpaper.size.width
            WeekWallpaper(relief: relief, scene: scene, progress: isStill ? 1 : progress)
                .overlay(alignment: .top) { clock }
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geo.size.width, height: WeekWallpaper.size.height * scale, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(Color.black, lineWidth: 5) }
                .contentShape(Rectangle())
                .onTapGesture { Task { await play() } }
        }
        .aspectRatio(WeekWallpaper.size.width / WeekWallpaper.size.height, contentMode: .fit)
        .frame(maxWidth: 270)
        .frame(maxWidth: .infinity)
    }

    /// Comme sur l'écran verrouillé, pour voir que rien ne gêne. Absent de l'image.
    private var clock: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(spacing: 2) {
                Text(DonneesText.capitalized(DonneesText.dayTitle(timeline.date, calendar: Calendar.current))).font(.system(size: 21, weight: .semibold))
                Text(Formatting.clock(timeline.date, calendar: Calendar.current)).font(.system(size: 92, weight: .semibold, design: .rounded).monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.top, 72)
        }
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
    }

    @MainActor
    private func play() async {
        if isStill { return }
        var still: Transaction = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { progress = 0 }
        try? await Task.sleep(nanoseconds: 60_000_000)
        if Task.isCancelled { return }
        withAnimation(.linear(duration: 1.3)) { progress = 1 }
    }

    @MainActor
    static func render(_ relief: WeekRelief, scene: WallpaperScene) -> UIImage? {
        let renderer = ImageRenderer(content: WeekWallpaper(relief: relief, scene: scene))
        renderer.scale = 3
        return renderer.uiImage
    }
}

extension WeekPoster {
    /// La semaine à montrer maintenant : dès le dimanche, celle qui vient.
    @MainActor
    static func current(facts: AppFacts, now: Date, calendar: Calendar) -> WeekPoster {
        let sunday: Bool = calendar.component(.weekday, from: now) == 1
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: sunday ? 1 : 0, calendar: calendar)
        let end: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
        let shifts: [ShiftFact] = ClassDayReader.planned(facts: facts, from: monday, days: 7, calendar: calendar)
            .filter { $0.start >= monday && $0.start < end && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
        return WeekPoster(shifts: shifts, weekStart: monday, calendar: calendar)
    }
}
