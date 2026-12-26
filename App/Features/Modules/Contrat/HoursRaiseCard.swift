import SwiftUI

/// Douze semaines au-dessus du contrat, et la durée qu'il devrait avoir. Avant douze : le chemin déjà fait.
struct HoursRaiseCard: View {
    @Environment(\.palette) private var palette
    let raise: HoursRaise

    var body: some View {
        PLTCard {
            Text(raise.isDue ? "Ton contrat devrait passer à" : "Tu dépasses ton contrat").font(.headline)
            Text(Formatting.duration(minutes: raise.averageMinutes))
                .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            PLTGrow { (growth: Double) in
                HoursRaiseBars(raise: raise, growth: growth, bar: palette.chartWork, extra: palette.accent, line: palette.textSecondary, empty: palette.fill)
            }
            .frame(height: 96)
            .accessibilityHidden(true)
            CTNote(text: raise.isDue ? "Ta moyenne sur 12 semaines, pour un contrat de \(DonneesText.glued(Formatting.duration(minutes: raise.contractMinutes))). À vérifier"
                       : "En moyenne, semaine \(raise.weeks.count) sur 12. À 12, ton contrat devrait suivre. À vérifier")
            if raise.isDue {
                NavigationLink {
                    WorkMessageView(kind: .raiseHours)
                } label: {
                    Label("Le demander", systemImage: "paperplane.fill")
                }
                .buttonStyle(.pltPrimary)
            }
            CTSourceLink(source: HoursRaise.source)
        }
    }
}

/// Une barre par semaine. Ce qui dépasse la ligne du contrat change de couleur, les semaines à venir restent vides.
struct HoursRaiseBars: View, Animatable {
    let raise: HoursRaise
    var growth: Double
    let bar: Color
    let extra: Color
    let line: Color
    let empty: Color

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let count: Int = HoursRaise.weeksNeeded
            let gap: Double = 5
            let width: Double = (Double(size.width) - gap * Double(count - 1)) / Double(count)
            let height: Double = Double(size.height)
            let top: Double = Double(max(raise.weeks.max() ?? 1, raise.contractMinutes + HoursRaise.extraMinutes))
            let limit: Double = height * Double(raise.contractMinutes) / top
            for index in 0..<count {
                let x: Double = Double(index) * (width + gap)
                guard index < raise.weeks.count else {
                    context.fill(Path(roundedRect: CGRect(x: x, y: height - 6, width: width, height: 6), cornerRadius: 3), with: .color(empty))
                    continue
                }
                // Une semaine après l'autre.
                let share: Double = min(1, max(0, growth * 1.8 - Double(index) / Double(count) * 0.8))
                let tall: Double = max(4, height * Double(raise.weeks[index]) / top * share)
                let shape: Path = Path(roundedRect: CGRect(x: x, y: height - tall, width: width, height: tall), cornerRadius: min(5, tall / 2))
                context.fill(shape, with: .color(bar))
                if tall > limit {
                    var over: GraphicsContext = context
                    over.clip(to: Path(CGRect(x: x, y: height - tall, width: width, height: tall - limit)))
                    over.fill(shape, with: .color(extra))
                }
            }
            var rule: Path = Path()
            rule.move(to: CGPoint(x: 0, y: height - limit))
            rule.addLine(to: CGPoint(x: Double(size.width), y: height - limit))
            context.stroke(rule, with: .color(line), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4]))
        }
    }
}
