import SwiftUI

struct BLSelfCompareView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    private func comparison(_ facts: AppFacts, _ activity: ActivityType) -> BLComparison? {
        return BilansStats.monthComparison(facts: facts, activity: activity, now: Date(), calendar: Calendar.current)
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let work: BLComparison? = comparison(facts, .work)
        FonctionPage(title: "Toi contre toi", hero: {
            ReponseHero(label: "Taf ce mois-ci, face à ta moyenne", value: work.map { percentText($0) } ?? "Pas assez de mois",
                        note: work.map { "\(Formatting.duration(minutes: $0.current)) contre \(Formatting.duration(minutes: $0.average)) à la même date" })
        }, content: {
            card(work, activity: .work, verb: "tu as travaillé")
            card(comparison(facts, .education), activity: .education, verb: "tu as eu cours")
        })
    }

    private func percentText(_ c: BLComparison) -> String {
        return (c.percent > 0 ? "+" : (c.percent < 0 ? "-" : "")) + "\(abs(c.percent)) %"
    }

    @ViewBuilder
    private func card(_ comparison: BLComparison?, activity: ActivityType, verb: String) -> some View {
        if let c = comparison {
            PLTCard {
                Text(sentence(c, verb: verb)).font(.headline)
                CTNote(text: "\(Formatting.duration(minutes: c.current)) contre \(Formatting.duration(minutes: c.average)) en moyenne à la même date sur \(c.periods) mois.")
            }
        } else {
            PLTCard {
                Text(activity.title).font(.headline)
                CTNote(text: "Il faut au moins 2 mois passés avec des données.")
            }
        }
    }

    private func sentence(_ c: BLComparison, verb: String) -> String {
        if abs(c.percent) < 10 { return "Ce mois-ci \(verb) à peu près comme d'habitude." }
        let way: String = c.percent > 0 ? "de plus" : "de moins"
        return "Ce mois-ci \(verb) \(abs(c.percent)) % \(way) que ta moyenne, surtout le \(BilansStats.weekdayNames[c.topWeekday - 1])."
    }
}
