import SwiftUI
import Charts

struct BLBalanceView: View {
    @AppStorage("plt.weekly_balance.sleepFrom") private var sleepFrom: Int = 23
    @AppStorage("plt.weekly_balance.sleepTo") private var sleepTo: Int = 7
    @State private var offset: Int = 0

    private struct Bar: Identifiable {
        let id: String
        let day: String
        let kind: String
        let hours: Double
    }

    var body: some View {
        PLTScreen(title: "Équilibre de la semaine") {
            Picker("Semaine", selection: $offset) {
                Text("Cette semaine").tag(0)
                Text("La dernière").tag(-1)
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    content(facts)
                }
            }
            PLTCard {
                Stepper("Sommeil à partir de \(sleepFrom) h", value: $sleepFrom, in: 0...23)
                Stepper("Jusqu'à \(sleepTo) h", value: $sleepTo, in: 0...23)
                CTNote(text: "Le temps libre est une estimation : 24 h moins ta plage de sommeil et tes activités notées. L'app ne suit pas ton sommeil ni ta santé.")
            }
        }
    }

    private func days(_ facts: AppFacts, offset: Int) -> [BilansStats.DayBalance] {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current, offset: offset)
        let sleep: Int = BilansStats.sleepMinutes(fromHour: sleepFrom, toHour: sleepTo)
        return BilansStats.balance(facts: facts, week: week, sleep: sleep, now: Date(), calendar: Calendar.current)
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let current: [BilansStats.DayBalance] = days(facts, offset: offset)
        if current.isEmpty {
            CTNote(text: "La semaine commence : je compte les jours une fois terminés.")
        } else {
            let free: Int = current.reduce(0) { $0 + $1.free }
            let before: Int = days(facts, offset: offset - 1).prefix(current.count).reduce(0) { $0 + $1.free }
            let diff: Int = free - before
            StatTile(label: "Temps libre estimé, \(current.count) jour(s)", value: Formatting.duration(minutes: free),
                     note: "\(Formatting.duration(minutes: abs(diff))) \(diff >= 0 ? "de plus" : "de moins") qu'à la même période la semaine d'avant")
            chart(current)
        }
    }

    private func chart(_ list: [BilansStats.DayBalance]) -> some View {
        var bars: [Bar] = []
        for d in list {
            let name: String = String(BilansStats.weekdayNames[BilansStats.weekdayIndex(d.day, calendar: Calendar.current) - 1].prefix(3))
            let values: [(String, Int)] = [("Taf", d.work), ("Cours", d.study), ("Trajets", d.travel), ("Libre", d.free)]
            for (kind, minutes) in values {
                bars.append(Bar(id: "\(name)-\(kind)", day: name, kind: kind, hours: Double(minutes) / 60))
            }
        }
        return Chart(bars) { bar in
            BarMark(x: .value("Jour", bar.day), y: .value("Heures", bar.hours))
                .foregroundStyle(by: .value("Type", bar.kind))
        }
        .frame(height: 220)
    }
}
