import SwiftUI

/// « Quoi de neuf » : chaque ligne montre le geste ou ouvre la fonction.
struct NewsView: View {
    @Environment(\.palette) private var palette
    /// Pas encore lues à l'ouverture : elles gardent leur point tant que l'écran est là.
    @State private var fresh: Set<String> = Set(News.fresh(stored: News.stored()).map { $0.id })
    /// Dates et thèmes dépliés.
    @State private var opened: Set<String> = []

    var body: some View {
        PLTScreen(title: "Quoi de neuf") {
            ForEach(News.editions) { (edition: NewsEdition) in
                let isOpen: Bool = opened.contains(edition.id)
                PLTSectionHeader(title: edition.title)
                LazyVStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
                    ForEach(edition.first) { (item: NewsItem) in line(item) }
                    if !edition.themes.isEmpty {
                        themes(edition)
                    } else if isOpen {
                        ForEach(edition.others) { (item: NewsItem) in line(item) }
                    } else if !edition.others.isEmpty {
                        Button("\(edition.others.count) autres") { opened.insert(edition.id) }
                            .buttonStyle(.pltSecondary)
                    }
                }
                .pltAnimation(.smooth(duration: 0.35), value: isOpen)
            }
        }
        .onAppear { News.markRead() }
    }

    private func themes(_ edition: NewsEdition) -> some View {
        PLTListGroup {
            ForEach(edition.themes) { (theme: NewsTheme) in
                let key: String = edition.id + theme.id
                let isOpen: Bool = opened.contains(key)
                header(theme, key: key, isOpen: isOpen, isLast: theme.id == edition.themes.last?.id && !isOpen)
                if isOpen {
                    ForEach(theme.items) { (item: NewsItem) in small(item, isLast: theme.id == edition.themes.last?.id && item.id == theme.items.last?.id) }
                }
            }
        }
        .pltAnimation(.smooth(duration: 0.35), value: opened)
    }

    private func header(_ theme: NewsTheme, key: String, isOpen: Bool, isLast: Bool) -> some View {
        Button {
            if isOpen { opened.remove(key) } else { opened.insert(key) }
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                Text(theme.name)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Theme.Spacing.s)
                if theme.items.contains(where: { fresh.contains($0.id) }) { NewsDot() }
                Text("\(theme.items.count)")
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isOpen ? "Ouvert" : "Fermé")
    }

    /// Une ligne simple : l'icône de la fonction et son nom.
    @ViewBuilder
    private func small(_ item: NewsItem, isLast: Bool) -> some View {
        if let id = item.moduleID {
            NavigationLink { ModuleScreenHost(moduleID: id).modifier(ToolOpening(id: id)) } label: {
                PLTRow(symbol: item.demo == nil ? item.symbol : ModuleIcons.symbol(for: id), title: item.title, showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.pltRow)
        } else {
            PLTRow(symbol: item.symbol, title: item.title, showsSeparator: !isLast)
        }
    }

    @ViewBuilder
    private func line(_ item: NewsItem) -> some View {
        let isFresh: Bool = fresh.contains(item.id)
        if let id = item.moduleID {
            NavigationLink { ModuleScreenHost(moduleID: id).modifier(ToolOpening(id: id)) } label: { NewsRow(item: item, isFresh: isFresh) }
                .buttonStyle(.pltTap)
        } else {
            NewsRow(item: item, isFresh: isFresh)
        }
    }
}

private struct NewsDot: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Circle()
            .fill(palette.study)
            .frame(width: 9, height: 9)
            .accessibilityLabel("Nouveau")
    }
}

private struct NewsRow: View {
    @Environment(\.palette) private var palette
    let item: NewsItem
    let isFresh: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Group {
                if item.demo == .pin {
                    TropheeSpinning(kind: .contract, level: 3, size: 56)
                } else if item.demo == .poster {
                    WeekPosterThumb(width: 58)
                } else if let demo = item.demo {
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
            if isFresh {
                NewsDot()
            }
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
        case .phrase: phrase(&inside, phone: phone, time: time)
        case .weekend: weekend(&inside, phone: phone, time: time)
        case .picks: picks(&inside, phone: phone, time: time)
        case .fill: fill(&inside, phone: phone, time: time)
        case .speed: speed(&inside, phone: phone, time: time)
        case .dial: dial(&inside, phone: phone, time: time)
        case .ticket: ticket(&inside, phone: phone, time: time)
        case .jar: jar(&inside, phone: phone, time: time)
        case .sand: sand(&inside, phone: phone, time: time)
        case .carry: carry(&inside, phone: phone, time: time)
        case .plant: plant(&inside, phone: phone, time: time)
        case .cards: cards(&inside, phone: phone, time: time)
        case .path: path(&inside, phone: phone, time: time)
        case .tag: tag(&inside, phone: phone, time: time)
        case .grade: grade(&inside, phone: phone, time: time)
        case .plane: plane(&inside, phone: phone, time: time)
        case .bag: bag(&inside, phone: phone, time: time)
        case .night: night(&inside, phone: phone, time: time)
        case .breath: breath(&inside, phone: phone, time: time)
        case .week: week(&inside, phone: phone, time: time)
        case .curve: curve(&inside, phone: phone, time: time)
        case .coin: coin(&inside, phone: phone, time: time)
        case .stretch: stretch(&inside, phone: phone, time: time)
        case .tear: tear(&inside, phone: phone, time: time)
        case .duel: duel(&inside, phone: phone, time: time)
        case .meet: meet(&inside, phone: phone, time: time)
        case .glass: glass(&inside, phone: phone, time: time)
        case .box: box(&inside, phone: phone, time: time)
        case .peaks: peaks(&inside, phone: phone, time: time)
        case .film: film(&inside, phone: phone, time: time)
        case .homework: homework(&inside, phone: phone, time: time)
        case .flip: flip(&inside, phone: phone, time: time)
        case .pin, .poster: break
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

    /// La phrase sous « Bonjour » change sous le doigt.
    private func phrase(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        bar(&context, CGRect(x: phone.minX + 6, y: phone.minY + 10, width: 20, height: 6), palette.accent)
        let swap: CGFloat = ease(time, 0.35, 0.5) - ease(time, 0.88, 1)
        for (isNext, widths, color) in [(false, [28, 19] as [CGFloat], palette.accentSoft), (true, [23, 28] as [CGFloat], palette.work)] {
            var lines: GraphicsContext = context
            lines.opacity = Double(isNext ? swap : 1 - swap)
            let shift: CGFloat = isNext ? (1 - swap) * 8 : -swap * 8
            for (i, width) in widths.enumerated() {
                bar(&lines, CGRect(x: phone.minX + 6, y: phone.minY + 23 + CGFloat(i) * 8 + shift, width: width, height: 5), color)
            }
        }
        context.stroke(Path(ellipseIn: CGRect(x: phone.midX - 10, y: phone.maxY - 27, width: 20, height: 20)), with: .color(palette.accentSoft), lineWidth: 4)
        finger(&context, CGPoint(x: phone.midX + 5, y: phone.minY + 30), alpha: ease(time, 0.15, 0.28) - ease(time, 0.34, 0.44))
    }

    /// Une semaine en barres : samedi et dimanche montent en dernier, plus haut.
    private func weekend(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let base: CGFloat = phone.maxY - 14
        for i in 0..<7 {
            let isLast: Bool = i > 4
            let from: Double = isLast ? 0.4 + Double(i - 5) * 0.08 : 0.08 + Double(i) * 0.04
            let grown: CGFloat = ease(time, from, from + 0.2) * (1 - ease(time, 0.94, 1))
            let height: CGFloat = (isLast ? 40 : [12, 18, 9, 15, 20][i]) * grown
            bar(&context, CGRect(x: phone.minX + 5 + CGFloat(i) * 4.4, y: base - height, width: 3.4, height: height), isLast ? palette.work : palette.workSoft, radius: 1.7)
        }
        bar(&context, CGRect(x: phone.minX + 5, y: base + 3, width: 30, height: 2.5), palette.accentSoft, radius: 1.2)
    }

    /// Trois cartes défilent, celle du moment se pose au milieu et grandit.
    private func picks(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let slide: CGFloat = (ease(time, 0.15, 0.4) + ease(time, 0.5, 0.75)) * 24
        let out: CGFloat = 1 - ease(time, 0.94, 1)
        let colors: [Color] = [palette.study, palette.errand, palette.work]
        for (i, color) in colors.enumerated() {
            let x: CGFloat = phone.midX + CGFloat(i) * 24 - slide
            let near: CGFloat = max(0, 1 - abs(x - phone.midX) / 24)
            let side: CGFloat = 16 + 8 * near
            var card: GraphicsContext = context
            card.opacity = Double(out)
            bar(&card, CGRect(x: x - side / 2, y: phone.midY - side * 0.6, width: side, height: side * 1.2), color, radius: 5)
        }
    }

    /// Le papier sort par à-coups, puis le tampon tombe.
    private func ticket(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let out: Double = Double(1 - ease(time, 0.94, 1))
        let steps: Double = min(8, (max(0, time - 0.1) / 0.5 * 8).rounded(.down))
        let top: CGFloat = phone.minY + 14
        let height: CGFloat = 46
        var paper: GraphicsContext = context
        paper.opacity = out
        paper.clip(to: Path(CGRect(x: phone.minX, y: top, width: phone.width, height: phone.height)))
        let y: CGFloat = top - height * CGFloat(1 - steps / 8)
        bar(&paper, CGRect(x: phone.minX + 8, y: y, width: 24, height: height), ShiftTicketPaper.paper, radius: 1)
        for (index, width) in [14, 18, 18, 18].enumerated() {
            bar(&paper, CGRect(x: phone.midX - CGFloat(width) / 2, y: y + 6 + CGFloat(index) * 6, width: CGFloat(width), height: 2), ShiftTicketPaper.faded, radius: 1)
        }
        for index in 0..<7 {
            bar(&paper, CGRect(x: phone.minX + 11 + CGFloat(index) * 2.7, y: y + 32, width: index % 3 == 0 ? 1.8 : 1, height: 8), ShiftTicketPaper.ink, radius: 0)
        }
        let fall: CGFloat = ease(time, 0.66, 0.74)
        var mark: GraphicsContext = paper
        mark.opacity = out * Double(fall)
        mark.stroke(Path(ellipseIn: CGRect(x: phone.midX + 1 - 5 * (1 - fall), y: y + 16 - 5 * (1 - fall), width: 10 + 10 * (1 - fall), height: 10 + 10 * (1 - fall))),
                    with: .color(ShiftTicketPaper.red), lineWidth: 2)
        bar(&context, CGRect(x: phone.minX + 5, y: top - 3, width: 30, height: 4), palette.accentSoft, radius: 2)
    }

    /// Un jour du mois se soulève et se pose deux lignes plus bas.
    private func carry(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        func center(_ column: Int, _ row: Int) -> CGPoint {
            return CGPoint(x: phone.minX + 7 + CGFloat(column) * 6.5, y: phone.minY + 18 + CGFloat(row) * 10)
        }
        for row in 0..<5 {
            for column in 0..<5 {
                let dot: CGPoint = center(column, row)
                bar(&context, CGRect(x: dot.x - 2.5, y: dot.y - 3, width: 5, height: 6), palette.accentSoft, radius: 1.5)
            }
        }
        let from: CGPoint = center(1, 1)
        let to: CGPoint = center(3, 3)
        let travel: CGFloat = ease(time, 0.32, 0.66)
        let lift: CGFloat = ease(time, 0.18, 0.3) * (1 - ease(time, 0.68, 0.78))
        let side: CGFloat = 5 + 3 * lift
        let place: CGPoint = CGPoint(x: from.x + (to.x - from.x) * travel, y: from.y + (to.y - from.y) * travel)
        bar(&context, CGRect(x: place.x - side / 2, y: place.y - side / 2 - 0.5, width: side, height: side + 1), palette.work, radius: 2)
        finger(&context, CGPoint(x: place.x, y: place.y + 3), alpha: ease(time, 0.08, 0.18) * (1 - ease(time, 0.74, 0.86)))
    }

    /// Une graine devient un tournesol.
    private func plant(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let size: CGSize = CGSize(width: phone.width - 6, height: phone.height - 12)
        let place = PlantCanvas.frame(size)
        var layer: GraphicsContext = context
        layer.translateBy(x: phone.minX + 3, y: phone.minY + 7)
        for part in PlantArt.parts(.sunflower, seed: 3, growth: min(1, time / 0.75)) { PlantCanvas.draw(part, in: layer, origin: place.origin, unit: place.unit) }
        PlantCanvas.pot(in: layer, size: size, species: .sunflower)
    }

    /// La carte du dessus part à droite, puis la suivante à gauche.
    private func cards(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let first: CGFloat = ease(time, 0.15, 0.4)
        let second: CGFloat = ease(time, 0.55, 0.8)
        func card(_ move: CGFloat, _ depth: CGFloat, _ color: Color) {
            var layer: GraphicsContext = context
            layer.translateBy(x: phone.midX + move * 46, y: phone.maxY - 14)
            layer.rotate(by: .degrees(Double(move) * 16))
            let side: CGFloat = 1 - depth * 0.1
            bar(&layer, CGRect(x: -13 * side, y: -40 + depth * 5, width: 26 * side, height: 32 * side), color, radius: 5)
        }
        card(0, 2 - first - second, palette.fill)
        card(-second, 1 - first, second > 0 ? palette.danger : palette.accentSoft)
        card(first, 0, first > 0 ? palette.work : palette.textSecondary)
        let x: CGFloat = first < 1 ? first * 14 : -second * 14
        finger(&context, CGPoint(x: phone.midX + x, y: phone.midY + 8), alpha: ease(time, 0.05, 0.15) * (1 - ease(time, 0.82, 0.92)))
    }

    /// L'étiquette se retourne, puis la barre se remplit.
    private func tag(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let turn: Double = Double(ease(time, 0.2, 0.45)) * .pi
        let width: CGFloat = 26 * CGFloat(max(0.06, abs(cos(turn))))
        let isBack: Bool = turn > .pi / 2
        bar(&context, CGRect(x: phone.midX - 0.75, y: phone.minY, width: 1.5, height: 14), palette.textSecondary, radius: 0)
        bar(&context, CGRect(x: phone.midX - width / 2, y: phone.minY + 13, width: width, height: 24), isBack ? palette.accent : palette.accentSoft, radius: 5)
        bar(&context, CGRect(x: phone.midX - width * 0.3, y: phone.minY + 23, width: width * 0.6, height: 5), isBack ? palette.accentOn : palette.textPrimary)
        for index in 0..<2 {
            let from: Double = 0.5 + Double(index) * 0.16
            let rect: CGRect = CGRect(x: phone.minX + 7, y: phone.minY + 45 + CGFloat(index) * 10, width: 26, height: 5)
            bar(&context, rect, palette.fill)
            bar(&context, CGRect(x: rect.minX, y: rect.minY, width: rect.width * ease(time, from, from + 0.15) * (index == 1 ? 0.6 : 1), height: 5), palette.work)
        }
    }

    /// Les jours se posent un à un, jusqu'à l'épreuve.
    private func path(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let count: Int = 5 * 8
        let step: CGFloat = 7
        for index in 0..<count {
            let turn: Double = Double(index) / Double(count) * 0.6
            let grown: CGFloat = ease(time, turn, turn + 0.12) * 5
            if grown <= 0 { continue }
            let center: CGPoint = CGPoint(x: phone.midX + CGFloat(index / 8 - 2) * step, y: phone.midY + (CGFloat(index % 8) - 3.5) * step)
            let color: Color = index >= count - 3 ? palette.study : (index % 8 == 5 ? palette.work : palette.fill)
            bar(&context, CGRect(x: center.x - grown / 2, y: center.y - grown / 2, width: grown, height: grown), color, radius: 1.5)
        }
    }

    /// Les créneaux se posent dans leurs colonnes, jour après jour.
    private func week(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let out: CGFloat = 1 - ease(time, 0.92, 1)
        let slots: [(day: Int, top: CGFloat, height: CGFloat, isStudy: Bool)] = [(0, 30, 14, false), (1, 6, 18, true), (2, 12, 22, false), (3, 6, 14, true), (4, 26, 18, false)]
        for day in 0..<5 { bar(&context, CGRect(x: phone.minX + 4 + CGFloat(day) * 6.6, y: phone.minY + 11, width: 5.4, height: 48), palette.fill, radius: 2) }
        for slot in slots {
            let begin: Double = 0.1 + Double(slot.day) * 0.11
            let shown: CGFloat = ease(time, begin, begin + 0.16) * out
            bar(&context, CGRect(x: phone.minX + 4 + CGFloat(slot.day) * 6.6, y: phone.minY + 11 + slot.top, width: 5.4, height: slot.height * shown),
                slot.isStudy ? palette.study : palette.work, radius: 2)
        }
    }

    /// La paie monte en marches jusqu'au bout du mois.
    private func curve(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let points: [CGPoint] = [(0, 0), (0.18, 0.1), (0.32, 0.12), (0.5, 0.42), (0.66, 0.46), (0.82, 0.78), (1, 1)].map { (p: (Double, Double)) -> CGPoint in
            CGPoint(x: phone.minX + 6 + CGFloat(28 * p.0), y: phone.maxY - 16 - CGFloat(38 * p.1))
        }
        let line: Path = Path { (path: inout Path) in path.addLines(points) }
        let drawn: CGFloat = ease(time, 0.1, 0.7)
        var layer: GraphicsContext = context
        layer.opacity = Double(1 - ease(time, 0.92, 1))
        layer.stroke(line, with: .color(palette.fill), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [1, 5]))
        let part: Path = line.trimmedPath(from: 0, to: drawn)
        layer.stroke(part, with: .color(palette.work), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
        if let end = part.currentPoint { layer.fill(Path(ellipseIn: CGRect(x: end.x - 4, y: end.y - 4, width: 8, height: 8)), with: .color(palette.work)) }
    }

    /// Un quartier se détache de la pièce.
    private func coin(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let away: Double = Double(ease(time, 0.25, 0.45) * (1 - ease(time, 0.85, 0.97)))
        let middle: CGPoint = CGPoint(x: phone.midX, y: phone.midY)
        for part in [(from: -10.0, to: 270.0, move: 0.0, color: palette.warning), (from: 270.0, to: 350.0, move: 5.0, color: palette.danger)] {
            let angle: Double = (part.from + part.to) / 2 * .pi / 180
            let center: CGPoint = CGPoint(x: middle.x + CGFloat(cos(angle) * part.move * away), y: middle.y + CGFloat(sin(angle) * part.move * away))
            let slice: Path = Path { (path: inout Path) in
                path.move(to: center)
                path.addArc(center: center, radius: 13, startAngle: .degrees(part.from), endAngle: .degrees(part.to), clockwise: false)
                path.closeSubpath()
            }
            context.fill(slice, with: .color(part.color))
        }
    }

    /// Le doigt tire la fin du créneau jusqu'au suivant.
    private func stretch(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let pull: CGFloat = ease(time, 0.25, 0.6) * (1 - ease(time, 0.88, 0.98))
        let y: CGFloat = phone.midY - 9
        bar(&context, CGRect(x: phone.minX + 4, y: y - 3, width: phone.width - 8, height: 24), palette.fill, radius: 7)
        bar(&context, CGRect(x: phone.maxX - 13, y: y + 2, width: 7, height: 14), palette.studySoft, radius: 3)
        let width: CGFloat = 9 + 9 * pull
        bar(&context, CGRect(x: phone.minX + 7, y: y, width: width, height: 18), palette.work, radius: 5)
        finger(&context, CGPoint(x: phone.minX + 7 + width, y: y + 20), alpha: ease(time, 0.1, 0.2) * (1 - ease(time, 0.66, 0.78)))
    }

    /// Une page se détache, la suivante est dessous.
    private func tear(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let fall: CGFloat = ease(time, 0.35, 0.65)
        let page: CGRect = CGRect(x: phone.midX - 13, y: phone.midY - 16, width: 26, height: 30)
        func sheet(_ context: inout GraphicsContext, lines: Int) {
            bar(&context, page, palette.surfaceRaised, radius: 5)
            bar(&context, CGRect(x: page.minX, y: page.minY, width: page.width, height: 9), palette.accent, radius: 3)
            for index in 0..<lines { bar(&context, CGRect(x: page.midX - CGFloat(lines) * 3.5 + CGFloat(index) * 7 + 1, y: page.minY + 14, width: 5, height: 11), palette.work, radius: 2) }
        }
        sheet(&context, lines: time > 0.93 ? 3 : 2)
        var falling: GraphicsContext = context
        falling.opacity = Double(1 - fall) * (time > 0.93 ? 0 : 1)
        falling.translateBy(x: page.maxX, y: page.minY)
        falling.rotate(by: .degrees(Double(fall) * -30))
        falling.translateBy(x: -page.maxX, y: -page.minY + fall * 34)
        sheet(&falling, lines: 3)
    }

    /// La copie se plie et part en avion.
    private func homework(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let fold: CGFloat = ease(time, 0.3, 0.42)
        let fly: CGFloat = ease(time, 0.42, 0.8)
        let back: CGFloat = ease(time, 0.86, 0.98)
        let sheet: CGRect = CGRect(x: phone.midX - 13, y: phone.midY - 6, width: 26, height: 26)
        // Celle d'après attend dessous.
        for index in [1, 0] {
            var page: GraphicsContext = context
            if index == 0 {
                page.opacity = Double(max(1 - fold, back))
                page.translateBy(x: sheet.midX, y: sheet.midY)
                page.scaleBy(x: back > 0 ? 1 : 1 - 0.8 * fold, y: back > 0 ? 1 : 1 - 0.6 * fold)
                page.translateBy(x: -sheet.midX, y: -sheet.midY)
            }
            let shape: CGRect = sheet.offsetBy(dx: CGFloat(index) * 2.5, dy: CGFloat(index) * 2.5)
            bar(&page, shape, index == 0 ? palette.surfaceRaised : palette.fill, radius: 3)
            if index == 1 { continue }
            for row in 0..<3 { bar(&page, CGRect(x: shape.minX + 5, y: shape.minY + 6 + CGFloat(row) * 6, width: row == 2 ? 9 : 16, height: 2), palette.study, radius: 1) }
        }
        guard fold > 0.5 && back == 0 else { return }
        let point: CGPoint = CGPoint(x: sheet.midX + 22 * fly, y: sheet.midY - 42 * fly * fly)
        let wing: Path = Path { (path: inout Path) in
            path.move(to: CGPoint(x: point.x + 9, y: point.y - 6))
            path.addLine(to: CGPoint(x: point.x - 9, y: point.y))
            path.addLine(to: CGPoint(x: point.x - 2, y: point.y + 2))
            path.addLine(to: CGPoint(x: point.x + 1, y: point.y + 9))
            path.closeSubpath()
        }
        context.fill(wing, with: .color(palette.study))
    }

    /// Deux barres partent du milieu, la plus longue gagne.
    private func duel(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let grow: CGFloat = ease(time, 0.12, 0.5) * (1 - ease(time, 0.9, 0.98))
        let shares: [(mine: CGFloat, offer: CGFloat)] = [(11, 15), (15, 9), (8, 14)]
        for (index, share) in shares.enumerated() {
            let y: CGFloat = phone.minY + 16 + CGFloat(index) * 14
            bar(&context, CGRect(x: phone.midX - 1 - share.mine * grow, y: y, width: share.mine * grow, height: 7), share.mine > share.offer ? palette.work : palette.workSoft, radius: 3)
            bar(&context, CGRect(x: phone.midX + 1, y: y, width: share.offer * grow, height: 7), share.offer > share.mine ? palette.study : palette.studySoft, radius: 3)
        }
    }

    /// Deux journées arrivent face à face, le moment libre s'allume.
    private func meet(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let come: CGFloat = ease(time, 0.08, 0.34) * (1 - ease(time, 0.92, 0.99))
        let lit: CGFloat = ease(time, 0.42, 0.56) * (1 - ease(time, 0.88, 0.94))
        let width: CGFloat = phone.width - 10
        let busy: [[(from: CGFloat, to: CGFloat)]] = [[(0, 0.34), (0.42, 0.5)], [(0.12, 0.56)]]
        for (index, runs) in busy.enumerated() {
            let y: CGFloat = phone.minY + 20 + CGFloat(index) * 15
            let shift: CGFloat = (1 - come) * phone.width * (index == 0 ? -1 : 1)
            bar(&context, CGRect(x: phone.minX + 5, y: y, width: width, height: 11), palette.fill, radius: 4)
            for run in runs {
                bar(&context, CGRect(x: phone.minX + 5 + run.from * width + shift, y: y, width: (run.to - run.from) * width, height: 11), palette.textSecondary.opacity(0.6), radius: 3)
            }
        }
        let height: CGFloat = 32 * lit
        bar(&context, CGRect(x: phone.minX + 5 + 0.58 * width, y: phone.minY + 33 - height / 2, width: 0.42 * width, height: height), palette.success.opacity(0.75), radius: 4)
    }

    /// Les pièces tombent une par une dans le verre.
    private func glass(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let gone: CGFloat = 1 - ease(time, 0.92, 0.98)
        let middle: CGFloat = phone.midX
        let bottom: CGFloat = phone.maxY - 9
        let spots: [CGPoint] = [CGPoint(x: -5, y: 6), CGPoint(x: 5, y: 6), CGPoint(x: 0, y: 14), CGPoint(x: -6, y: 21), CGPoint(x: 6, y: 21)]
        for (index, spot) in spots.enumerated() {
            let start: Double = 0.08 + Double(index) * 0.13
            let fallen: CGFloat = ease(time, start, start + 0.14)
            if fallen <= 0 { continue }
            let y: CGFloat = phone.minY + (bottom - spot.y - phone.minY) * fallen
            let coin: CGRect = CGRect(x: middle + spot.x - 5, y: y - 5, width: 10, height: 10)
            let color: Color = index % 2 == 0 ? palette.warning : palette.textSecondary
            context.fill(Path(ellipseIn: coin), with: .color(color.opacity(Double(gone))))
            context.stroke(Path(ellipseIn: coin.insetBy(dx: 2, dy: 2)), with: .color(Color.black.opacity(0.25 * Double(gone))), lineWidth: 0.8)
        }
        let glass: Path = Path { (path: inout Path) in
            path.move(to: CGPoint(x: middle - 17, y: bottom - 34))
            path.addLine(to: CGPoint(x: middle - 13, y: bottom + 1))
            path.addLine(to: CGPoint(x: middle + 13, y: bottom + 1))
            path.addLine(to: CGPoint(x: middle + 17, y: bottom - 34))
        }
        context.stroke(glass, with: .color(palette.textPrimary.opacity(0.7)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }

    /// Les montagnes poussent, le soleil se lève derrière.
    private func peaks(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let gone: CGFloat = 1 - ease(time, 0.93, 0.98)
        let sun: CGFloat = ease(time, 0.35, 0.65) * gone
        let base: CGFloat = phone.maxY - 14
        context.fill(Path(ellipseIn: CGRect(x: phone.maxX - 20, y: base - 6 - 26 * sun, width: 13, height: 13)), with: .color(palette.warning.opacity(Double(sun))))
        let tall: [(x: CGFloat, height: CGFloat, tone: Color)] = [(0.52, 30, palette.study), (0.24, 22, palette.work), (0.74, 15, palette.work)]
        for (index, one) in tall.enumerated() {
            let height: CGFloat = one.height * ease(time, 0.08 + Double(index) * 0.1, 0.3 + Double(index) * 0.1) * gone
            let middle: CGFloat = phone.minX + phone.width * one.x
            let peak: Path = Path { (path: inout Path) in
                path.move(to: CGPoint(x: middle - 14, y: base))
                path.addLine(to: CGPoint(x: middle, y: base - height))
                path.addLine(to: CGPoint(x: middle + 14, y: base))
                path.closeSubpath()
            }
            context.fill(peak, with: .color(one.tone))
        }
        bar(&context, CGRect(x: phone.minX, y: base, width: phone.width, height: 14), palette.textSecondary.opacity(0.5), radius: 0)
    }

    /// Un point va d'un lieu à l'autre pendant que la nuit tombe.
    private func film(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let gone: Double = Double(1 - ease(time, 0.93, 0.98))
        let dusk: Double = Double(ease(time, 0.45, 0.8)) * gone
        context.fill(Path(phone), with: .color(Color(hex: 0xCFE3C0)))
        context.fill(Path(phone), with: .color(Color(hex: 0x1B2342).opacity(dusk)))
        let stops: [CGPoint] = [CGPoint(x: phone.minX + 13, y: phone.maxY - 16), CGPoint(x: phone.midX + 2, y: phone.minY + 18), CGPoint(x: phone.maxX - 12, y: phone.midY + 8)]
        let tones: [Color] = [palette.chartStudy, palette.chartErrand, palette.chartWork]
        var road: Path = Path()
        road.addLines(stops)
        context.stroke(road, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 4]))
        for (index, stop) in stops.enumerated() {
            context.fill(Path(ellipseIn: CGRect(x: stop.x - 6, y: stop.y - 6, width: 12, height: 12)), with: .color(.white))
            context.fill(Path(ellipseIn: CGRect(x: stop.x - 4, y: stop.y - 4, width: 8, height: 8)), with: .color(tones[index]))
        }
        let first: CGFloat = ease(time, 0.12, 0.38)
        let second: CGFloat = ease(time, 0.5, 0.76)
        let from: CGPoint = second > 0 ? stops[1] : stops[0]
        let to: CGPoint = second > 0 ? stops[2] : stops[1]
        let share: CGFloat = second > 0 ? second : first
        let dot: CGPoint = CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
        context.fill(Path(ellipseIn: CGRect(x: dot.x - 5, y: dot.y - 5, width: 10, height: 10)), with: .color(.white.opacity(gone)))
        context.fill(Path(ellipseIn: CGRect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7)), with: .color(Color(hex: 0xFF5A4E).opacity(gone)))
    }

    /// La fiche se retourne, puis part du bon côté. Celle d'après attend dessous.
    private func flip(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let turn: CGFloat = ease(time, 0.15, 0.45)
        let leave: CGFloat = ease(time, 0.62, 0.85)
        let next: CGFloat = ease(time, 0.88, 0.98)
        let sheet: CGRect = CGRect(x: phone.midX - 14, y: phone.midY - 11, width: 28, height: 22)
        for level in [2, 1] {
            let lift: CGFloat = level == 1 ? next : 0
            bar(&context, sheet.insetBy(dx: CGFloat(level) * 2 * (1 - lift), dy: 0).offsetBy(dx: 0, dy: CGFloat(level) * 3 * (1 - lift)), level == 1 ? palette.surface : palette.fill, radius: 4)
        }
        guard leave < 1 else {
            bar(&context, CGRect(x: sheet.minX + 7, y: sheet.midY - 1, width: 14, height: 2.5), palette.textPrimary.opacity(Double(next)), radius: 1)
            return
        }
        var page: GraphicsContext = context
        page.opacity = Double(1 - leave)
        page.translateBy(x: sheet.midX + leave * 34, y: sheet.midY)
        page.rotate(by: .degrees(Double(leave) * 22))
        page.scaleBy(x: max(0.04, abs(1 - 2 * turn)), y: 1)
        let face: CGRect = CGRect(x: -14, y: -11, width: 28, height: 22)
        bar(&page, face, turn > 0.5 ? palette.study : palette.surface, radius: 4)
        bar(&page, CGRect(x: -7, y: -1, width: 14, height: 2.5), turn > 0.5 ? palette.background : palette.textPrimary, radius: 1)
    }

    /// Les papiers tombent dans le carton, il se ferme.
    private func box(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let gone: Double = Double(1 - ease(time, 0.93, 0.98))
        let bottom: CGFloat = phone.maxY - 9
        let frame: CGRect = CGRect(x: phone.midX - 17, y: bottom - 22, width: 34, height: 22)
        let tones: [Color] = [palette.work, palette.study, palette.errand]
        for index in 0..<3 {
            let start: Double = 0.06 + Double(index) * 0.15
            let fallen: CGFloat = ease(time, start, start + 0.14)
            let tucked: CGFloat = ease(time, 0.56, 0.64) * 14
            let end: CGFloat = frame.minY - 12 + CGFloat(index % 2) * 4
            let y: CGFloat = phone.minY - 18 + (end - phone.minY + 18) * fallen + tucked
            bar(&context, CGRect(x: frame.minX + 3 + CGFloat(index) * 10, y: y, width: 9, height: 17), tones[index].opacity(0.85 * gone), radius: 2)
        }
        bar(&context, frame, Color(hex: 0xC4955F).opacity(gone), radius: 2)
        let shut: CGFloat = ease(time, 0.64, 0.74)
        for side in [CGFloat(-1), 1] {
            let hinge: CGPoint = CGPoint(x: side < 0 ? frame.minX : frame.maxX, y: frame.minY)
            let angle: CGFloat = (1 - shut) * 2.2
            let tip: CGPoint = CGPoint(x: hinge.x - side * 16 * cos(angle), y: hinge.y - 16 * sin(angle))
            let line: Path = Path { (path: inout Path) in
                path.move(to: hinge)
                path.addLine(to: tip)
            }
            context.stroke(line, with: .color(Color(hex: 0xA97C4C).opacity(gone)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
        bar(&context, CGRect(x: phone.midX - 3.5, y: frame.minY - 1, width: 7, height: 11 * ease(time, 0.76, 0.82)), Color(hex: 0xEBD9B4).opacity(gone), radius: 1)
    }

    /// Une note se tape, le compteur monte.
    private func grade(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let middle: CGPoint = CGPoint(x: phone.midX, y: phone.minY + 30)
        let reached: Double = 0.2 + 0.28 * Double(ease(time, 0.3, 0.42)) + 0.3 * Double(ease(time, 0.62, 0.74))
        for index in 0..<13 {
            let ratio: Double = Double(index) / 12
            let angle: Double = (-200 + ratio * 220) * .pi / 180
            let line: Path = Path { (path: inout Path) in
                path.move(to: CGPoint(x: middle.x + 15 * cos(angle), y: middle.y + 15 * sin(angle)))
                path.addLine(to: CGPoint(x: middle.x + 10.5 * cos(angle), y: middle.y + 10.5 * sin(angle)))
            }
            context.stroke(line, with: .color(ratio <= reached ? palette.study : palette.fill), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        }
        for index in 0..<2 {
            let y: CGFloat = phone.minY + 44 + CGFloat(index) * 12
            let filled: CGFloat = ease(time, 0.2 + Double(index) * 0.32, 0.3 + Double(index) * 0.32)
            bar(&context, CGRect(x: phone.minX + 6, y: y + 2, width: 13, height: 4), palette.fill)
            bar(&context, CGRect(x: phone.maxX - 17, y: y, width: 11, height: 8), palette.fill)
            bar(&context, CGRect(x: phone.maxX - 17, y: y, width: 11 * filled, height: 8), palette.study)
        }
    }

    /// L'avion part, sa ligne se coche.
    private func plane(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let flown: CGFloat = ease(time, 0.15, 0.6)
        let start: CGPoint = CGPoint(x: phone.minX + 7, y: phone.minY + 40)
        let end: CGPoint = CGPoint(x: phone.maxX - 9, y: phone.minY + 16)
        func spot(_ t: CGFloat) -> CGPoint {
            let lift: CGFloat = 4 * t * (1 - t) * 10
            return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t - lift)
        }
        let trail: Path = Path { (path: inout Path) in
            path.move(to: start)
            for step in 1...12 { path.addLine(to: spot(flown * CGFloat(step) / 12)) }
        }
        context.stroke(trail, with: .color(palette.work), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 3]))
        let here: CGPoint = spot(flown)
        let next: CGPoint = spot(min(1, flown + 0.04))
        var paper: GraphicsContext = context
        paper.translateBy(x: here.x, y: here.y)
        paper.rotate(by: .radians(flown >= 1 ? -0.1 : Double(atan2(next.y - here.y, next.x - here.x))))
        let wings: Path = Path { (path: inout Path) in
            path.addLines([CGPoint(x: 7, y: 0), CGPoint(x: -6, y: -5), CGPoint(x: -3, y: 0), CGPoint(x: -6, y: 5)])
            path.closeSubpath()
        }
        paper.fill(wings, with: .color(palette.textPrimary))
        for index in 0..<2 {
            let y: CGFloat = phone.minY + 50 + CGFloat(index) * 11
            bar(&context, CGRect(x: phone.minX + 6, y: y, width: 18, height: 5), palette.fill)
            bar(&context, CGRect(x: phone.maxX - 14, y: y - 1, width: 8, height: 7), index == 0 && time > 0.62 ? palette.work : palette.fill)
        }
    }

    /// Les affaires tombent dans le sac, le rabat se ferme.
    private func bag(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let body: CGRect = CGRect(x: phone.midX - 13, y: phone.midY - 4, width: 26, height: 28)
        let colors: [Color] = [palette.warning, palette.study, palette.errand]
        for index in 0..<3 {
            let from: Double = 0.08 + Double(index) * 0.18
            let fall: CGFloat = ease(time, from, from + 0.2)
            if fall <= 0 { continue }
            let x: CGFloat = phone.midX - 12 + CGFloat(index) * 8
            let rest: CGFloat = body.minY + 8
            bar(&context, CGRect(x: x, y: phone.minY - 10 + (rest - phone.minY + 10) * fall, width: 7, height: 11), colors[index])
        }
        bar(&context, CGRect(x: body.minX, y: body.minY + 12, width: body.width, height: body.height - 12), palette.work, radius: 6)
        bar(&context, CGRect(x: body.minX + 6, y: body.minY + 18, width: body.width - 12, height: 6), palette.workSoft)
        let closed: CGFloat = ease(time, 0.7, 0.82)
        if closed > 0 { bar(&context, CGRect(x: body.minX, y: body.minY + 12 - 10 * closed, width: body.width, height: 12 * closed), palette.work, radius: 5) }
    }

    /// La lune traverse, le soleil se lève.
    private func night(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let middle: CGPoint = CGPoint(x: phone.midX, y: phone.midY + 12)
        let radius: CGFloat = 16
        func spot(_ t: CGFloat) -> CGPoint {
            let angle: CGFloat = .pi * (1 + t)
            return CGPoint(x: middle.x + radius * cos(angle), y: middle.y + radius * sin(angle))
        }
        let walked: CGFloat = ease(time, 0.1, 0.7)
        for (part, color) in [(CGFloat(1), palette.fill), (walked, palette.study)] {
            let arc: Path = Path { (path: inout Path) in
                path.move(to: spot(0))
                for step in 1...16 { path.addLine(to: spot(part * CGFloat(step) / 16)) }
            }
            context.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        for (x, y) in [(CGFloat(-12), CGFloat(-28)), (4, -33), (13, -24)] {
            var star: GraphicsContext = context
            star.opacity = Double(1 - ease(time, 0.6, 0.78))
            star.fill(Path(ellipseIn: CGRect(x: middle.x + x, y: middle.y + y, width: 2.5, height: 2.5)), with: .color(palette.textSecondary))
        }
        let here: CGPoint = spot(walked)
        let isDay: Bool = time > 0.72
        let size: CGFloat = isDay ? 12 : 9
        context.fill(Path(ellipseIn: CGRect(x: here.x - size / 2, y: here.y - size / 2, width: size, height: size)), with: .color(isDay ? palette.warning : palette.textPrimary))
    }

    /// La fleur s'ouvre et se referme.
    private func breath(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let fill: CGFloat = CGFloat(0.5 - 0.5 * cos(time * 2 * .pi))
        for index in 0..<8 {
            let angle: CGFloat = CGFloat(index) * .pi / 4 + fill * 0.7
            let far: CGFloat = 8 * fill
            let size: CGFloat = 12 + 5 * fill
            let middle: CGPoint = CGPoint(x: phone.midX + far * cos(angle), y: phone.midY + far * sin(angle))
            context.fill(Path(ellipseIn: CGRect(x: middle.x - size / 2, y: middle.y - size / 2, width: size, height: size)), with: .color(palette.study.opacity(0.28)))
        }
    }

    /// Le sable coule, puis le sablier se retourne.
    private func sand(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let left: Double = 1 - min(1, time / 0.78)
        var glass: GraphicsContext = context
        glass.translateBy(x: phone.midX, y: phone.midY)
        glass.rotate(by: .degrees(Double(ease(time, 0.82, 0.98)) * 180))
        func shape(_ spots: [Hourglass.Spot]) -> Path {
            return Path { (path: inout Path) in path.addLines(spots.map { CGPoint(x: $0.x * 28, y: -$0.y * 28) }) }
        }
        glass.fill(shape(Hourglass.outline), with: .color(palette.accentSoft))
        glass.fill(shape(Hourglass.top(left: left)), with: .color(palette.work))
        glass.fill(shape(Hourglass.bottom(left: left)), with: .color(palette.work))
        if left > 0 { bar(&glass, CGRect(x: -0.5, y: 0, width: 1, height: 20), palette.work, radius: 0) }
    }

    /// Le doigt touche un montant, les pièces tombent dans le bocal.
    private func jar(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let unit: CGFloat = 26
        let left: CGFloat = phone.midX - unit / 2
        let bottom: CGFloat = phone.minY + 48
        bar(&context, CGRect(x: left - 2, y: bottom - 32, width: unit + 4, height: 34), palette.accentSoft, radius: 6)
        bar(&context, CGRect(x: left + 4, y: bottom - 35, width: unit - 8, height: 3), palette.accentSoft, radius: 1)
        for index in 0..<13 {
            let spot: CoinJar.Spot = CoinJar.spots[index]
            let lift: Double = index < 5 ? 0 : CoinJar.drop((time - 0.25 - Double(index - 5) * 0.04) / 0.3)
            if lift >= 1 { continue }
            let center: CGPoint = CGPoint(x: left + spot.x * unit, y: bottom - (spot.y + lift * 1.6) * unit)
            context.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: .color((spot.isSilver ? CoinJarDrawing.silver : CoinJarDrawing.gold)[1]))
        }
        bar(&context, CGRect(x: phone.midX - 10, y: phone.maxY - 15, width: 20, height: 8), palette.accent, radius: 4)
        finger(&context, CGPoint(x: phone.midX, y: phone.maxY - 10), alpha: ease(time, 0.08, 0.16) * (1 - ease(time, 0.3, 0.4)))
    }

    /// Le doigt fait le tour de l'anneau, le morceau touché s'allume.
    private func dial(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let center: CGPoint = CGPoint(x: phone.midX, y: phone.midY)
        let hour: Double = 7 + Double(ease(time, 0.15, 0.85)) * 13
        var ring: Path = Path()
        ring.addArc(center: center, radius: 13, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
        context.stroke(ring, with: .color(palette.accentSoft), lineWidth: 5)
        for (from, to, color) in [(8.0, 11.0, palette.study), (14.0, 18.0, palette.work)] {
            var arc: Path = Path()
            arc.addArc(center: center, radius: 13, startAngle: .degrees(DialMath.degrees(hour: from)),
                       endAngle: .degrees(DialMath.degrees(hour: to)), clockwise: false)
            let isTouched: Bool = hour >= from && hour < to
            context.stroke(arc, with: .color(color.opacity(isTouched ? 1 : 0.4)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            if isTouched { bar(&context, CGRect(x: center.x - 6, y: center.y - 2, width: 12, height: 4), color, radius: 2) }
        }
        finger(&context, DialMath.point(hour: hour, radius: 13, center: center), alpha: ease(time, 0.05, 0.15) * (1 - ease(time, 0.88, 0.98)))
    }

    /// Une ligne d'arrivée, deux barres : la nouvelle est là quatre fois plus tôt.
    private func speed(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let out: Double = Double(1 - ease(time, 0.94, 1))
        let full: CGFloat = phone.width - 10
        for (i, end) in [0.28, 0.88].enumerated() {
            let y: CGFloat = phone.minY + 14 + CGFloat(i) * 20
            bar(&context, CGRect(x: phone.minX + 5, y: y, width: full, height: 12), palette.accentSoft, radius: 6)
            var moving: GraphicsContext = context
            moving.opacity = out
            bar(&moving, CGRect(x: phone.minX + 5, y: y, width: max(12, full * ease(time, 0.08, end)), height: 12), i == 0 ? palette.work : palette.textSecondary, radius: 6)
        }
    }

    /// Une bulle touchée part remplir le champ.
    private func fill(_ context: inout GraphicsContext, phone: CGRect, time: Double) {
        let move: CGFloat = ease(time, 0.32, 0.55) * (1 - ease(time, 0.94, 1))
        let field: CGRect = CGRect(x: phone.minX + 5, y: phone.minY + 12, width: 30, height: 13)
        bar(&context, field, palette.accentSoft, radius: 5)
        for i in 0..<2 {
            bar(&context, CGRect(x: phone.minX + 5 + CGFloat(i) * 16, y: phone.minY + 40, width: 14, height: 9), palette.accentSoft, radius: 4.5)
        }
        let start: CGPoint = CGPoint(x: phone.minX + 5, y: phone.minY + 40)
        let end: CGPoint = CGPoint(x: field.minX + 3, y: field.minY + 2)
        bar(&context, CGRect(x: start.x + (end.x - start.x) * move, y: start.y + (end.y - start.y) * move, width: 14 + 6 * move, height: 9), palette.work, radius: 4.5)
        finger(&context, CGPoint(x: phone.minX + 13, y: phone.minY + 47), alpha: ease(time, 0.12, 0.25) - ease(time, 0.32, 0.42))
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
