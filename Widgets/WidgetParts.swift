import SwiftUI
import WidgetKit
import AppIntents

/// Couleurs du thème de l'app, selon l'apparence du système.
enum WidgetPalette {
    static func current(_ scheme: ColorScheme) -> Palette { return scheme == .dark ? Theme.dark : Theme.light }
}

/// Chrono natif : avance tout seul, sans rafraîchissement.
struct ElapsedTimerText: View {
    let start: Date

    var body: some View {
        Text(timerInterval: start...start.addingTimeInterval(86_400), countsDown: false)
            .monospacedDigit()
    }
}

/// Décompte natif jusqu'à la fin prévue. L'appelant vérifie que `end` est après `start`.
struct RemainingTimerText: View {
    let start: Date
    let end: Date

    var body: some View {
        Text(timerInterval: start...max(start, end), countsDown: true)
            .monospacedDigit()
    }
}

struct SessionProgressBar: View {
    let start: Date
    let end: Date
    let tint: Color

    var body: some View {
        ProgressView(timerInterval: start...max(start, end), countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            .progressViewStyle(.linear)
            .tint(tint)
            .accessibilityHidden(true)
    }
}

/// Contenu sans données ou module coupé. Un tap n'importe où ouvre l'app.
struct WidgetFallbackView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let content: WidgetContent

    private var message: String { return content == .moduleOff ? WidgetTexts.moduleOff : WidgetTexts.openApp }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(message)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "arrow.up.forward.app")
            }
            .accessibilityLabel(message)
        case .accessoryRectangular:
            Label(message, systemImage: "arrow.up.forward.app")
                .font(.headline)
        default:
            home
        }
    }

    private var home: some View {
        let palette: Palette = WidgetPalette.current(scheme)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Image(systemName: "clock")
                .font(.title2)
                .foregroundStyle(palette.accent)
                .accessibilityHidden(true)
            Text(message)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            if content == .unavailable {
                Text(WidgetTexts.openAppDetail)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WidgetActionButton<I: AppIntent>: View {
    let title: String
    let symbol: String
    let intent: I
    let foreground: Color
    let background: Color

    var body: some View {
        Button(intent: intent) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(foreground)
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: 36)
                .background(background, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
