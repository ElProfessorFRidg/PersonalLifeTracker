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

/// Neige à Noël, confettis au Nouvel An. Une fois par ouverture de l'app, quelques secondes, puis plus rien ne tourne.
struct AccueilFete: View {
    let now: Date
    let calendar: Calendar

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var start: Date?
    @MainActor private static var hasPlayed: Bool = false
    private static let seconds: Double = 8

    var body: some View {
        ZStack {
            if let start = start, let fete = Fete.of(now, calendar: calendar) {
                TimelineView(.animation) { timeline in
                    drawing(fete, time: timeline.date.timeIntervalSince(start))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            if AccueilFete.hasPlayed || reducesMotion || reducesAnimations || Fete.of(now, calendar: calendar) == nil { return }
            // L'écran d'abord, la fête ensuite : elle ne ralentit pas l'ouverture.
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || AccueilFete.hasPlayed { return }
            AccueilFete.hasPlayed = true
            start = Date()
            try? await Task.sleep(for: .seconds(AccueilFete.seconds))
            start = nil
        }
    }

    private func drawing(_ fete: Fete, time: Double) -> some View {
        let colors: [Color] = fete == .snow ? [Color.white] : [palette.work, palette.study, palette.errand, palette.warning]
        return Canvas { (context: inout GraphicsContext, size: CGSize) in
            for index in 0..<70 {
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
                let color: Color = colors[index % colors.count].opacity(fade)
                var piece: GraphicsContext = context
                piece.translateBy(x: spot.x, y: spot.y)
                if fete == .snow {
                    piece.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: side, height: side)), with: .color(color))
                } else {
                    piece.rotate(by: .radians(time * 3 + seed))
                    piece.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: side * 1.6, height: side), cornerRadius: 1.5), with: .color(color))
                }
            }
        }
    }

    /// Un tirage entre 0 et 1, le même à chaque image.
    private func chance(_ seed: Double, _ salt: Double) -> Double {
        let value: Double = sin(seed * 12.9898 + salt * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }
}
