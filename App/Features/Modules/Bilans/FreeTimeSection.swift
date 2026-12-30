import SwiftUI
import Charts

/// Ce que la semaine affichée laisse de temps libre, jours finis seulement.
struct FreeTimeSection: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.palette) private var palette
    @AppStorage("plt.weekly_balance.sleepFrom") private var sleepFrom: Int = 23
    @AppStorage("plt.weekly_balance.sleepTo") private var sleepTo: Int = 7
    @State private var showsOptions: Bool = false
    /// Jour touché sur le graphique, nil sinon.
    @State private var touched: String? = nil
    let facts: AppFacts
    /// 0 : cette semaine.
    let offset: Int

    private struct Bar: Identifiable {
        let id: String
        let day: String
        let kind: String
        let hours: Double
    }

    var body: some View {
        let current: [BilansStats.DayBalance] = days(facts, offset: offset)
        if !current.isEmpty {
            let free: Int = current.reduce(0) { $0 + $1.free }
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Temps libre", actionTitle: "Sommeil", action: { showsOptions = true })
                chart(current, free: free, gap: difference(facts, offset: offset, free: free, count: current.count))
            }
            .sheet(isPresented: $showsOptions) {
                ToolSheet("Sommeil") {
                    PLTCard {
                        PLTStepperRow("Coucher", valueText: "\(sleepFrom) h", value: $sleepFrom, in: 0...23, wraps: true)
                        PLTStepperRow("Lever", valueText: "\(sleepTo) h", value: $sleepTo, in: 0...23, wraps: true)
                    }
                }
            }
        }
    }

    private func days(_ facts: AppFacts, offset: Int) -> [BilansStats.DayBalance] {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current, offset: offset)
        let sleep: Int = BilansStats.sleepMinutes(fromHour: sleepFrom, toHour: sleepTo)
        return BilansStats.balance(facts: facts, week: week, sleep: sleep, now: Date(), calendar: Calendar.current)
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

    private func chart(_ list: [BilansStats.DayBalance], free: Int, gap: String?) -> some View {
        let names: [String] = (1...7).map { dayName($0) }
        let kinds: [String] = ["Taf", "Cours", "Courses", "Trajets", "Libre"]
        let colors: [Color] = [palette.chartWork, palette.chartStudy, palette.chartErrand, palette.textTertiary, palette.fill]
        let shown: BilansStats.DayBalance? = list.first(where: { name(of: $0) == touched })
        return PLTCard {
            GrandChiffre("≈ " + Formatting.duration(minutes: free), size: 34)
            if let gap = gap { Text(gap).font(.subheadline).foregroundStyle(palette.textSecondary) }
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
