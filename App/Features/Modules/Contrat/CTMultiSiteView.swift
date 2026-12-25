import SwiftUI

struct CTMultiSiteView: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @AppStorage("plt.multi_site.counted") private var counted: String = "unknown"
    @AppStorage("plt.multi_site.rate") private var rateText: String = ""

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let month: DateInterval = FactPeriods.month(Date(), calendar: Calendar.current)
        let trips: [ContratWork.Transfer] = ContratWork.transfers(facts: facts, in: month, maxGapMinutes: 120, calendar: Calendar.current)
        let km: Double = trips.reduce(0) { $0 + $1.kilometers }
        let total: Int = trips.reduce(0) { $0 + $1.minutes }
        FonctionPage(title: "Entre deux sites", hero: {
            ReponseHero(label: "Trajets ce mois-ci", value: trips.isEmpty ? "Aucun trajet" : Formatting.duration(minutes: total),
                        note: trips.isEmpty ? nil : DonneesText.plural(trips.count, "trajet", "trajets") + ", " + note(km, minutes: total))
        }, content: {
            roads(trips, facts: facts)
            list(trips, facts: facts)
            if facts.places.filter({ $0.type == .taf }).count < 2 {
                NavigationLink("Ajouter mes deux lieux de taf") { LieuxView() }
                    .buttonStyle(.pltPrimary)
            }
        }, settings: {
            options
        })
    }

    /// Une route par paire de lieux, dans les deux sens confondus. Les trois plus prises.
    @ViewBuilder
    private func roads(_ trips: [ContratWork.Transfer], facts: AppFacts) -> some View {
        ForEach(ContratWork.roads(trips).prefix(3)) { (road: ContratWork.Road) in
            PLTCard {
                TripRoad(mode: .car, km: road.kilometers, minutes: road.averageMinutes, start: "briefcase.fill")
                HStack(alignment: .firstTextBaseline) {
                    Text(facts.place(road.from)?.name ?? "?").lineLimit(2)
                    Spacer(minLength: Theme.Spacing.s)
                    Text(DonneesText.plural(road.count, "fois", "fois")).font(.footnote.monospacedDigit()).foregroundStyle(palette.textSecondary)
                    Spacer(minLength: Theme.Spacing.s)
                    Text(facts.place(road.to)?.name ?? "?").lineLimit(2).multilineTextAlignment(.trailing)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    @ViewBuilder
    private func list(_ trips: [ContratWork.Transfer], facts: AppFacts) -> some View {
        if !trips.isEmpty {
            PLTListGroup {
                ForEach(trips) { t in
                    PLTRow(title: "\(facts.place(t.fromPlace)?.name ?? "?") vers \(facts.place(t.toPlace)?.name ?? "?")",
                           subtitle: DonneesText.capitalized(DonneesText.dayTitle(t.day, calendar: Calendar.current)),
                           value: Formatting.duration(minutes: t.minutes), showsSeparator: t.id != trips.last?.id)
                }
            }
        }
    }

    private func note(_ km: Double, minutes: Int) -> String {
        var text: String = "environ \(String(format: "%.1f", km).replacingOccurrences(of: ".", with: ",")) km à vol d'oiseau"
        if let rate = PayCalculator.parseAmount(rateText).map({ PayMath.double($0) }), rate > 0 {
            text += ", soit \(settings.formatMoney(km * rate)) à ton tarif"
        }
        if counted == "yes" { text += ", \(Formatting.duration(minutes: minutes)) à ajouter à tes heures" }
        return text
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
