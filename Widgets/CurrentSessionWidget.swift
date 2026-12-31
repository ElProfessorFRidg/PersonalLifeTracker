import SwiftUI
import WidgetKit

/// « Maintenant » : la session en cours, sinon le prochain créneau, avec les heures du jour et de la semaine.
struct CurrentSessionWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.now", provider: SnapshotProvider()) { entry in
            CurrentSessionView(entry: entry)
        }
        .configurationDisplayName("Maintenant")
        .description("Ta session en cours, tes heures et ton prochain créneau.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct CurrentSessionView: View {
    let entry: WidgetSnapshotEntry

    private var tone: PLTTone {
        guard case .ready(let snapshot) = entry.content else { return .neutral }
        return (snapshot.running?.activity ?? snapshot.currentSlot(at: entry.date)?.activity)?.tone ?? .neutral
    }

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: tone) }
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            CurrentSessionReadyView(snapshot: snapshot, now: entry.date)
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }
}

private struct CurrentSessionReadyView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let snapshot: WidgetSnapshot
    let now: Date

    private var calendar: Calendar { return Calendar.current }
    private var palette: Palette { return WidgetPalette.current(scheme) }
    private var colors: WidgetColors { return WidgetColors(tone: snapshot.running?.activity.tone ?? current?.activity.tone ?? .neutral, palette: palette) }
    private var next: WidgetSnapshot.Slot? { return snapshot.nextSlot(after: now) }
    /// Le créneau prévu de ce moment, quand rien n'est pointé.
    private var current: WidgetSnapshot.Slot? { return snapshot.currentSlot(at: now) }

    var body: some View {
        switch family {
        case .accessoryInline: Label(WidgetTexts.inline(snapshot, now: now, calendar: calendar), systemImage: symbol)
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        case .systemLarge: large
        default: small
        }
    }

    private var symbol: String {
        return snapshot.running?.activity.symbolName ?? (current ?? next)?.activity.symbolName ?? "clock"
    }

    /// Fin prévue seulement si elle est encore devant nous.
    private func futureEnd(_ r: WidgetSnapshot.Running) -> Date? {
        guard let end = r.plannedEnd, end > now, end > r.start else { return nil }
        return end
    }

    // MARK: Écran verrouillé

    @ViewBuilder
    private var circular: some View {
        if let r = snapshot.running, let end = futureEnd(r) {
            ProgressView(timerInterval: r.start...end, countsDown: false, label: { EmptyView() }, currentValueLabel: {
                Image(systemName: symbol)
            })
            .progressViewStyle(.circular)
            .accessibilityLabel(WidgetTexts.inline(snapshot, now: now, calendar: calendar))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: symbol).font(.caption)
                    Text(circularText)
                        .font(.system(.caption, design: .rounded).weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WidgetTexts.inline(snapshot, now: now, calendar: calendar))
        }
    }

    private var circularText: String {
        if let r = snapshot.running { return Formatting.clock(r.start, calendar: calendar) }
        if let slot = current { return Formatting.clock(slot.end, calendar: calendar) }
        guard let slot = next else { return "Rien" }
        return Formatting.clock(slot.start, calendar: calendar)
    }

    @ViewBuilder
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let r = snapshot.running {
                Label("\(r.activity.title) en cours", systemImage: symbol)
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
                figure(r).font(.system(.headline, design: .rounded))
                Text(WidgetTexts.plannedEnd(futureEnd(r), calendar: calendar)).font(.caption)
            } else {
                Label(current == nil ? "Prochain" : "Prévu", systemImage: symbol)
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
                Text(WidgetTexts.idle(snapshot, now: now, calendar: calendar)).font(.headline).lineLimit(1)
                Text("Taf cette semaine : \(WidgetTexts.hours(snapshot.weekMinutes(.work, now: now)))").font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Accueil

    /// "encore 1:50:00" quand la fin est connue, sinon le temps écoulé.
    @ViewBuilder
    private func figure(_ r: WidgetSnapshot.Running) -> some View {
        if let end = futureEnd(r) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("encore")
                RemainingTimerText(start: r.start, end: end)
            }
        } else {
            ElapsedTimerText(start: r.start)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            header
            Spacer(minLength: 0)
            if let r = snapshot.running {
                runningFigure(r)
            } else {
                nextFigure
            }
            Text("Aujourd'hui \(WidgetTexts.hours(todayTotal))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(colors.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// L'icône dans son cadran quand la fin est connue, puis le nom de l'activité.
    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            if let r = snapshot.running, let end = futureEnd(r) {
                WidgetDial(start: r.start, end: end, now: now, colors: colors, lineWidth: 5) { glyph }
                    .frame(width: 44, height: 44)
            } else {
                glyph
                    .frame(width: 36, height: 36)
                    .background(colors.well, in: Circle())
            }
            Text(snapshot.running?.activity.title ?? (current == nil ? WidgetTexts.nothingRunning : "Prévu"))
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(palette.heroOn)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
    }

    private var glyph: some View {
        Image(systemName: snapshot.running == nil && current == nil ? "clock" : symbol)
            .font(.footnote.weight(.bold))
            .foregroundStyle(colors.fill)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func runningFigure(_ r: WidgetSnapshot.Running) -> some View {
        if let end = futureEnd(r) {
            Text("encore").font(.caption).foregroundStyle(colors.secondary)
            bigFigure(RemainingTimerText(start: r.start, end: end))
        } else {
            Text("depuis \(Formatting.clock(r.start, calendar: calendar))").font(.caption.monospacedDigit()).foregroundStyle(colors.secondary)
            bigFigure(ElapsedTimerText(start: r.start))
        }
    }

    private var nextFigure: some View {
        Text(WidgetTexts.idle(snapshot, now: now, calendar: calendar))
            .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
            .foregroundStyle(palette.heroOn)
            .minimumScaleFactor(0.7)
            .widgetAccentable()
    }

    private func bigFigure<V: View>(_ text: V) -> some View {
        return text
            .font(.system(size: 36, weight: .bold, design: .rounded))
            .foregroundStyle(palette.heroOn)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .widgetAccentable()
    }

    private var todayTotal: Int {
        return snapshot.todayMinutes(.work, now: now, calendar: calendar) + snapshot.todayMinutes(.education, now: now, calendar: calendar)
    }

    private var medium: some View {
        HStack(spacing: Theme.Spacing.m) {
            nowPanel
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                hoursRow
                Spacer(minLength: 0)
                action
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Le grand cadran avec le temps restant au centre, sinon l'état et son chiffre.
    @ViewBuilder
    private var nowPanel: some View {
        if let r = snapshot.running, let end = futureEnd(r) {
            WidgetDial(start: r.start, end: end, now: now, colors: colors, lineWidth: 11) {
                VStack(spacing: 0) {
                    Text(r.activity.title).font(.caption.weight(.semibold)).foregroundStyle(colors.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    RemainingTimerText(start: r.start, end: end)
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .foregroundStyle(palette.heroOn)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("fin \(Formatting.clock(end, calendar: calendar))").font(.caption2.monospacedDigit()).foregroundStyle(colors.secondary)
                }
                .padding(.horizontal, Theme.Spacing.xs)
            }
            .frame(width: 124, height: 124)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                header
                Spacer(minLength: 0)
                if let r = snapshot.running { runningFigure(r) } else { nextFigure }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var hoursRow: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            hoursBlock(title: "Taf", activity: .work)
            hoursBlock(title: "Cours", activity: .education)
        }
    }

    private func hoursBlock(title: String, activity: ActivityType) -> some View {
        return VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(activity.tone.color(palette))
            Text(WidgetTexts.hours(snapshot.todayMinutes(activity, now: now, calendar: calendar)))
                .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(palette.heroOn)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("semaine \(WidgetTexts.hours(snapshot.weekMinutes(activity, now: now)))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(colors.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var action: some View {
        if let r = snapshot.running {
            WidgetActionButton(title: "Terminer", symbol: "stop.fill", intent: EndSessionLiveIntent(sessionID: r.id.uuidString),
                               foreground: palette.onVivid, background: colors.fill)
        } else {
            WidgetActionButton(title: "Démarrer", symbol: "play.fill", intent: StartSessionLiveIntent(),
                               foreground: palette.onVivid, background: colors.fill)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                nowPanel
                action
            }
            .frame(minHeight: 124)
            hoursRow
            upcomingList
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var upcomingList: some View {
        let slots: [WidgetSnapshot.Slot] = Array(snapshot.upcoming.filter { $0.start > now }.prefix(3))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if slots.isEmpty {
                Text(WidgetTexts.nothingPlanned).font(.subheadline).foregroundStyle(palette.textPrimary)
            }
            ForEach(slots.indices, id: \.self) { (i: Int) in
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: slots[i].activity.symbolName)
                        .foregroundStyle(slots[i].activity.tone.color(palette))
                        .accessibilityHidden(true)
                    Text(WidgetTexts.next(slots[i], now: now, calendar: calendar))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.system(.subheadline, design: .rounded).monospacedDigit())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }
}
