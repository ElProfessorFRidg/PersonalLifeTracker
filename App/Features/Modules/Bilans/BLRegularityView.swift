import SwiftUI
import Charts

struct BLRegularityView: View {
    @Environment(\.palette) private var palette
    @State private var weeks: Int = 4
    @State private var activity: ActivityType = .work

    var body: some View {
        PLTScreen(title: "Régularité") {
            Picker("Activité", selection: $activity) {
                Text("Taf").tag(ActivityType.work)
                Text("Cours").tag(ActivityType.education)
            }
            .pickerStyle(.segmented)
            Picker("Tendance", selection: $weeks) {
                Text("4 semaines").tag(4)
                Text("12 semaines").tag(12)
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                content(facts)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let r: BLRegularity = BilansStats.regularity(facts: facts, activity: activity, weeks: weeks, now: Date(), calendar: Calendar.current)
        if r.sample < BilansStats.minimumSample {
            CTEmpty(symbol: "chart.bar", title: "\(r.sample) sur \(BilansStats.minimumSample) sessions confirmées nécessaires")
        } else {
            StatTile(label: "Arrivée par rapport au prévu", value: arrivalText(r),
                     note: "Médiane sur \(DonneesText.plural(r.plannedSample, "créneau", "créneaux"))", tone: activity.tone)
            StatTile(label: "Session moyenne", value: Formatting.duration(minutes: r.meanDurationMinutes),
                     note: "\(String(format: "%.1f", r.daysPerWeek).replacingOccurrences(of: ".", with: ",")) jours par semaine, sur \(r.sample) sessions", tone: activity.tone)
            chart(r)
            PLTListGroup {
                ForEach(r.weekdays) { row in
                    PLTRow(title: BilansStats.weekdayNames[row.id - 1].capitalized,
                           subtitle: "\(DonneesText.plural(row.count, "session", "sessions")), \(Formatting.duration(minutes: row.meanDuration))",
                           value: "\(Formatting.clock(minutesFromMidnight: row.meanArrival)) à \(Formatting.clock(minutesFromMidnight: row.meanDeparture))",
                           showsSeparator: row.id != r.weekdays.last?.id)
                }
            }
        }
    }

    private func arrivalText(_ r: BLRegularity) -> String {
        guard let delta = r.medianArrivalDelta else { return "Pas assez de créneaux" }
        if delta == 0 { return "Pile à l'heure" }
        return delta < 0 ? "\(-delta) min avant" : "\(delta) min après"
    }

    private func chart(_ r: BLRegularity) -> some View {
        let names: [String] = BilansStats.weekdayNames.map { String($0.prefix(3)).capitalized }
        return Chart(r.weekdays) { row in
            BarMark(x: .value("Jour", names[row.id - 1]),
                    y: .value("Heures", Double(row.meanDuration) / 60), width: .fixed(22))
                .foregroundStyle(activity.tone.color(palette))
        }
        .chartXScale(domain: names)
        .frame(height: 160)
        .accessibilityLabel("Durée moyenne par jour de la semaine")
    }
}
