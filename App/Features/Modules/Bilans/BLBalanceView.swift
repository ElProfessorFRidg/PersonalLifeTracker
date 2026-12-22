import SwiftUI
import Charts

struct BLBalanceView: View {
    @Environment(\.palette) private var palette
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
                PLTStepperRow("Coucher", valueText: "\(sleepFrom) h", value: $sleepFrom, in: 0...23)
                PLTStepperRow("Lever", valueText: "\(sleepTo) h", value: $sleepTo, in: 0...23)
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
            CTEmpty(symbol: "chart.bar", title: "Aucun jour terminé cette semaine")
        } else {
            let free: Int = current.reduce(0) { $0 + $1.free }
            let before: Int = days(facts, offset: offset - 1).prefix(current.count).reduce(0) { $0 + $1.free }
            let diff: Int = free - before
            let way: String = diff >= 0 ? "de plus" : "de moins"
            StatTile(label: "Temps libre estimé, \(DonneesText.plural(current.count, "jour", "jours"))", value: Formatting.duration(minutes: free),
                     note: diff == 0 ? nil : "\(Formatting.duration(minutes: abs(diff))) \(way) que la semaine d'avant")
            chart(current)
        }
    }

    private func dayName(_ index: Int) -> String {
        return String(BilansStats.weekdayNames[index - 1].prefix(3)).capitalized
    }

    private func bars(_ list: [BilansStats.DayBalance]) -> [Bar] {
        var result: [Bar] = []
        for d in list {
            let name: String = dayName(BilansStats.weekdayIndex(d.day, calendar: Calendar.current))
            let values: [(String, Int)] = [("Taf", d.work), ("Cours", d.study), ("Courses", d.shopping), ("Trajets", d.travel), ("Libre", d.free)]
            for (kind, minutes) in values {
                result.append(Bar(id: "\(name)-\(kind)", day: name, kind: kind, hours: Double(minutes) / 60))
            }
        }
        return result
    }

    private func chart(_ list: [BilansStats.DayBalance]) -> some View {
        let names: [String] = (1...7).map { dayName($0) }
        let kinds: [String] = ["Taf", "Cours", "Courses", "Trajets", "Libre"]
        let colors: [Color] = [palette.work, palette.study, palette.errand, palette.textTertiary, palette.separator]
        return PLTCard {
            Chart(bars(list)) { bar in
                BarMark(x: .value("Jour", bar.day), y: .value("Heures", bar.hours), width: .fixed(22))
                    .foregroundStyle(by: .value("Type", bar.kind))
            }
            .chartXScale(domain: names)
            .chartYScale(domain: 0...24)
            .chartForegroundStyleScale(domain: kinds, range: colors)
            .chartYAxis {
                AxisMarks(values: [0, 6, 12, 18, 24]) { value in
                    AxisGridLine()
                    AxisValueLabel { Text("\(value.as(Int.self) ?? 0) h") }
                }
            }
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 220)
        }
    }
}
