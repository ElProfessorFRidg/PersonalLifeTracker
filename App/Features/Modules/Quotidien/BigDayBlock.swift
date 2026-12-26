import SwiftUI

/// L'éphéméride : le nombre de jours en grand. Les pages des jours passés se détachent en ouvrant.
/// Tirer la page trop tôt l'arrache, puis elle revient : le temps ne se triche pas.
struct BigDayBlock: View {
    let name: String
    let symbol: String
    let left: Int
    /// De la page la plus vieille à celle d'aujourd'hui.
    let pages: [Int]

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @ScaledMetric(relativeTo: .largeTitle) private var digits: CGFloat = 92
    @State private var top: Int
    @State private var falling: Int? = nil
    @State private var pull: CGFloat = 0
    @State private var isTorn: Bool = false
    @State private var tears: Int = 0

    init(name: String, symbol: String, left: Int, pages: [Int]) {
        self.name = name
        self.symbol = symbol
        self.left = left
        self.pages = pages
        _top = State(initialValue: pages.first ?? left)
    }

    private var isStill: Bool { return reducesMotion || reducesAnimations }
    private static let width: CGFloat = 220

    var body: some View {
        ZStack(alignment: .top) {
            // La pile dessous.
            ForEach([2, 1], id: \.self) { (level: Int) in
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(palette.surface)
                    .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(palette.textPrimary.opacity(0.12)) }
                    .padding(.horizontal, CGFloat(level) * 8)
                    .offset(y: CGFloat(level) * 7)
            }
            page(isTorn ? nil : top)
                .rotationEffect(.degrees(Double(pull) / 14), anchor: .topLeading)
                .offset(y: pull / 3)
            if let falling = falling {
                BigDayFall { page(falling) }.id(tears)
            }
        }
        .frame(width: BigDayBlock.width)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 14)
        .pltDrag(isOn: !isStill && falling == nil && !isTorn, move: drag)
        .sensoryFeedback(.impact(weight: .light), trigger: tears)
        .task { await catchUp() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(BigDays.when(left).lowercased())")
    }

    private func page(_ days: Int?) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: symbol)
                Text(name).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            }
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(palette.accentOn)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(palette.accent)
            VStack(spacing: 0) {
                Text(number(days))
                    .font(.system(size: digits, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                Text(caption(days))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.top, Theme.Spacing.xs)
            .padding(.bottom, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 150)
        }
        .background(palette.surface)
        .clipShape(shape)
        .overlay { shape.strokeBorder(palette.textPrimary.opacity(0.12)) }
    }

    private func number(_ days: Int?) -> String {
        guard let days = days else { return "?" }
        return days == 0 ? "J" : "\(abs(days))"
    }

    private func caption(_ days: Int?) -> String {
        guard let days = days else { return "Patience" }
        if days == 0 { return "C'est aujourd'hui" }
        return days > 0 ? (days == 1 ? "jour" : "jours") : (days == -1 ? "jour après" : "jours après")
    }

    /// Une page par jour passé, puis celle d'aujourd'hui.
    private func catchUp() async {
        guard top != left else { return }
        if isStill {
            top = left
            return
        }
        try? await Task.sleep(nanoseconds: 450_000_000)
        for next in pages.dropFirst() {
            if Task.isCancelled { break }
            tear(to: next)
            try? await Task.sleep(nanoseconds: 560_000_000)
        }
        top = left
        falling = nil
        if left == 0 { NotificationCenter.default.post(name: .pltRain, object: nil) }
    }

    private func tear(to next: Int?) {
        falling = top
        if let next = next { top = next } else { isTorn = true }
        tears += 1
    }

    private func drag(_ distance: CGFloat, _ velocity: CGFloat?) {
        guard velocity != nil else {
            pull = distance
            return
        }
        let isFar: Bool = abs(distance) > 90
        withAnimation(.spring(duration: 0.4, bounce: 0.35)) { pull = 0 }
        guard isFar else { return }
        tear(to: nil)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            falling = nil
            withAnimation(.spring(duration: 0.5, bounce: 0.4)) { isTorn = false }
        }
    }
}

/// Une page qui se détache et tombe, une seule fois.
private struct BigDayFall<Page: View>: View {
    @State private var isDown: Bool = false
    private let page: Page

    init(@ViewBuilder page: () -> Page) { self.page = page() }

    var body: some View {
        page
            .rotationEffect(.degrees(isDown ? -34 : 0), anchor: .topTrailing)
            .offset(x: isDown ? -50 : 0, y: isDown ? 420 : 0)
            .opacity(isDown ? 0 : 1)
            .pltAnimation(.easeIn(duration: 0.5), value: isDown)
            .onAppear { isDown = true }
            .allowsHitTesting(false)
    }
}

/// Les semaines jusqu'au jour J, une case par jour : taf, cours, libre, et la fin en grand.
struct BigDayGrid: View {
    let days: [Date]
    let target: BigDay
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isIn: Bool = false

    var body: some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let work: Set<Date> = starts(.work)
        let study: Set<Date> = starts(.education)
        let today: Date = calendar.startOfDay(for: now)
        let end: Date = calendar.startOfDay(for: target.date)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(Array(days.enumerated()), id: \.element) { (index: Int, day: Date) in
                // Les cases arrivent une à une, jusqu'au jour J.
                cell(day, isWork: work.contains(day), isStudy: study.contains(day), today: today, end: end)
                    .scaleEffect(isStill || isIn ? 1 : 0.4)
                    .opacity(isStill || isIn ? 1 : 0)
                    .animation(isStill ? nil : .spring(duration: 0.35, bounce: 0.3).delay(Double(index) * 0.018), value: isIn)
            }
        }
        .onAppear { isIn = true }
        .accessibilityHidden(true)
    }

    private func cell(_ day: Date, isWork: Bool, isStudy: Bool, today: Date, end: Date) -> some View {
        let isOut: Bool = day < today || day > end
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let color: Color = day == end ? palette.accent : (isWork ? palette.chartWork : (isStudy ? palette.chartStudy : palette.fill))
        return shape.fill(isOut ? Color.clear : color)
            .overlay {
                if day == end {
                    Image(systemName: BigDays.symbol(target)).font(.caption.weight(.bold)).foregroundStyle(palette.accentOn)
                } else if isOut {
                    Circle().fill(palette.fill).frame(width: 5, height: 5)
                }
            }
            .overlay { if day == today { shape.strokeBorder(palette.textPrimary, lineWidth: 2) } }
            .frame(height: 30)
    }

    private func starts(_ activity: ActivityType) -> Set<Date> {
        return Set(facts.shifts.filter { $0.activity == activity && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }.map { calendar.startOfDay(for: $0.start) })
    }
}
