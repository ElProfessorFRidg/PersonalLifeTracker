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
    @Environment(\.colorScheme) private var scheme
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetPalette.current(scheme).surface }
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
    private var next: WidgetSnapshot.Slot? { return snapshot.nextSlot(after: now) }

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
        return snapshot.running?.activity.symbolName ?? next?.activity.symbolName ?? "clock"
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
                        .font(.caption.weight(.semibold).monospacedDigit())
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
                figure(r).font(.headline)
                Text(WidgetTexts.plannedEnd(futureEnd(r), calendar: calendar)).font(.caption)
            } else {
                Label("Prochain", systemImage: symbol)
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
                Text(WidgetTexts.next(next, now: now, calendar: calendar)).font(.headline).lineLimit(1)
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
                smallRunning(r)
            } else {
                Text(WidgetTexts.next(next, now: now, calendar: calendar))
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Text("Aujourd'hui \(WidgetTexts.hours(todayTotal))")
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func smallRunning(_ r: WidgetSnapshot.Running) -> some View {
        if let end = futureEnd(r) {
            Text("encore").font(.caption).foregroundStyle(palette.textSecondary)
            bigFigure(RemainingTimerText(start: r.start, end: end))
            SessionProgressBar(start: r.start, end: end, tint: r.activity.tone.color(palette))
        } else {
            Text("depuis \(Formatting.clock(r.start, calendar: calendar))").font(.caption).foregroundStyle(palette.textSecondary)
            bigFigure(ElapsedTimerText(start: r.start))
        }
    }

    private func bigFigure<V: View>(_ text: V) -> some View {
        return text
            .font(.title2.weight(.bold))
            .foregroundStyle(palette.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .widgetAccentable()
    }

    private var todayTotal: Int {
        return snapshot.todayMinutes(.work, now: now, calendar: calendar) + snapshot.todayMinutes(.education, now: now, calendar: calendar)
    }

    private var header: some View {
        let tone: PLTTone = snapshot.running?.activity.tone ?? .neutral
        return Label(snapshot.running?.activity.title ?? WidgetTexts.nothingRunning, systemImage: snapshot.running == nil ? "clock" : symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tone.color(palette))
            .lineLimit(1)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            nowColumn
            hoursColumn
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var nowColumn: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            header
            if let r = snapshot.running {
                smallRunning(r)
                Spacer(minLength: 0)
                stopButton(r)
            } else {
                Text(WidgetTexts.next(next, now: now, calendar: calendar))
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: 0)
                startButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hoursColumn: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            hoursBlock(title: "Taf", activity: .work, color: palette.work)
            hoursBlock(title: "Cours", activity: .education, color: palette.study)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hoursBlock(title: String, activity: ActivityType, color: Color) -> some View {
        return VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(color)
            Text(WidgetTexts.hours(snapshot.todayMinutes(activity, now: now, calendar: calendar)))
                .font(.headline.monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            Text("semaine \(WidgetTexts.hours(snapshot.weekMinutes(activity, now: now)))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func stopButton(_ r: WidgetSnapshot.Running) -> some View {
        return WidgetActionButton(title: "Terminer", symbol: "stop.fill", intent: EndSessionLiveIntent(sessionID: r.id.uuidString),
                                  foreground: palette.accentOn, background: palette.accent)
    }

    private var startButton: some View {
        return WidgetActionButton(title: "Démarrer", symbol: "play.fill", intent: StartSessionLiveIntent(),
                                  foreground: palette.accentOn, background: palette.accent)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            nowColumn
            Divider()
            HStack(alignment: .top) {
                hoursBlock(title: "Taf", activity: .work, color: palette.work).frame(maxWidth: .infinity, alignment: .leading)
                hoursBlock(title: "Cours", activity: .education, color: palette.study).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            upcomingList
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var upcomingList: some View {
        let slots: [WidgetSnapshot.Slot] = Array(snapshot.upcoming.filter { $0.start > now }.prefix(3))
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("À venir").font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary)
            if slots.isEmpty {
                Text(WidgetTexts.nothingPlanned).font(.subheadline).foregroundStyle(palette.textPrimary)
            }
            ForEach(slots.indices, id: \.self) { (i: Int) in
                HStack {
                    Image(systemName: slots[i].activity.symbolName)
                        .foregroundStyle(slots[i].activity.tone.color(palette))
                        .accessibilityHidden(true)
                    Text(WidgetTexts.next(slots[i], now: now, calendar: calendar))
                        .foregroundStyle(palette.textPrimary)
                }
                .font(.subheadline.monospacedDigit())
            }
        }
    }
}
