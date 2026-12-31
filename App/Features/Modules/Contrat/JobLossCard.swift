import SwiftUI

/// Le chômage après ce contrat : une barre par semaine qu'il faut, remplie quand elle est couverte.
struct JobLossCard: View {
    @Environment(\.palette) private var palette
    let right: JobLossRight

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        PLTCard {
            Text("Chômage après ce contrat").font(.headline)
            Text(answer)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .contentTransition(.opacity)
                .animation(.snappy, value: right)
                .fixedSize(horizontal: false, vertical: true)
            if !right.isResignation {
                JobLossWeeks(days: right.days)
                CTNote(text: "\(DonneesText.plural(right.days, "jour compté", "jours comptés")), il en faut \(JobLossRight.neededDays). Une semaine sous contrat en compte 5.")
                if right.isEnough, let limit = calendar.date(byAdding: .year, value: 1, to: right.lastDay) {
                    PLTRow(symbol: "calendar.badge.clock", title: "À demander avant", value: DonneesText.day(limit, calendar: calendar), showsSeparator: false)
                        .padding(.horizontal, -Theme.Spacing.m)
                }
            }
            CTNote(text: right.isResignation ? "Sauf exceptions, à vérifier" : "Si tu cherches un travail et que tu peux en prendre un. \(JobLossRight.usualDays) jours si tu y as déjà eu droit. À vérifier")
            CTSourceLink(source: JobLossRight.source)
        }
    }

    private var answer: String {
        if right.isResignation { return "Pas après une démission" }
        return right.isEnough ? "Tu peux y avoir droit" : "Il manque \(DonneesText.plural(right.missingDays, "jour", "jours")) de contrat"
    }
}

/// Vingt-deux semaines, sur deux rangs.
private struct JobLossWeeks: View {
    @Environment(\.palette) private var palette
    let days: Int

    var body: some View {
        PLTGrow { (growth: Double) in
            Canvas { (context: inout GraphicsContext, size: CGSize) in
                let columns: Int = 11
                let gap: CGFloat = 4
                let side: CGFloat = (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
                let height: CGFloat = (size.height - gap) / 2
                let done: Double = Double(days) / 5 * growth
                for index in 0..<22 {
                    let x: CGFloat = CGFloat(index % columns) * (side + gap)
                    let y: CGFloat = CGFloat(index / columns) * (height + gap)
                    let box: CGRect = CGRect(x: x, y: y, width: side, height: height)
                    let shape: Path = Path(roundedRect: box, cornerRadius: 4)
                    context.fill(shape, with: .color(palette.fill))
                    // La dernière semaine s'arrête au troisième jour : 108, pas 110.
                    let part: Double = min(1, max(0, done - Double(index)))
                    if part <= 0 { continue }
                    var inside: GraphicsContext = context
                    inside.clip(to: shape)
                    inside.fill(Path(CGRect(x: x, y: y, width: side * CGFloat(part), height: height)), with: .color(palette.success))
                }
            }
            .frame(height: 40)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(min(days, JobLossRight.neededDays)) jours sur \(JobLossRight.neededDays)")
    }
}
