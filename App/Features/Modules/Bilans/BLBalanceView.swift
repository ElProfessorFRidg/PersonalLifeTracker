import SwiftUI
import Charts

struct BLBalanceView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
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
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
    }

    private var options: some View {
        PLTCard {
            PLTStepperRow("Coucher", valueText: "\(sleepFrom) h", value: $sleepFrom, in: 0...23)
            PLTStepperRow("Lever", valueText: "\(sleepTo) h", value: $sleepTo, in: 0...23)
        }
    }

    private func days(_ facts: AppFacts, offset: Int) -> [BilansStats.DayBalance] {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current, offset: offset)
        let sleep: Int = BilansStats.sleepMinutes(fromHour: sleepFrom, toHour: sleepTo)
        return BilansStats.balance(facts: facts, week: week, sleep: sleep, now: Date(), calendar: Calendar.current)
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let current: [BilansStats.DayBalance] = days(facts, offset: offset)
        let free: Int = current.reduce(0) { $0 + $1.free }
        FonctionPage(title: "Équilibre de la semaine", hero: {
            ReponseHero(label: current.isEmpty ? "Temps libre estimé" : "Temps libre estimé, \(DonneesText.plural(current.count, "jour", "jours"))",
                        value: current.isEmpty ? "Aucun jour terminé" : "≈ " + Formatting.duration(minutes: free),
                        note: current.isEmpty ? nil : difference(facts, free: free, count: current.count))
            Picker("Semaine", selection: $offset) {
                Text("Cette semaine").tag(0)
                Text("La dernière").tag(-1)
            }
            .pickerStyle(.segmented)
        }, content: {
            if !current.isEmpty {
                chart(current)
            } else if offset == 0 {
                Button("Voir la semaine dernière") { offset = -1 }
                    .buttonStyle(.pltSecondary)
            }
        }, settings: {
            options
        })
    }

    private func difference(_ facts: AppFacts, free: Int, count: Int) -> String? {
        let before: Int = days(facts, offset: offset - 1).prefix(count).reduce(0) { $0 + $1.free }
        let diff: Int = free - before
        if diff == 0 { return nil }
        return "\(Formatting.duration(minutes: abs(diff))) \(diff > 0 ? "de plus" : "de moins") que la semaine d'avant"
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
        let colors: [Color] = [palette.chartWork, palette.chartStudy, palette.chartErrand, palette.textTertiary, palette.fill]
        return PLTCard {
            Chart(bars(list)) { bar in
                BarMark(x: .value("Jour", bar.day), y: .value("Heures", bar.hours), width: .fixed(22))
                    .foregroundStyle(by: .value("Type", bar.kind))
                    .cornerRadius(6)
            }
            .chartXScale(domain: names)
            .chartYScale(domain: 0...24)
            .chartForegroundStyleScale(domain: kinds, range: colors)
            .chartXAxis {
                AxisMarks { value in
                    // « Lun » ne tient pas sous sa barre en très grand texte.
                    AxisValueLabel { Text(String((value.as(String.self) ?? "").prefix(typeSize.isAccessibilitySize ? 1 : 3))) }
                }
            }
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
