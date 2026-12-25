import SwiftUI

/// « Quoi de neuf » : chaque ligne montre le geste ou ouvre la fonction.
struct NewsView: View {
    var body: some View {
        PLTScreen(title: "Quoi de neuf") {
            VStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
                ForEach(News.items) { (item: NewsItem) in
                    if let id = item.moduleID {
                        NavigationLink { ModuleScreenHost(moduleID: id) } label: { NewsRow(item: item) }
                            .buttonStyle(.pltTap)
                    } else {
                        NewsRow(item: item)
                    }
                }
            }
        }
    }
}

private struct NewsRow: View {
    @Environment(\.palette) private var palette
    let item: NewsItem

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Group {
                if let demo = item.demo {
                    NewsDemo(demo: demo)
                } else {
                    Image(systemName: item.symbol)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(palette.accent)
                        .frame(width: 48, height: 48)
                        .background(palette.accentSoft, in: Circle())
                }
            }
            .frame(width: 60, height: 76)
            .accessibilityHidden(true)
            Text(item.title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if item.moduleID != nil {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(PLTGroupBackground(color: palette.surface))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Le geste joué en boucle sur un petit téléphone. Animations réduites : une image arrêtée au milieu du geste.
private struct NewsDemo: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let demo: NewsItem.Demo

    private static let loop: Double = 2.8

    var body: some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isStill)) { timeline in
            let time: Double = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: NewsDemo.loop) / NewsDemo.loop
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                draw(&context, size: size, time: isStill ? 0.45 : time)
            }
        }
    }

    /// De 0 à 1 entre deux instants, départ et arrivée en douceur.
    private func ease(_ time: Double, _ from: Double, _ to: Double) -> CGFloat {
        let x: Double = min(1, max(0, (time - from) / (to - from)))
        return CGFloat(x * x * (3 - 2 * x))
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, time: Double) {
        let phone: CGRect = CGRect(x: (size.width - 40) / 2, y: (size.height - 70) / 2, width: 40, height: 70)
        if demo == .shake {
            let amount: Double = time > 0.2 && time < 0.65 ? sin((time - 0.2) / 0.45 * .pi * 6) * 9 : 0
            context.translateBy(x: phone.midX, y: phone.maxY)
            context.rotate(by: .degrees(amount))
            context.translateBy(x: -phone.midX, y: -phone.maxY)
        }
        let outline: Path = Path(roundedRect: phone, cornerRadius: 10, style: .continuous)
        context.fill(outline, with: .color(palette.surfaceRaised))
        var inside: GraphicsContext = context
        inside.clip(to: outline)
        switch demo {
        case .back: back(&inside, phone: phone, time: time)
        case .row: row(&inside, phone: phone, time: time)
        case .shake: undo(&inside, phone: phone, time: time)
        case .tab: tab(&inside, phone: phone, time: time)
        case .type: type(&inside, phone: phone, time: time)
        }
        context.stroke(outline, with: .color(palette.textPrimary), lineWidth: 2.5)
    }

    private func bar(_ context: inout GraphicsContext, _ rect: CGRect, _ color: Color, radius: CGFloat = 3) {
        context.fill(Path(roundedRect: rect, cornerRadius: radius, style: .continuous), with: .color(color))
    }

    private func finger(_ context: inout GraphicsContext, _ point: CGPoint, alpha: CGFloat) {
        var layer: GraphicsContext = context
        layer.opacity = Double(alpha)
        layer.fill(Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12)), with: .color(palette.study))
    }

    private func back(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        bar(&context, CGRect(x: phone.minX + 6, y: phone.minY + 10, width: 18, height: 5), palette.work)
        for i in 0..<3 { bar(&context, CGRect(x: phone.minX + 6, y: phone.minY + 21 + CGFloat(i) * 13, width: 28, height: 9), palette.workSoft) }
        let slide: CGFloat = ease(time, 0.2, 0.6) * phone.width
        bar(&context, phone.offsetBy(dx: slide, dy: 0), palette.accent, radius: 8)
        bar(&context, CGRect(x: phone.minX + 7 + slide, y: phone.minY + 11, width: 20, height: 5), palette.accentOn)
        finger(&context, CGPoint(x: phone.minX + 8 + slide * 0.75, y: phone.midY + 8), alpha: ease(time, 0.08, 0.18) * (1 - ease(time, 0.6, 0.7)))
    }

    private func row(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let open: CGFloat = (ease(time, 0.2, 0.45) - ease(time, 0.75, 0.9)) * 15
        for i in 0..<4 {
            let line: CGRect = CGRect(x: phone.minX + 5, y: phone.minY + 9 + CGFloat(i) * 14, width: 30, height: 10)
            if i == 1 {
                bar(&context, CGRect(x: line.maxX - 13, y: line.minY, width: 13, height: 10), palette.danger)
                bar(&context, line.offsetBy(dx: -open, dy: 0), palette.accent)
            } else {
                bar(&context, line, palette.accentSoft)
            }
        }
        finger(&context, CGPoint(x: phone.maxX - 11 - open, y: phone.minY + 28), alpha: ease(time, 0.08, 0.18) * (1 - ease(time, 0.5, 0.6)))
    }

    private func undo(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let shown: CGFloat = ease(time, 0.55, 0.68) * (1 - ease(time, 0.94, 1))
        for i in 0..<3 { bar(&context, CGRect(x: phone.minX + 6, y: phone.minY + 10 + CGFloat(i) * 13, width: 28, height: 9), palette.accentSoft) }
        bar(&context, CGRect(x: phone.minX + 5, y: phone.maxY - 17 * shown, width: 30, height: 11), palette.accent, radius: 5.5)
    }

    /// Trois mots s'écrivent, puis le créneau est prêt.
    private func type(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let out: CGFloat = 1 - ease(time, 0.94, 1)
        bar(&context, CGRect(x: phone.minX + 5, y: phone.minY + 10, width: 30, height: 12), palette.accentSoft, radius: 6)
        for i in 0..<3 {
            let isWritten: Bool = time > 0.12 + Double(i) * 0.13 && out > 0.5
            if isWritten { bar(&context, CGRect(x: phone.minX + 10 + CGFloat(i) * 7.5, y: phone.minY + 14, width: 5.5, height: 4), palette.accent, radius: 1.5) }
        }
        let shown: CGFloat = ease(time, 0.52, 0.66) * out
        var card: GraphicsContext = context
        card.opacity = Double(shown)
        bar(&card, CGRect(x: phone.minX + 5, y: phone.minY + 34 - 7 * shown, width: 30, height: 24), palette.work, radius: 6)
        bar(&card, CGRect(x: phone.minX + 10, y: phone.minY + 41 - 7 * shown, width: 20, height: 4), palette.workSoft, radius: 1.5)
        bar(&card, CGRect(x: phone.minX + 10, y: phone.minY + 48 - 7 * shown, width: 13, height: 4), palette.workSoft, radius: 1.5)
    }

    private func tab(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let shown: CGFloat = ease(time, 0.4, 0.55) * (1 - ease(time, 0.94, 1))
        bar(&context, CGRect(x: phone.minX + 5, y: phone.minY + 9, width: 30, height: 10), shown > 0.5 ? palette.accent : palette.accentSoft, radius: 5)
        for i in 0..<4 { bar(&context, CGRect(x: phone.minX + 6 + CGFloat(i) * 7.4, y: phone.maxY - 11, width: 5, height: 5), i == 3 ? palette.accent : palette.accentSoft, radius: 1.5) }
        // Le clavier monte par-dessus.
        bar(&context, CGRect(x: phone.minX, y: phone.maxY - 26 * shown, width: phone.width, height: 26), palette.accentSoft, radius: 0)
        let press: CGFloat = ease(time, 0.15, 0.28) - ease(time, 0.32, 0.42)
        finger(&context, CGPoint(x: phone.minX + 31, y: phone.maxY - 8), alpha: press)
    }
}
