import SwiftUI
import WidgetKit
import AppIntents

/// Widgets toujours sombres, comme le thème par défaut de l'app, même quand le téléphone est en clair.
enum WidgetPalette {
    static func current(_ scheme: ColorScheme) -> Palette { return Theme.dark }
}

/// Couleurs d'une activité, comme les têtes d'écran de l'app (PLTHeroColors n'est pas dans cette cible).
struct WidgetColors {
    let base: Color
    let secondary: Color
    let well: Color
    let fill: Color

    init(tone: PLTTone, palette p: Palette) {
        switch tone {
        case .work:
            base = p.heroWork; secondary = p.heroWorkOn2; well = p.heroWorkWell; fill = p.heroWorkFill
        case .study:
            base = p.heroStudy; secondary = p.heroStudyOn2; well = p.heroStudyWell; fill = p.heroStudyFill
        case .errand:
            base = p.heroErrand; secondary = p.heroErrandOn2; well = p.heroErrandWell; fill = p.heroErrandFill
        case .accent, .danger, .neutral:
            base = p.heroNeutral; secondary = p.heroNeutralOn2; well = p.heroNeutralWell; fill = p.heroNeutralFill
        }
    }
}

/// Fond d'un widget : l'ambiance de l'activité fond vers le noir.
struct WidgetBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    let tone: PLTTone

    var body: some View {
        let palette: Palette = WidgetPalette.current(scheme)
        LinearGradient(colors: [WidgetColors(tone: tone, palette: palette).base, palette.background], startPoint: .top, endPoint: .bottom)
    }
}

/// Petit cadran : de l'arrivée à la fin prévue. Se met à jour à chaque entrée de la timeline.
struct WidgetDial<Center: View>: View {
    let fraction: Double
    let colors: WidgetColors
    let lineWidth: CGFloat
    private let center: Center

    init(start: Date, end: Date, now: Date, colors: WidgetColors, lineWidth: CGFloat, @ViewBuilder center: () -> Center) {
        let total: Double = max(1, end.timeIntervalSince(start))
        self.fraction = min(max(now.timeIntervalSince(start) / total, 0.02), 1)
        self.colors = colors
        self.lineWidth = lineWidth
        self.center = center()
    }

    var body: some View {
        ZStack {
            Circle().stroke(colors.well, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(fraction))
                .stroke(colors.fill, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            center.padding(lineWidth)
        }
        .padding(lineWidth / 2)
    }
}

/// Chrono natif : avance tout seul, sans rafraîchissement.
struct ElapsedTimerText: View {
    let start: Date
    /// Heure où le chrono s'est arrêté, nil s'il tourne.
    var pausedAt: Date? = nil

    var body: some View {
        Text(timerInterval: start...start.addingTimeInterval(86_400), pauseTime: pausedAt, countsDown: false)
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
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.heroOn)
                .accessibilityHidden(true)
            Text(message)
                .font(.system(.headline, design: .rounded))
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
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(foreground)
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: 44)
                .background(background, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
