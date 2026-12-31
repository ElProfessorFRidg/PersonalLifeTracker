import SwiftUI

struct BLSelfCompareView<Top: View>: View {
    private let top: Top

    /// `top` : le choix de la page, au-dessus du chiffre.
    init(@ViewBuilder top: () -> Top) { self.top = top() }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    private func comparison(_ facts: AppFacts, _ activity: ActivityType) -> BLComparison? {
        return BilansStats.weekComparison(facts: facts, activity: activity, now: Date(), calendar: Calendar.current)
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let work: BLComparison? = comparison(facts, .work)
        let short: BLComparison? = work == nil ? BilansStats.lastTwoWeeks(facts: facts, activity: .work, now: Date(), calendar: Calendar.current) : nil
        FonctionPage(title: "Régularité", hero: {
            top
            if let short = short {
                ReponseHero(label: "Taf, ta dernière semaine finie", value: percentText(short),
                            note: "\(Formatting.duration(minutes: short.current)), contre \(Formatting.duration(minutes: short.average)) celle d'avant")
            } else {
                ReponseHero(label: "Taf, tes 4 dernières semaines", value: work.map { percentText($0) } ?? "Pas assez de semaines",
                            note: work.map { "\(Formatting.duration(minutes: $0.current)) par semaine, contre \(Formatting.duration(minutes: $0.average)) avant" })
            }
        }, content: {
            if let short = short { BLWeekShapeView(now: short.recentDays, before: short.earlierDays, tone: .work) }
            workDetail(work, facts)
            if work == nil && short == nil { HorImportButton() }
            card(comparison(facts, .education))
        })
    }

    private func percentText(_ c: BLComparison) -> String {
        if c.percent == 0 { return "Pareil" }
        return (c.percent > 0 ? "+" : "-") + "\(abs(c.percent)) %"
    }

    /// L'écart et les heures sont déjà en grand au-dessus : ici, seulement le jour qui l'explique.
    @ViewBuilder
    private func workDetail(_ comparison: BLComparison?, _ facts: AppFacts) -> some View {
        if let c = comparison {
            BLWeekShapeView(now: c.recentDays, before: c.earlierDays, tone: .work)
            PLTListGroup {
                if abs(c.percent) >= 10 {
                    PLTRow(symbol: "calendar", title: "Écart surtout le", value: BilansStats.weekdayNames[c.topWeekday - 1], showsSeparator: true)
                }
                PLTRow(symbol: "clock.arrow.circlepath", title: "Moyenne sur", value: DonneesText.plural(c.periods, "semaine", "semaines"), showsSeparator: false)
            }
        } else {
            // Une semaine encore vide au milieu peut retarder la comparaison : la barre ne se dit jamais pleine.
            let noted: Int = min(BilansStats.needed - 1, BilansStats.notedWeeks(facts: facts, activity: .work, now: Date(), calendar: Calendar.current))
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                PLTSegmentBar(done: noted, total: BilansStats.needed)
                CTNote(text: "\(noted) sur \(BilansStats.needed) semaines de taf")
            }
        }
    }

    /// Les cours : seulement s'il y a de quoi comparer.
    @ViewBuilder
    private func card(_ comparison: BLComparison?) -> some View {
        if let c = comparison {
            BLWeekShapeView(now: c.recentDays, before: c.earlierDays, tone: .study)
            PLTListGroup {
                PLTRow(symbol: "book.fill", title: "Cours, tes 4 dernières semaines",
                       subtitle: "\(Formatting.duration(minutes: c.current)) par semaine, contre \(Formatting.duration(minutes: c.average)) avant",
                       value: percentText(c), showsSeparator: false)
            }
        }
    }
}
