import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

/// Live Activity de la session : écran verrouillé et Dynamic Island.
struct SessionLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivityAttributes.self) { context in
            SessionLockScreenView(sessionID: context.attributes.sessionID, state: context.state, isStale: context.isStale)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    SessionIslandIcon(state: context.state).font(.title2)
                }
                DynamicIslandExpandedRegion(.center) {
                    SessionIslandTitle(state: context.state)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SessionIslandDuration(state: context.state, maxWidth: 96).font(.system(.title3, design: .rounded).weight(.bold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SessionIslandBottom(sessionID: context.attributes.sessionID, state: context.state)
                }
            } compactLeading: {
                SessionIslandIcon(state: context.state)
            } compactTrailing: {
                SessionIslandDuration(state: context.state).font(.system(.caption, design: .rounded).weight(.bold))
            } minimal: {
                SessionIslandMinimal(state: context.state)
            }
        }
    }
}

private struct SessionLockScreenView: View {
    @Environment(\.colorScheme) private var scheme
    let sessionID: UUID
    let state: SessionActivityAttributes.ContentState
    let isStale: Bool

    private var palette: Palette { return WidgetPalette.current(scheme) }
    private var colors: WidgetColors { return WidgetColors(tone: state.activity.tone, palette: palette) }
    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            header
            if state.phase == .running { runningBody } else { endedBody }
        }
        .padding(14)
        .activityBackgroundTint(colors.base)
        .activitySystemActionForegroundColor(palette.heroOn)
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: state.phase == .toConfirm ? "questionmark" : state.activity.symbolName)
                .font(.body.weight(.bold))
                .foregroundStyle(state.phase == .toConfirm ? palette.warning : colors.fill)
                .frame(width: 40, height: 40)
                .background(colors.well, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(state.activity.title).font(.system(.headline, design: .rounded)).foregroundStyle(palette.heroOn)
                if let place = state.placeName {
                    Text(place).font(.subheadline).foregroundStyle(colors.secondary).lineLimit(1).privacySensitive()
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            if state.phase == .running {
                ElapsedTimerText(start: state.start, pausedAt: state.pausedAt)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.heroOn)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 160, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private var runningBody: some View {
        if let end = state.plannedEnd, end > state.start {
            SessionProgressBar(start: state.start, end: end, tint: colors.fill)
        }
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text("Arrivée \(Formatting.clock(state.start, calendar: calendar))")
                Text(isStale ? WidgetTexts.expired : SessionPauseText.line(state, calendar: calendar))
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(colors.secondary)
            Spacer(minLength: Theme.Spacing.s)
            if state.canPause == true {
                SessionPauseButton(sessionID: sessionID, isPaused: state.pausedAt != nil, foreground: palette.heroOn, background: colors.well)
            }
            WidgetActionButton(title: "Terminer", symbol: "stop.fill", intent: EndSessionLiveIntent(sessionID: sessionID.uuidString),
                               foreground: palette.onVivid, background: colors.fill)
        }
    }

    private var endedBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(state.phase == .toConfirm ? WidgetTexts.toConfirm : WidgetTexts.ended)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(palette.heroOn)
            Text(SessionEndedText.summary(state, calendar: calendar))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(colors.secondary)
        }
    }
}

/// Pause ou reprise, en rond à côté de « Terminer ».
private struct SessionPauseButton: View {
    let sessionID: UUID
    let isPaused: Bool
    let foreground: Color
    let background: Color

    var body: some View {
        Button(intent: TogglePauseLiveIntent(sessionID: sessionID.uuidString)) {
            Image(systemName: isPaused ? "play.fill" : "pause.fill")
                .font(.body.weight(.bold))
                .foregroundStyle(foreground)
                .frame(width: 44, height: 44)
                .background(background, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPaused ? "Reprendre" : "Mettre en pause")
    }
}

private enum SessionPauseText {
    static func line(_ state: SessionActivityAttributes.ContentState, calendar: Calendar) -> String {
        if let start = state.pausedAt { return WidgetTexts.paused(since: start, calendar: calendar) }
        return WidgetTexts.plannedEnd(state.plannedEnd, calendar: calendar)
    }
}

private enum SessionEndedText {
    /// "17:56 à 21:00, 3 h 04"
    static func summary(_ state: SessionActivityAttributes.ContentState, calendar: Calendar) -> String {
        let end: Date = state.end ?? state.start
        let seconds: Int = max(0, Int(end.timeIntervalSince(state.start)))
        return "\(Formatting.clock(state.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)), \(Formatting.duration(seconds: seconds))"
    }
}

// Dynamic Island : toujours sur fond noir, donc palette sombre.

private struct SessionIslandIcon: View {
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        Image(systemName: state.phase == .toConfirm ? "questionmark" : state.activity.symbolName)
            .foregroundStyle(state.phase == .toConfirm ? Theme.dark.warning : state.activity.tone.color(Theme.dark))
            .accessibilityLabel(state.phase == .toConfirm ? WidgetTexts.toConfirm : state.activity.title)
    }
}

/// Îlot réduit : l'icône dans un cadran qui avance tout seul quand la fin est connue.
private struct SessionIslandMinimal: View {
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        if state.phase == .running, let end = state.plannedEnd, end > state.start {
            ProgressView(timerInterval: state.start...end, countsDown: false, label: { EmptyView() }, currentValueLabel: {
                SessionIslandIcon(state: state).font(.caption2)
            })
            .progressViewStyle(.circular)
            .tint(state.activity.tone.color(Theme.dark))
        } else {
            SessionIslandIcon(state: state)
        }
    }
}

private struct SessionIslandDuration: View {
    let state: SessionActivityAttributes.ContentState
    var maxWidth: CGFloat = 64

    var body: some View {
        if state.phase == .running {
            // Un texte de chrono prend toute la largeur disponible : on la borne.
            ElapsedTimerText(start: state.start, pausedAt: state.pausedAt)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: maxWidth, alignment: .trailing)
        } else {
            Text(Formatting.duration(seconds: max(0, Int((state.end ?? state.start).timeIntervalSince(state.start)))))
                .monospacedDigit()
        }
    }
}

private struct SessionIslandTitle: View {
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 0) {
            Text(state.activity.title).font(.system(.headline, design: .rounded))
            if let place = state.placeName {
                Text(place).font(.caption).foregroundStyle(Theme.dark.textSecondary).lineLimit(1).privacySensitive()
            }
        }
    }
}

private struct SessionIslandBottom: View {
    let sessionID: UUID
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        if state.phase == .running {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Arrivée \(Formatting.clock(state.start, calendar: Calendar.current))")
                    Text(SessionPauseText.line(state, calendar: Calendar.current))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.dark.textSecondary)
                Spacer(minLength: Theme.Spacing.s)
                if state.canPause == true {
                    SessionPauseButton(sessionID: sessionID, isPaused: state.pausedAt != nil, foreground: Theme.dark.heroOn,
                                       background: WidgetColors(tone: state.activity.tone, palette: Theme.dark).well)
                }
                WidgetActionButton(title: "Terminer", symbol: "stop.fill", intent: EndSessionLiveIntent(sessionID: sessionID.uuidString),
                                   foreground: Theme.dark.onVivid,
                                   background: WidgetColors(tone: state.activity.tone, palette: Theme.dark).fill)
            }
        } else {
            Text(SessionEndedText.summary(state, calendar: Calendar.current))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.dark.textSecondary)
        }
    }
}
