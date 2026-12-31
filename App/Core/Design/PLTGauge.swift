import SwiftUI

/// Jauge : plein = fait, pointillé = prévu, trait = objectif (le contrat). S'adapte seule au bandeau qui la contient.
struct PLTGauge: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var heroTone
    private let done: Double
    private let planned: Double
    private let target: Double?
    private let tone: PLTTone
    private let summary: String

    /// `done`, `planned` (en plus du fait) et `target` dans la même unité. `summary` est lu par VoiceOver.
    init(done: Double, planned: Double = 0, target: Double? = nil, tone: PLTTone = .work, summary: String) {
        self.done = max(0, done)
        self.planned = max(0, planned)
        self.target = target
        self.tone = tone
        self.summary = summary
    }

    /// Échelle : l'objectif ou le total prévu, le plus grand, avec un peu d'air quand on dépasse.
    static func scale(done: Double, planned: Double, target: Double?) -> Double {
        let total: Double = done + planned
        guard let goal = target, goal > 0 else { return max(total, 1) }
        return total > goal ? total * 1.04 : goal
    }

    var body: some View {
        let top: Double = PLTGauge.scale(done: done, planned: planned, target: target)
        let colors: PLTHeroColors? = heroTone.map { PLTHeroColors(tone: $0, palette: palette) }
        let fill: Color = colors?.fill ?? tone.chart(palette)
        let track: Color = colors?.well ?? palette.fill
        let mark: Color = heroTone == nil ? palette.textPrimary : palette.heroOn
        return PLTGrow { (growth: Double) in
            bar(growth: growth, top: top, fill: fill, track: track, mark: mark)
        }
        .frame(height: 12)
        .pltAnimation(value: done)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    /// Que des tracés : la jauge se remplit sans refaire la mise en page à chaque image.
    private func bar(growth: Double, top: Double, fill: Color, track: Color, mark: Color) -> some View {
        return ZStack(alignment: .leading) {
            Capsule().fill(track)
            if planned > 0 {
                PLTGaugeFill(share: min((done + planned) / top, 1) * growth, inset: 0.75).stroke(fill, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            if done > 0 {
                PLTGaugeFill(share: min(done / top, 1) * growth).fill(fill)
            }
            if let goal = target, goal > 0, done + planned > goal {
                PLTGaugeMark(share: goal / top).fill(mark)
            }
        }
    }
}

/// Une part de la largeur, arrondie, jamais plus courte que ronde.
private struct PLTGaugeFill: Shape {
    var share: Double
    var inset: CGFloat = 0

    var animatableData: Double {
        get { return share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let part: CGRect = CGRect(x: rect.minX, y: rect.minY, width: max(rect.width * CGFloat(share), 12), height: rect.height)
        return Capsule().path(in: part.insetBy(dx: inset, dy: inset))
    }
}

/// Le trait de l'objectif, quand il est dépassé.
private struct PLTGaugeMark: Shape {
    let share: Double

    func path(in rect: CGRect) -> Path {
        return Path(CGRect(x: rect.minX + rect.width * CGFloat(share) - 1, y: rect.minY, width: 2.5, height: rect.height))
    }
}

/// « 2 sur 5 » en segments.
struct PLTSegmentBar: View {
    @Environment(\.palette) private var palette
    @Environment(\.pltHeroTone) private var heroTone
    let done: Int
    let total: Int

    var body: some View {
        let colors: PLTHeroColors? = heroTone.map { PLTHeroColors(tone: $0, palette: palette) }
        return HStack(spacing: Theme.Spacing.xs) {
            ForEach(0..<max(total, 1), id: \.self) { (index: Int) in
                Capsule()
                    .fill(index < done ? (colors?.fill ?? palette.chartWork) : (colors?.well ?? palette.fill))
                    .frame(height: 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) sur \(total)")
    }
}

/// Deux réponses côte à côte (« 1 h pleine », « 25 min exacte »). Contour si `isProminent` est faux.
struct PLTChoiceButton: View {
    @Environment(\.palette) private var palette
    let title: String
    let detail: String
    var isProminent: Bool = true
    var isSelected: Bool = false
    let action: () -> Void

    var body: some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous)
        let ink: Color = isProminent ? palette.accentOn : (isSelected ? palette.textPrimary : palette.accent)
        return Button(action: action) {
            VStack(spacing: 0) {
                Text(title.replacingOccurrences(of: " ", with: "\u{00A0}"))
                    .font(.title3.weight(.bold).monospacedDigit())
                Text(detail).font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isProminent ? palette.accent : palette.accentSoft, in: shape)
            .overlay { shape.strokeBorder(palette.accent, lineWidth: isSelected ? 2 : 0) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Bloc en deux colonnes : deux valeurs de même importance séparées par un trait.
struct PLTTwinFigures: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let left: (label: String, value: String)
    let right: (label: String, value: String)

    var body: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.m))
        return layout {
            cell(left)
            cell(right)
        }
    }

    private func cell(_ item: (label: String, value: String)) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(item.label)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(item.value.replacingOccurrences(of: " ", with: "\u{00A0}"))
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
