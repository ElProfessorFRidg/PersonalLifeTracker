import SwiftUI

struct BLSelfCompareView: View {
    var body: some View {
        PLTScreen(title: "Toi contre toi") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    card(facts, activity: .work, verb: "tu as travaillé")
                    card(facts, activity: .education, verb: "tu as eu cours")
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ facts: AppFacts, activity: ActivityType, verb: String) -> some View {
        if let c = BilansStats.monthComparison(facts: facts, activity: activity, now: Date(), calendar: Calendar.current) {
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
