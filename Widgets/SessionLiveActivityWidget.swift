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
                    SessionIslandDuration(state: context.state).font(.headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SessionIslandBottom(sessionID: context.attributes.sessionID, state: context.state)
                }
            } compactLeading: {
                SessionIslandIcon(state: context.state)
            } compactTrailing: {
                SessionIslandDuration(state: context.state).font(.caption.weight(.semibold))
            } minimal: {
                SessionIslandIcon(state: context.state)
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
    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            header
            if state.phase == .running { runningBody } else { endedBody }
        }
        .padding(Theme.Spacing.m)
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: state.phase == .toConfirm ? "questionmark" : state.activity.symbolName)
                .foregroundStyle(state.activity.tone.color(palette))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(state.activity.title).font(.headline).foregroundStyle(palette.textPrimary)
                if let place = state.placeName {
                    Text(place).font(.subheadline).foregroundStyle(palette.textSecondary).lineLimit(1).privacySensitive()
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            if state.phase == .running {
                ElapsedTimerText(start: state.start)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private var runningBody: some View {
        if let end = state.plannedEnd, end > state.start {
            SessionProgressBar(start: state.start, end: end, tint: state.activity.tone.color(palette))
        }
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text("Arrivée \(Formatting.clock(state.start, calendar: calendar))")
                Text(isStale ? WidgetTexts.expired : WidgetTexts.plannedEnd(state.plannedEnd, calendar: calendar))
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(palette.textSecondary)
            Spacer(minLength: Theme.Spacing.s)
            WidgetActionButton(title: "Terminer", symbol: "stop.fill", intent: EndSessionLiveIntent(sessionID: sessionID.uuidString),
                               foreground: palette.accentOn, background: palette.accent)
        }
    }

    private var endedBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(state.phase == .toConfirm ? WidgetTexts.toConfirm : WidgetTexts.ended)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(state.phase == .toConfirm ? palette.warning : palette.textPrimary)
            Text(SessionEndedText.summary(state, calendar: calendar))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
        }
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

private struct SessionIslandDuration: View {
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        if state.phase == .running {
            // Un texte de chrono prend toute la largeur disponible : on la borne.
            ElapsedTimerText(start: state.start)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 64, alignment: .trailing)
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
            Text(state.activity.title).font(.headline)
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
                    Text(WidgetTexts.plannedEnd(state.plannedEnd, calendar: Calendar.current))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.dark.textSecondary)
                Spacer(minLength: Theme.Spacing.s)
                WidgetActionButton(title: "Terminer", symbol: "stop.fill", intent: EndSessionLiveIntent(sessionID: sessionID.uuidString),
                                   foreground: Theme.dark.accentOn, background: Theme.dark.accent)
            }
        } else {
            Text(SessionEndedText.summary(state, calendar: Calendar.current))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.dark.textSecondary)
        }
    }
}
