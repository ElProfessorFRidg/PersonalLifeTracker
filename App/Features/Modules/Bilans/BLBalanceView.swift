import SwiftUI
import Charts

struct BLBalanceView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.palette) private var palette
    @AppStorage("plt.weekly_balance.sleepFrom") private var sleepFrom: Int = 23
    @AppStorage("plt.weekly_balance.sleepTo") private var sleepTo: Int = 7
    /// Nil : cette semaine, ou la dernière tant que rien n'est fini.
    @State private var chosen: Int? = nil
    /// Jour touché sur le graphique, nil sinon.
    @State private var touched: String? = nil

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
            PLTStepperRow("Coucher", valueText: "\(sleepFrom) h", value: $sleepFrom, in: 0...23, wraps: true)
            PLTStepperRow("Lever", valueText: "\(sleepTo) h", value: $sleepTo, in: 0...23, wraps: true)
        }
    }

    private func days(_ facts: AppFacts, offset: Int) -> [BilansStats.DayBalance] {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current, offset: offset)
        let sleep: Int = BilansStats.sleepMinutes(fromHour: sleepFrom, toHour: sleepTo)
        return BilansStats.balance(facts: facts, week: week, sleep: sleep, now: Date(), calendar: Calendar.current)
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let offset: Int = chosen ?? (days(facts, offset: 0).isEmpty ? -1 : 0)
        let current: [BilansStats.DayBalance] = days(facts, offset: offset)
        let free: Int = current.reduce(0) { $0 + $1.free }
        FonctionPage(title: "Équilibre de la semaine", hero: {
            ReponseHero(label: current.isEmpty ? "Temps libre estimé" : "Temps libre estimé, \(DonneesText.plural(current.count, "jour", "jours"))",
                        value: current.isEmpty ? "Aucun jour terminé" : "≈ " + Formatting.duration(minutes: free),
                        note: current.isEmpty ? nil : difference(facts, offset: offset, free: free, count: current.count))
            Picker("Semaine", selection: Binding<Int>(get: { offset }, set: { chosen = $0 })) {
                Text("Cette semaine").tag(0)
                Text("La dernière").tag(-1)
            }
            .pickerStyle(.segmented)
        }, content: {
            if !current.isEmpty {
                chart(current)
            }
        }, settings: {
            options
        })
    }

    private func difference(_ facts: AppFacts, offset: Int, free: Int, count: Int) -> String? {
        let before: Int = days(facts, offset: offset - 1).prefix(count).reduce(0) { $0 + $1.free }
        let diff: Int = free - before
        if diff == 0 { return nil }
        return "\(Formatting.duration(minutes: abs(diff))) \(diff > 0 ? "de plus" : "de moins") que la semaine d'avant"
    }

    private func dayName(_ index: Int) -> String {
        return String(BilansStats.weekdayNames[index - 1].prefix(3)).capitalized
    }

    private func name(of day: BilansStats.DayBalance) -> String {
        return dayName(BilansStats.weekdayIndex(day.day, calendar: Calendar.current))
    }

    /// « Mardi : taf 3 h, cours 4 h, libre 9 h ».
    private func detail(_ d: BilansStats.DayBalance) -> String {
        let all: [(String, Int)] = [("taf", d.work), ("cours", d.study), ("courses", d.shopping), ("trajets", d.travel), ("libre", d.free)]
        let parts: [String] = all.filter { $0.1 > 0 }.map { "\($0.0) \(DonneesText.glued(Formatting.duration(minutes: $0.1)))" }
        return "\(BilansStats.weekdayNames[BilansStats.weekdayIndex(d.day, calendar: Calendar.current) - 1].capitalized) : \(parts.joined(separator: ", "))"
    }

    private func bars(_ list: [BilansStats.DayBalance]) -> [Bar] {
        var result: [Bar] = []
        for d in list {
            let name: String = self.name(of: d)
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
        let shown: BilansStats.DayBalance? = list.first(where: { name(of: $0) == touched })
        return PLTCard {
            // La place reste prise : le graphique ne bouge pas quand on le touche.
            Text(shown.map { detail($0) } ?? " ")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(shown == nil)
            Chart(bars(list)) { bar in
                BarMark(x: .value("Jour", bar.day), y: .value("Heures", bar.hours), width: .fixed(22))
                    .foregroundStyle(by: .value("Type", bar.kind))
                    .cornerRadius(6)
                    .opacity(shown == nil || bar.day == touched ? 1 : 0.35)
            }
            .chartXScale(domain: names)
            .chartXSelection(value: $touched)
            .sensoryFeedback(.selection, trigger: shown?.day) { (_: Date?, new: Date?) in new != nil }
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
