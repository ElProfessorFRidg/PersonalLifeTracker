import SwiftUI

struct CTMultiSiteView: View {
    @Environment(AppSettings.self) private var settings
    @AppStorage("plt.multi_site.counted") private var counted: String = "unknown"
    @AppStorage("plt.multi_site.rate") private var rateText: String = ""

    var body: some View {
        PLTScreen(title: "Entre deux sites") {
            FactsReader { facts in
                content(facts)
            }
            options
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let month: DateInterval = FactPeriods.month(Date(), calendar: Calendar.current)
        let trips: [ContratWork.Transfer] = ContratWork.transfers(facts: facts, in: month, maxGapMinutes: 120, calendar: Calendar.current)
        if trips.isEmpty {
            PLTEmptyState(symbol: "arrow.left.arrow.right", title: "Aucun trajet entre sites ce mois-ci",
                          message: "Un trajet apparaît quand tu quittes un lieu de taf et arrives à un autre le même jour, en moins de 2 h.")
        } else {
            let km: Double = trips.reduce(0) { $0 + $1.kilometers }
            let total: Int = trips.reduce(0) { $0 + $1.minutes }
            StatTile(label: "Ce mois-ci", value: "\(trips.count) trajet(s), \(Formatting.duration(minutes: total))",
                     note: note(km), tone: .work)
            PLTListGroup {
                ForEach(trips) { t in
                    PLTRow(symbol: "arrow.right", tone: .work,
                           title: "\(facts.place(t.fromPlace)?.name ?? "?") vers \(facts.place(t.toPlace)?.name ?? "?")",
                           subtitle: Formatting.dayTitle(t.day, calendar: Calendar.current),
                           value: Formatting.duration(minutes: t.minutes))
                }
            }
        }
    }

    private func note(_ km: Double) -> String {
        var text: String = "Environ \(String(format: "%.1f", km)) km à vol d'oiseau"
        if let rate = Double(rateText.replacingOccurrences(of: ",", with: ".")), rate > 0 {
            text += ", soit \(settings.formatMoney(km * rate)) à ton tarif"
        }
        return text + "."
    }

    private var options: some View {
        PLTCard {
            Text("Compté comme temps de travail ?").font(.subheadline)
            Picker("Compté comme temps de travail", selection: $counted) {
                Text("Oui").tag("yes")
                Text("Non").tag("no")
                Text("À renseigner").tag("unknown")
            }
            .pickerStyle(.segmented)
            CTNote(text: "La règle dépend de ta situation : demande à ton employeur et vérifie avec ton contrat. Ce choix est un mémo, il ne change pas tes totaux.")
            TextField("Indemnité au km (facultatif)", text: $rateText).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
        }
    }
}
