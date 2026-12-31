import SwiftUI

/// Demi-cadran de la semaine : fait au centre, prévu et écart au contrat dessous. Sert à Stats et à Mon contrat.
struct SemaineCadran: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: StatsWeekPlan
    var tone: PLTTone = .work
    /// Semaine finie : ce qui manque est en moins, pas « à faire ».
    var isFinished: Bool = false

    private func text(_ seconds: Int) -> String {
        return DonneesText.glued(Formatting.duration(seconds: seconds))
    }

    private var summary: String {
        var parts: [String] = ["\(text(plan.doneSeconds)) faites"]
        if let target = plan.targetSeconds { parts.append("contrat \(text(target))") }
        if plan.remainingSeconds > 0 { parts.append("\(text(plan.plannedSeconds)) avec le prévu") }
        if plan.waitingSeconds > 0 { parts.append("\(text(plan.waitingSeconds)) à confirmer") }
        if let gap = plan.gap(isFinished: isFinished) { parts.append(gap.text) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            PLTArcGauge(done: Double(plan.doneSeconds), planned: Double(plan.remainingSeconds),
                        target: plan.targetSeconds.map { Double($0) }, tone: tone, summary: summary) {
                VStack(spacing: Theme.Spacing.xxs) {
                    GrandChiffre(plan.doneSeconds == 0 ? "0 h" : Formatting.duration(seconds: plan.doneSeconds), size: 50)
                    if let target = plan.targetSeconds {
                        PLTHeroCaption("sur \(text(target))")
                    } else {
                        PLTHeroCaption(isFinished ? "faites" : "cette semaine")
                    }
                }
            }
            footer
        }
        .frame(maxWidth: .infinity)
    }

    /// Une ligne si tout tient, sinon l'écart au-dessus et le détail dessous : jamais une durée coupée en deux.
    private var footer: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: Theme.Spacing.xs) {
                    parts
                    gapLabel
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Spacing.m) {
                        parts
                        gapLabel
                    }
                    .lineLimit(1)
                    VStack(spacing: Theme.Spacing.xs) {
                        gapLabel
                        HStack(spacing: Theme.Spacing.m) { parts }
                    }
                }
            }
        }
        .font(.system(.headline, design: .rounded).monospacedDigit())
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var parts: some View {
        if plan.remainingSeconds > 0 {
            Text(DonneesText.glued("Prévu \(text(plan.remainingSeconds))"))
        }
        if plan.waitingSeconds > 0 {
            Text(DonneesText.glued("À confirmer \(text(plan.waitingSeconds))"))
        }
    }

    @ViewBuilder private var gapLabel: some View {
        if let gap = plan.gap(isFinished: isFinished) {
            Text(gap.text)
                .foregroundStyle(gap.isMore ? palette.heroOver : palette.heroOn)
        }
    }
}

/// Carte de barres : toucher une barre affiche sa valeur en haut à droite.
struct BarresCarte<Extra: View>: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pltReduceAnimations) private var reduceAnimations
    @State private var selected: Int? = nil
    private let title: String
    private let items: [PLTBarItem]
    private let tone: PLTTone
    private let extra: Extra

    init(title: String, items: [PLTBarItem], tone: PLTTone = .work, @ViewBuilder extra: () -> Extra) {
        self.title = title
        self.items = items
        self.tone = tone
        self.extra = extra()
    }

    /// Barre touchée, sinon celle d'aujourd'hui, sinon la dernière qui a une valeur.
    private var shown: PLTBarItem? {
        if let id = selected, let item = items.first(where: { $0.id == id }) { return item }
        return items.first(where: { $0.isCurrent }) ?? items.last(where: { $0.done > 0 })
    }

    var body: some View {
        PLTCard {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    heading
                    Spacer(minLength: Theme.Spacing.s)
                    value.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    heading
                    value
                }
            }
            PLTBarChart(items: items, tone: tone, selectedID: shown?.id, onSelect: { (id: Int) in select(id) })
            extra
        }
    }

    private var heading: some View {
        Text(title)
            .font(.system(.headline, design: .rounded))
            .accessibilityAddTraits(.isHeader)
    }

    private var value: some View {
        Text(shown?.summary ?? "")
            .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
            .foregroundStyle(palette.textSecondary)
    }

    private func select(_ id: Int) {
        withAnimation(reduceMotion || reduceAnimations ? nil : .spring(duration: 0.25)) {
            selected = id
        }
    }
}

extension BarresCarte where Extra == EmptyView {
    init(title: String, items: [PLTBarItem], tone: PLTTone = .work) {
        self.init(title: title, items: items, tone: tone, extra: { EmptyView() })
    }
}
