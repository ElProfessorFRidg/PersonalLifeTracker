import SwiftUI
import Charts

struct BLRegularityView: View {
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
            PLTEmptyState(symbol: "chart.bar", title: "Pas assez de données",
                          message: "\(r.sample) session(s) confirmée(s) sur la période, il en faut \(BilansStats.minimumSample).")
        } else {
            StatTile(label: "Arrivée par rapport au prévu", value: arrivalText(r),
                     note: "Médiane sur \(r.plannedSample) session(s) avec un créneau", tone: activity.tone)
            StatTile(label: "Session moyenne", value: Formatting.duration(minutes: r.meanDurationMinutes),
                     note: "\(String(format: "%.1f", r.daysPerWeek)) jours par semaine, sur \(r.sample) sessions", tone: activity.tone)
            chart(r)
            PLTListGroup {
                ForEach(r.weekdays) { row in
                    PLTRow(title: BilansStats.weekdayNames[row.id - 1].capitalized,
                           subtitle: "\(row.count) session(s), \(Formatting.duration(minutes: row.meanDuration))",
                           value: "\(Formatting.clock(minutesFromMidnight: row.meanArrival)) à \(Formatting.clock(minutesFromMidnight: row.meanDeparture))")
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
        Chart(r.weekdays) { row in
            BarMark(x: .value("Jour", String(BilansStats.weekdayNames[row.id - 1].prefix(3))),
                    y: .value("Heures", Double(row.meanDuration) / 60))
        }
        .frame(height: 160)
        .accessibilityLabel("Durée moyenne par jour de la semaine")
    }
}
