import SwiftData
import SwiftUI

/// « Les 7 prochains jours » : taf et cours en barres, férié et congé en pastille, puis les dates à ne pas rater. Toucher un jour l'ouvre.
struct AccueilDaysCard: View {
    let data: AccueilData

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    private static let barHeight: Double = 52
    /// Une journée de 8 h remplit la hauteur : une petite journée reste petite.
    private static let fullDay: Double = 480

    var body: some View {
        PLTCard {
            Text("Les 7 prochains jours")
                .font(.system(.headline, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            // En très grand texte, sept colonnes ne tiennent pas : les dates restent, le détail est dans Planning.
            if !typeSize.isAccessibilitySize {
                PLTGrow { (growth: Double) in
                    HStack(alignment: .bottom, spacing: Theme.Spacing.xs) {
                        ForEach(data.days) { (item: UpcomingDay) in
                            NavigationLink {
                                PlanningJourView(day: item.day)
                            } label: {
                                column(item, growth: growth)
                            }
                            .buttonStyle(.pltTap)
                        }
                    }
                }
                .padding(.top, Theme.Spacing.xs)
            }
            if !data.events.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xxs) {
                    ForEach(data.events) { (event: UpcomingEvent) in line(event) }
                }
                .padding(.top, Theme.Spacing.s)
            }
        }
    }

    // MARK: Un jour

    private func column(_ item: UpcomingDay, growth: Double) -> some View {
        let isToday: Bool = data.calendar.isDate(item.day, inSameDayAs: data.now)
        return VStack(spacing: Theme.Spacing.xs) {
            bars(item, growth: growth)
            Text(Formatting.formatter("EEE", calendar: data.calendar).string(from: item.day).replacingOccurrences(of: ".", with: ""))
                .font(.caption.weight(.medium))
                .foregroundStyle(isToday ? palette.textPrimary : palette.textSecondary)
            Text("\(data.calendar.component(.day, from: item.day))")
                .font(.system(.callout, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(isToday ? palette.accentOn : (item.holiday == nil ? palette.textPrimary : palette.warning))
                .frame(width: 32, height: 32)
                .background(isToday ? palette.accent : Color.clear, in: Circle())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UpcomingRules.spoken(item, calendar: data.calendar))
        .accessibilityAddTraits(.isButton)
    }

    private func bars(_ item: UpcomingDay, growth: Double) -> some View {
        let total: Int = item.workMinutes + item.studyMinutes
        // Une journée de plus de 8 h ne dépasse pas : elle garde ses proportions.
        let scale: Double = Self.barHeight / max(Self.fullDay, Double(total)) * growth
        return VStack(spacing: 2) {
            Spacer(minLength: 0)
            if total > 0 {
                Text(PlanningText.hours(total))
                    .font(.system(.caption2, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .opacity(growth)
                if item.workMinutes > 0 { bar(palette.chartWork, height: Double(item.workMinutes) * scale) }
                if item.studyMinutes > 0 { bar(palette.chartStudy, height: Double(item.studyMinutes) * scale) }
            } else if item.holiday != nil || item.isLeave {
                Image(systemName: item.holiday.map { AccueilDaysCard.holidaySymbol($0) } ?? "sun.max.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.warning)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(palette.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .scaleEffect(CGFloat(0.6 + 0.4 * growth))
            } else {
                Capsule().fill(palette.fill).frame(height: 6)
            }
        }
        .frame(height: areaHeight)
    }

    /// Des petites journées ne laissent pas de vide au-dessus : la place suit la plus longue.
    private var areaHeight: CGFloat {
        let longest: Int = data.days.map { $0.workMinutes + $0.studyMinutes }.max() ?? 0
        return CGFloat(max(36, Self.barHeight * min(1, Double(longest) / Self.fullDay) + 18))
    }

    private func bar(_ color: Color, height: Double) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color).frame(height: CGFloat(max(8, height)))
    }

    // MARK: Une date

    private func line(_ event: UpcomingEvent) -> some View {
        let style: (symbol: String, ink: Color, soft: Color) = look(event)
        return HStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Image(systemName: style.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(style.ink)
                .frame(width: 34, height: 34)
                .background(style.soft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                if let detail = event.detail {
                    Text(detail)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            Text(DonneesText.glued(event.when))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func look(_ event: UpcomingEvent) -> (symbol: String, ink: Color, soft: Color) {
        switch event.kind {
        case .holiday: return (AccueilDaysCard.holidaySymbol(event.title), palette.warning, palette.warningSoft)
        case .leave: return ("sun.max.fill", palette.warning, palette.warningSoft)
        case .schoolBreak: return ("backpack.fill", palette.study, palette.studySoft)
        case .exams: return ("graduationcap.fill", palette.study, palette.studySoft)
        case .payday: return ("eurosign", palette.work, palette.workSoft)
        case .contractEnd: return ("doc.text.fill", palette.work, palette.workSoft)
        case .todo: return ("checklist.unchecked", palette.accent, palette.accentSoft)
        case .homework: return ("pencil", palette.study, palette.studySoft)
        case .moment: return (PersonalMoment.symbol(event.title), palette.accent, palette.accentSoft)
        case .driving: return ("car.fill", palette.accent, palette.accentSoft)
        case .bigDay: return (event.symbol ?? "star.fill", palette.accent, palette.accentSoft)
        case .clock: return ("clock.arrow.2.circlepath", palette.textPrimary, palette.fill)
        }
    }

    private static func holidaySymbol(_ name: String) -> String {
        if name.hasPrefix("Noël") { return "gift.fill" }
        if name.hasPrefix("Jour de l'an") { return "party.popper.fill" }
        return "flag.fill"
    }
}

/// Neige à Noël, confettis au Nouvel An, cœurs, pétales, œufs, chauves-souris, feu d'artifice. Une fois par ouverture de l'app, quelques secondes, puis plus rien ne tourne.
struct AccueilFete: View {
    let now: Date
    let calendar: Calendar
    /// Journée dure : rien ne tombe.
    var isQuiet: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.modelContext) private var context
    @State private var start: Date?
    /// L'année vient de changer sous tes yeux.
    @State private var isMidnight: Bool = false
    @MainActor private static var hasPlayed: Bool = false
    private static let seconds: Double = 8

    var body: some View {
        ZStack {
            if let start = start, let fete = isMidnight ? Fete.fireworks : Fete.of(now, calendar: calendar) {
                TimelineView(.animation) { timeline in
                    FeteFrame(fete: fete, time: timeline.date.timeIntervalSince(start))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(.success, trigger: isMidnight) { (_: Bool, isNow: Bool) in isNow }
        .task { await waitForMidnight() }
        .task {
            if isQuiet || AccueilFete.hasPlayed || reducesMotion || reducesAnimations || Fete.of(now, calendar: calendar) == nil || isAway { return }
            // L'écran d'abord, la fête ensuite : elle ne ralentit pas l'ouverture.
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || AccueilFete.hasPlayed { return }
            AccueilFete.hasPlayed = true
            start = Date()
            try? await Task.sleep(for: .seconds(AccueilFete.seconds))
            start = nil
        }
    }

    /// L'app est ouverte le 31 au soir : le feu d'artifice part à minuit pile.
    @MainActor
    private func waitForMidnight() async {
        guard !isQuiet, !reducesMotion, !reducesAnimations, let midnight = Fete.midnight(after: Date(), calendar: calendar), !isAway else { return }
        try? await Task.sleep(for: .seconds(midnight.timeIntervalSinceNow))
        // Rouverte plus tard dans la nuit : c'est passé.
        if Task.isCancelled || Date().timeIntervalSince(midnight) > 30 { return }
        AccueilFete.hasPlayed = true
        isMidnight = true
        start = Date()
        try? await Task.sleep(for: .seconds(AccueilFete.seconds))
        start = nil
        isMidnight = false
    }

    /// En arrêt, ou en congé pour un proche.
    private var isAway: Bool {
        let from: Date = calendar.startOfDay(for: now)
        let until: Date = now
        let found: [LeaveEntry] = (try? context.fetch(FetchDescriptor<LeaveEntry>(predicate: #Predicate { $0.startDay <= until && $0.endDay >= from }))) ?? []
        return found.contains { LeaveKindChoice(rawValue: $0.kindRaw)?.isDelicate == true }
    }
}

/// Une image de la fête, à un instant donné.
struct FeteFrame: View {
    let fete: Fete
    let time: Double

    @Environment(\.palette) private var palette

    var body: some View {
        let colors: [Color] = tints
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            if fete == .fireworks { return bursts(context, size: size) }
            for index in 0..<(fete == .bats ? 26 : 70) {
                // Toujours les mêmes flocons : rien à garder en mémoire.
                let seed: Double = Double(index)
                let x: Double = chance(seed, 1)
                let speed: Double = 0.28 + 0.2 * chance(seed, 2)
                let progress: Double = (time - 3 * chance(seed, 3)) * speed
                if progress < 0 || progress > 1.05 { continue }
                let side: Double = 3 + 5 * chance(seed, 4)
                let sway: Double = sin(time * 1.4 + seed) * 14
                let spot: CGPoint = CGPoint(x: x * Double(size.width) + sway, y: progress * Double(size.height))
                let fade: Double = min(1, (1.05 - progress) * 4) * (0.35 + 0.5 * chance(seed, 5))
                var piece: GraphicsContext = context
                piece.translateBy(x: spot.x, y: spot.y)
                draw(&piece, side: side, seed: seed, color: colors[index % colors.count].opacity(fade))
            }
        }
    }

    private var tints: [Color] {
        switch fete {
        case .snow: return [Color.white]
        case .confetti, .fireworks: return [palette.work, palette.study, palette.errand, palette.warning]
        case .hearts: return [Color(hex: 0xF0466B), Color(hex: 0xFF8FA8), Color(hex: 0xE5484D)]
        case .petals: return [Color(hex: 0xFF92AB), Color(hex: 0xFFC55C), Color(hex: 0xFF7074), Color(hex: 0xF26D8D)]
        case .eggs: return [Color(hex: 0xFFB92E), Color(hex: 0x4C7DFF), Color(hex: 0xF26D8D), Color(hex: 0x36B37E)]
        case .bats: return [Color(hex: 0x8B5CF6), Color(hex: 0x6D3FD1), Color(hex: 0xF58A2B)]
        }
    }

    private func draw(_ piece: inout GraphicsContext, side: Double, seed: Double, color: Color) {
        switch fete {
        case .snow:
            piece.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: side, height: side)), with: .color(color))
        case .confetti, .fireworks:
            piece.rotate(by: .radians(time * 3 + seed))
            piece.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: side * 1.6, height: side), cornerRadius: 1.5), with: .color(color))
        case .hearts:
            piece.rotate(by: .degrees(sin(time * 2 + seed) * 18))
            let width: Double = side * 2.4
            piece.scaleBy(x: width, y: width)
            piece.fill(FeteFrame.heart, with: .color(color))
        case .petals:
            // Un pétale tourne sur lui-même en tombant : il s'amincit puis s'élargit.
            piece.rotate(by: .radians(time * 1.2 + seed))
            let turned: Double = abs(cos(time * 2 + seed))
            let height: Double = side * (0.7 + 1.3 * turned)
            piece.scaleBy(x: side * 2, y: height)
            piece.fill(FeteFrame.petal, with: .color(color))
        case .eggs:
            piece.rotate(by: .degrees(sin(time * 2.4 + seed) * 24))
            let width: Double = side * 2.2
            piece.scaleBy(x: width, y: width)
            piece.fill(FeteFrame.egg, with: .color(color))
        case .bats:
            // Les ailes battent.
            piece.rotate(by: .degrees(sin(time * 1.6 + seed) * 14))
            let beat: Double = abs(cos(time * 7 + seed))
            let width: Double = side * (3.6 + 2.4 * beat)
            piece.scaleBy(x: width, y: side * 6)
            piece.fill(FeteFrame.bat, with: .color(color))
        }
    }

    /// Six bouquets l'un après l'autre : une fusée monte, puis s'ouvre et s'éteint.
    private func bursts(_ context: GraphicsContext, size: CGSize) {
        let colors: [Color] = tints
        for index in 0..<6 {
            let seed: Double = Double(index)
            let age: Double = time - seed * 0.95
            if age < 0 || age > 2.4 { continue }
            let x: Double = (0.18 + 0.64 * chance(seed, 6)) * Double(size.width)
            let y: Double = (0.14 + 0.26 * chance(seed, 7)) * Double(size.height)
            let color: Color = colors[index % colors.count]
            if age < 0.7 {
                let rise: Double = 1 - pow(1 - age / 0.7, 2)
                let at: Double = Double(size.height) * 0.9 + (y - Double(size.height) * 0.9) * rise
                context.fill(Path(ellipseIn: CGRect(x: x - 2, y: at - 2, width: 4, height: 14)), with: .color(color.opacity(0.9)))
                continue
            }
            let open: Double = (age - 0.7) / 1.7
            let reach: Double = (1 - pow(1 - open, 3)) * (70 + 50 * chance(seed, 8))
            let dot: Double = 8 * (1 - open * 0.6)
            for ray in 0..<24 {
                let angle: Double = Double(ray) / 24 * 2 * .pi
                let far: Double = ray % 2 == 0 ? reach : reach * 0.62
                let dx: Double = cos(angle) * far
                // Les étincelles retombent un peu.
                let dy: Double = sin(angle) * far + open * open * 34
                context.fill(Path(ellipseIn: CGRect(x: x + dx - dot / 2, y: y + dy - dot / 2, width: dot, height: dot)), with: .color(color.opacity(1 - open)))
            }
        }
    }

    // MARK: Les formes, dans un carré d'un point de côté

    private static let heart: Path = Path { (p: inout Path) in
        p.move(to: CGPoint(x: 0, y: 0.5))
        p.addCurve(to: CGPoint(x: -0.5, y: -0.18), control1: CGPoint(x: -0.25, y: 0.28), control2: CGPoint(x: -0.5, y: 0.08))
        p.addCurve(to: CGPoint(x: 0, y: -0.26), control1: CGPoint(x: -0.5, y: -0.52), control2: CGPoint(x: -0.12, y: -0.56))
        p.addCurve(to: CGPoint(x: 0.5, y: -0.18), control1: CGPoint(x: 0.12, y: -0.56), control2: CGPoint(x: 0.5, y: -0.52))
        p.addCurve(to: CGPoint(x: 0, y: 0.5), control1: CGPoint(x: 0.5, y: 0.08), control2: CGPoint(x: 0.25, y: 0.28))
    }

    private static let petal: Path = Path { (p: inout Path) in
        p.move(to: CGPoint(x: -0.5, y: 0))
        p.addQuadCurve(to: CGPoint(x: 0.5, y: 0), control: CGPoint(x: 0, y: -0.6))
        p.addQuadCurve(to: CGPoint(x: -0.5, y: 0), control: CGPoint(x: 0, y: 0.6))
    }

    private static let egg: Path = Path { (p: inout Path) in
        p.move(to: CGPoint(x: 0, y: -0.6))
        p.addCurve(to: CGPoint(x: 0, y: 0.5), control1: CGPoint(x: 0.44, y: -0.5), control2: CGPoint(x: 0.62, y: 0.5))
        p.addCurve(to: CGPoint(x: 0, y: -0.6), control1: CGPoint(x: -0.62, y: 0.5), control2: CGPoint(x: -0.44, y: -0.5))
    }

    private static let bat: Path = Path { (p: inout Path) in
        p.move(to: CGPoint(x: -0.06, y: -0.18))
        p.addLine(to: CGPoint(x: -0.03, y: -0.12))
        p.addLine(to: CGPoint(x: 0.03, y: -0.12))
        p.addLine(to: CGPoint(x: 0.06, y: -0.18))
        p.addLine(to: CGPoint(x: 0.09, y: -0.06))
        p.addQuadCurve(to: CGPoint(x: 0.5, y: -0.2), control: CGPoint(x: 0.26, y: -0.02))
        p.addQuadCurve(to: CGPoint(x: 0.36, y: 0.12), control: CGPoint(x: 0.4, y: -0.04))
        p.addQuadCurve(to: CGPoint(x: 0.18, y: 0.12), control: CGPoint(x: 0.27, y: 0.02))
        p.addQuadCurve(to: CGPoint(x: 0, y: 0.22), control: CGPoint(x: 0.08, y: 0.06))
        p.addQuadCurve(to: CGPoint(x: -0.18, y: 0.12), control: CGPoint(x: -0.08, y: 0.06))
        p.addQuadCurve(to: CGPoint(x: -0.36, y: 0.12), control: CGPoint(x: -0.27, y: 0.02))
        p.addQuadCurve(to: CGPoint(x: -0.5, y: -0.2), control: CGPoint(x: -0.4, y: -0.04))
        p.addQuadCurve(to: CGPoint(x: -0.09, y: -0.06), control: CGPoint(x: -0.26, y: -0.02))
        p.closeSubpath()
    }

    /// Un tirage entre 0 et 1, le même à chaque image.
    private func chance(_ seed: Double, _ salt: Double) -> Double {
        let value: Double = sin(seed * 12.9898 + salt * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }
}
