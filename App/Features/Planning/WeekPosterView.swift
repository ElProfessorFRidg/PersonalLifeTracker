import SwiftUI

/// Une affiche de la semaine, dessinée en 360 sur 450 et agrandie à la largeur donnée. `progress` va de 0 à 1 : l'affiche se monte.
struct WeekPosterView: View, Animatable {
    static let size: CGSize = CGSize(width: 360, height: 450)

    let poster: WeekPoster
    let style: WeekPosterStyle
    var progress: Double = 1

    var animatableData: Double {
        get { return progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch style {
            case .station: StationPoster(poster: poster, progress: progress)
            case .fridge: FridgePoster(poster: poster, progress: progress)
            case .grid: GridPoster(poster: poster, progress: progress)
            }
        }
        .frame(width: WeekPosterView.size.width, height: WeekPosterView.size.height, alignment: .topLeading)
        .clipped()
        // Une image garde ses tailles : la même chez tout le monde.
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(poster.spoken)
        .accessibilityAddTraits(.isImage)
    }

    /// Avancement de la pièce `index` sur `count` : elles partent l'une après l'autre.
    static func step(_ progress: Double, _ index: Int, of count: Int, overlap: Double = 0.5) -> Double {
        let delay: Double = count <= 1 ? 0 : (1 - overlap) * Double(index) / Double(count - 1)
        return max(0, min(1, (progress - delay) / overlap))
    }
}

/// Les trois affiches qui se suivent, en vignette.
struct WeekPosterThumb: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let width: CGFloat

    private static let sample: WeekPoster = {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.weekStart(for: Date(), calendar: calendar)
        func shift(_ day: Int, _ from: Int, _ hours: Double, _ activity: ActivityType) -> ShiftFact {
            let start: Date = calendar.date(byAdding: DateComponents(day: day, hour: from), to: monday) ?? monday
            return ShiftFact(start: start, end: start.addingTimeInterval(hours * 3600), activity: activity)
        }
        return WeekPoster(shifts: [shift(0, 18, 3, .work), shift(1, 8, 4, .education), shift(3, 8, 4, .education), shift(3, 18, 3, .work),
                                   shift(5, 9, 5, .work)], weekStart: monday, calendar: calendar)
    }()

    var body: some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let scale: CGFloat = width / WeekPosterView.size.width
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: isStill ? 86_400 : 2.2)) { timeline in
            let turn: Int = isStill ? 1 : Int(timeline.date.timeIntervalSinceReferenceDate / 2.2)
            let style: WeekPosterStyle = WeekPosterStyle.allCases[turn % WeekPosterStyle.allCases.count]
            ZStack {
                WeekPosterView(poster: WeekPosterThumb.sample, style: style)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: width, height: WeekPosterView.size.height * scale, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .id(style)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
            .animation(isStill ? nil : .smooth(duration: 0.45), value: style)
        }
    }
}

private enum PosterInk {
    /// Couleurs fixes : l'image part dans une conversation, pas dans le thème de l'app.
    static func color(_ activity: ActivityType, onDark: Bool) -> Color {
        switch activity {
        case .work: return Color(hex: onDark ? 0x4BE39C : 0x12A06A)
        case .education: return Color(hex: onDark ? 0xFF8FCF : 0xE2559B)
        case .shopping: return Color(hex: onDark ? 0x86C5FF : 0x2F7FD6)
        case .personal, .travel, .unknown: return Color(hex: onDark ? 0xB9C4D0 : 0x7A6E60)
        }
    }

    static func symbol(_ activity: ActivityType) -> String {
        switch activity {
        case .work: return "briefcase.fill"
        case .education: return "book.fill"
        case .shopping: return "cart.fill"
        case .personal: return "person.fill"
        case .travel: return "tram.fill"
        case .unknown: return "circle.fill"
        }
    }
}

// MARK: Gare

/// Le tableau des départs : des affichettes qui tournent jusqu'à la bonne lettre.
private struct StationPoster: View {
    let poster: WeekPoster
    let progress: Double

    private struct Line: Identifiable {
        let id: Int
        let name: String
        let number: String
        let span: WeekPosterSpan?
    }

    private var lines: [Line] {
        var result: [Line] = []
        for day in poster.days {
            let spans: [WeekPosterSpan?] = day.spans.isEmpty ? [nil] : day.spans
            for (index, span) in spans.enumerated() {
                let number: String = day.number.count == 1 ? " " + day.number : day.number
                result.append(Line(id: result.count, name: index == 0 ? day.name.uppercased() : "   ", number: index == 0 ? number : "  ", span: span))
            }
        }
        return result
    }

    var body: some View {
        let lines: [Line] = self.lines
        let height: CGFloat = min(46, 352 / CGFloat(max(7, lines.count)))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(poster.title).font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                if let total = poster.total {
                    Text(total).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0x4BE39C)).fixedSize()
                }
            }
            .frame(height: 30)
            .padding(.bottom, 14)
            ForEach(lines) { (line: Line) in
                row(line, count: lines.count, height: height)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 24)
        .frame(width: WeekPosterView.size.width, height: WeekPosterView.size.height, alignment: .topLeading)
        .background(LinearGradient(colors: [Color(hex: 0x182029), Color(hex: 0x0B0F14)], startPoint: .top, endPoint: .bottom))
    }

    private func row(_ line: Line, count: Int, height: CGFloat) -> some View {
        let local: Double = WeekPosterView.step(progress, line.id, of: count, overlap: 0.6)
        let flap: CGFloat = min(27, height * 0.74)
        let amber: Color = Color(hex: 0xFFD23E)
        return HStack(spacing: 8) {
            flaps(line.name, .white, flap, local)
            flaps(line.number, .white, flap, local)
            if let span = line.span {
                flaps(WeekPoster.clock(span.start), amber, flap, local)
                flaps(WeekPoster.clock(span.end), amber, flap, local)
                Image(systemName: PosterInk.symbol(span.activity))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(PosterInk.color(span.activity, onDark: true))
                    .frame(maxWidth: .infinity)
                    .opacity(local)
            } else {
                flaps("REPOS", Color(hex: 0x7F90A1), flap, local)
            }
        }
        .frame(height: height)
    }

    private func flaps(_ text: String, _ color: Color, _ height: CGFloat, _ local: Double) -> some View {
        HStack(spacing: 1.5) {
            ForEach(Array(text.enumerated()), id: \.offset) { (index: Int, letter: Character) in
                let left: Int = Int((max(0, 1 - local) * Double(9 + index * 2)).rounded(.up))
                SplitFlap(letter: WeekPoster.flap(letter, stepsLeft: left), color: color, height: height)
            }
        }
    }
}

private struct SplitFlap: View {
    let letter: Character
    let color: Color
    let height: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(stops: [.init(color: Color(hex: 0x323C47), location: 0), .init(color: Color(hex: 0x262E37), location: 0.5),
                                             .init(color: Color(hex: 0x1B2128), location: 0.5), .init(color: Color(hex: 0x222A32), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            Text(String(letter)).font(.system(size: height * 0.68, weight: .bold, design: .monospaced)).foregroundStyle(color)
            Rectangle().fill(Color(hex: 0x0B0F14)).frame(height: 1)
        }
        .frame(width: height * 0.615, height: height)
    }
}

// MARK: Frigo

/// Sept post-it et un total, tenus par des aimants.
private struct FridgePoster: View {
    let poster: WeekPoster
    let progress: Double

    private static let papers: [UInt32] = [0xFFE27A, 0xFFB9D5, 0xAEE6FF, 0xC9F2A9, 0xFFD3A6, 0xFFE27A, 0xDCCBFF, 0xFFFFFF]
    private static let magnets: [UInt32] = [0xE5484D, 0x2F6FED, 0x12A594]
    private static let tilts: [Double] = [-3, 2, -1.5, 2.5, -2, 3, -2.5, 2]
    private static let ink: Color = Color(hex: 0x24303A)

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0xE4EAED), Color(hex: 0xBFC9CE)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(poster.title).font(.system(size: 20, weight: .heavy, design: .rounded)).foregroundStyle(FridgePoster.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 324, alignment: .leading)
                .offset(x: 18, y: 22)
            ForEach(Array(poster.days.enumerated()), id: \.offset) { (index: Int, day: WeekPosterDay) in
                note(index) {
                    Text("\(day.name) \(day.number)").font(.custom("Noteworthy-Bold", fixedSize: 17))
                    if day.spans.isEmpty {
                        Text("repos !").font(.custom("Noteworthy-Light", fixedSize: 16))
                    }
                    ForEach(Array(day.spans.prefix(3).enumerated()), id: \.offset) { (_: Int, span: WeekPosterSpan) in line(span) }
                }
            }
            if let total = poster.total {
                note(7) {
                    Text("Total").font(.custom("Noteworthy-Bold", fixedSize: 17))
                    Text(total).font(.custom("Noteworthy-Light", fixedSize: 16)).lineLimit(2)
                }
            }
        }
    }

    private func line(_ span: WeekPosterSpan) -> some View {
        HStack(spacing: 4) {
            Circle().fill(PosterInk.color(span.activity, onDark: false)).frame(width: 7, height: 7)
            Text("\(WeekPoster.short(span.start)) - \(WeekPoster.short(span.end))")
                .font(.custom("Noteworthy-Light", fixedSize: 15)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(height: 20)
    }

    /// Trois, trois, puis deux au milieu.
    private func place(_ index: Int) -> CGPoint {
        let row: Int = index / 3
        let left: CGFloat = row == 2 ? 74 : 16
        return CGPoint(x: left + CGFloat(index % 3) * 112, y: 66 + CGFloat(row) * 126)
    }

    private func note<Content: View>(_ index: Int, @ViewBuilder _ content: () -> Content) -> some View {
        let local: Double = WeekPosterView.step(progress, index, of: 8, overlap: 0.4)
        // Arrive de près, dépasse un peu, se pose.
        let land: Double = 1 - pow(1 - local, 3)
        let spot: CGPoint = place(index)
        return VStack(alignment: .leading, spacing: 0, content: content)
            .foregroundStyle(FridgePoster.ink)
            .padding(.top, 13)
            .padding(.horizontal, 9)
            .frame(width: 104, height: 112, alignment: .topLeading)
            .background(Color(hex: FridgePoster.papers[index]).shadow(.drop(color: .black.opacity(0.22), radius: 4, y: 4)))
            .overlay(alignment: .top) {
                Circle().fill(RadialGradient(colors: [.white.opacity(0.75), Color(hex: FridgePoster.magnets[index % 3])],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 9))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
                    .frame(width: 17, height: 17)
                    .offset(y: -7)
                    .scaleEffect(local > 0.7 ? 1 : 0.01)
            }
            .rotationEffect(.degrees(FridgePoster.tilts[index] + (1 - land) * 14))
            .scaleEffect(1 + (1 - land) * 0.5)
            .opacity(min(1, local * 3))
            .offset(x: spot.x, y: spot.y)
    }
}

// MARK: Grille

/// L'emploi du temps à l'échelle : un bloc deux fois plus long est deux fois plus haut.
private struct GridPoster: View {
    let poster: WeekPoster
    let progress: Double

    private static let ink: Color = Color(hex: 0x2A211A)
    private let top: CGFloat = 92
    private let height: CGFloat = 330

    private func y(_ minutes: Int) -> CGFloat {
        let hours: ClosedRange<Int> = poster.hours
        let share: Double = Double(minutes - hours.lowerBound * 60) / Double((hours.upperBound - hours.lowerBound) * 60)
        return CGFloat(max(0, min(1, share))) * height
    }

    var body: some View {
        let hours: ClosedRange<Int> = poster.hours
        ZStack(alignment: .topLeading) {
            Color(hex: 0xFFF4E0)
            VStack(alignment: .leading, spacing: 1) {
                Text(poster.title).font(.system(size: 21, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                if let total = poster.total { Text(total).font(.system(size: 13, weight: .semibold, design: .rounded)).opacity(0.65) }
            }
            .foregroundStyle(GridPoster.ink)
            .frame(width: 328, alignment: .leading)
            .offset(x: 16, y: 18)
            ForEach(Array(stride(from: hours.lowerBound, through: hours.upperBound, by: 2)), id: \.self) { (hour: Int) in
                Text("\(hour) h").font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(GridPoster.ink.opacity(0.55))
                    .frame(width: 26, height: 12, alignment: .trailing)
                    .offset(x: 4, y: top + y(hour * 60) - 6)
            }
            ForEach(Array(poster.days.enumerated()), id: \.offset) { (index: Int, day: WeekPosterDay) in
                column(day, index: index).offset(x: 36 + CGFloat(index) * 45, y: top - 22)
            }
        }
    }

    private func column(_ day: WeekPosterDay, index: Int) -> some View {
        let local: Double = WeekPosterView.step(progress, index, of: 7, overlap: 0.5)
        let grow: Double = 1 - pow(1 - local, 3)
        return VStack(spacing: 6) {
            Text("\(String(day.name.prefix(1))) \(day.number)").font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(GridPoster.ink.opacity(day.spans.isEmpty ? 0.45 : 0.9)).frame(height: 16)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: 0xF3E3C6))
                ForEach(Array(day.spans.enumerated()), id: \.offset) { (_: Int, span: WeekPosterSpan) in
                    block(span, grow: grow).offset(y: y(span.start))
                }
            }
            .frame(width: 41, height: height, alignment: .top)
        }
    }

    private func block(_ span: WeekPosterSpan, grow: Double) -> some View {
        let full: CGFloat = max(18, y(span.end) - y(span.start))
        return VStack(spacing: 0) {
            Text(WeekPoster.short(span.start))
            if full > 34 { Text(WeekPoster.short(span.end)).opacity(0.85) }
        }
        .font(.system(size: 11, weight: .heavy, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(.white)
        .opacity(grow > 0.8 ? 1 : 0)
        .padding(.top, full > 34 ? 6 : 2)
        .frame(width: 41, height: max(1, full * CGFloat(grow)), alignment: .top)
        .background(PosterInk.color(span.activity, onDark: false), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}
