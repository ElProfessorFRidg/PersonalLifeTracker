import SwiftUI

struct BLSelfCompareView: View {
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
        FonctionPage(title: "Toi contre toi", hero: {
            ReponseHero(label: "Taf, tes 4 dernières semaines", value: work.map { percentText($0) } ?? "Pas assez de semaines",
                        note: work.map { "\(Formatting.duration(minutes: $0.current)) par semaine, contre \(Formatting.duration(minutes: $0.average)) avant" })
        }, content: {
            workDetail(work)
            card(comparison(facts, .education))
        })
    }

    private func percentText(_ c: BLComparison) -> String {
        return (c.percent > 0 ? "+" : (c.percent < 0 ? "-" : "")) + "\(abs(c.percent)) %"
    }

    /// L'écart et les heures sont déjà en grand au-dessus : ici, seulement le jour qui l'explique.
    @ViewBuilder
    private func workDetail(_ comparison: BLComparison?) -> some View {
        if let c = comparison {
            PLTListGroup {
                if abs(c.percent) >= 10 {
                    PLTRow(symbol: "calendar", title: "Écart surtout le", value: BilansStats.weekdayNames[c.topWeekday - 1], showsSeparator: true)
                }
                PLTRow(symbol: "clock.arrow.circlepath", title: "Moyenne sur", value: DonneesText.plural(c.periods, "semaine", "semaines"), showsSeparator: false)
            }
        } else {
            CTNote(text: "Il faut au moins 6 semaines notées.")
        }
    }

    /// Les cours : seulement s'il y a de quoi comparer.
    @ViewBuilder
    private func card(_ comparison: BLComparison?) -> some View {
        if let c = comparison {
            PLTListGroup {
                PLTRow(symbol: "book.fill", title: "Cours, tes 4 dernières semaines",
                       subtitle: "\(Formatting.duration(minutes: c.current)) par semaine, contre \(Formatting.duration(minutes: c.average)) avant",
                       value: percentText(c), showsSeparator: false)
            }
        }
    }
}
