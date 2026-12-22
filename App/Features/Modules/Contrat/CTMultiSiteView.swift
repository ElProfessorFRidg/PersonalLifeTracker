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
            CTEmpty(symbol: "arrow.left.arrow.right", title: "Aucun trajet entre sites ce mois-ci")
        } else {
            let km: Double = trips.reduce(0) { $0 + $1.kilometers }
            let total: Int = trips.reduce(0) { $0 + $1.minutes }
            StatTile(label: "Ce mois-ci", value: "\(DonneesText.plural(trips.count, "trajet", "trajets")), \(Formatting.duration(minutes: total))",
                     note: note(km, minutes: total), tone: .work)
            PLTListGroup {
                ForEach(trips) { t in
                    PLTRow(title: "\(facts.place(t.fromPlace)?.name ?? "?") vers \(facts.place(t.toPlace)?.name ?? "?")",
                           subtitle: Formatting.dayTitle(t.day, calendar: Calendar.current),
                           value: Formatting.duration(minutes: t.minutes), showsSeparator: t.id != trips.last?.id)
                }
            }
        }
    }

    private func note(_ km: Double, minutes: Int) -> String {
        var text: String = "Environ \(String(format: "%.1f", km).replacingOccurrences(of: ".", with: ",")) km à vol d'oiseau"
        if let rate = Double(rateText.replacingOccurrences(of: ",", with: ".")), rate > 0 {
            text += ", soit \(settings.formatMoney(km * rate)) à ton tarif"
        }
        if counted == "yes" { text += ", \(Formatting.duration(minutes: minutes)) à ajouter à tes heures" }
        return text + "."
    }

    private var options: some View {
        PLTCard {
            Text("Compté comme temps de travail ?").font(.headline)
            Picker("Compté comme temps de travail", selection: $counted) {
                Text("Oui").tag("yes")
                Text("Non").tag("no")
                Text("À renseigner").tag("unknown")
            }
            .pickerStyle(.segmented)
            CTNote(text: "Tes totaux ne changent pas.")
            ArgentField(label: "Indemnité au km", text: $rateText)
        }
    }
}
