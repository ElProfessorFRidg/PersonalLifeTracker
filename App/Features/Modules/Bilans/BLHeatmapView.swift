import SwiftUI

struct BLHeatmapView: View {
    @Environment(\.palette) private var palette
    @State private var range: Int = 0
    @State private var mode: Int = 0
    @State private var selected: Date? = nil

    private let cell: CGFloat = 14
    private let gap: CGFloat = 3

    var body: some View {
        PLTScreen(title: "Carte de chaleur") {
            Picker("Période", selection: $range) {
                Text("Année").tag(0)
                Text("Scolaire").tag(1)
                Text("12 mois").tag(2)
            }
            .pickerStyle(.segmented)
            Picker("Activité", selection: $mode) {
                Text("Les deux").tag(0)
                Text("Taf").tag(1)
                Text("Cours").tag(2)
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                content(facts)
            }
        }
    }

    private var interval: DateInterval {
        let calendar: Calendar = Calendar.current
        let now: Date = Date()
        if range == 0 { return FactPeriods.year(now, calendar: calendar) }
        let end: Date = FactPeriods.day(now, calendar: calendar).end
        if range == 2 {
            return DateInterval(start: calendar.date(byAdding: .year, value: -1, to: end) ?? now, end: end)
        }
        let year: Int = calendar.component(.year, from: now)
        let startYear: Int = calendar.component(.month, from: now) >= 9 ? year : year - 1
        let start: Date = calendar.date(from: DateComponents(year: startYear, month: 9, day: 1)) ?? now
        let stop: Date = calendar.date(byAdding: .year, value: 1, to: start) ?? end
        return DateInterval(start: start, end: stop)
    }

    private func minutes(_ c: BLCell) -> Int {
        if mode == 1 { return c.work }
        if mode == 2 { return c.study }
        return c.work + c.study
    }

    private func color(_ c: BLCell) -> Color {
        if mode == 1 { return palette.work }
        if mode == 2 { return palette.study }
        return c.work >= c.study ? palette.work : palette.study
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let cells: [Date: BLCell] = BilansStats.cells(facts: facts, in: interval, now: Date(), calendar: Calendar.current)
        let days: [Date] = FactPeriods.days(in: interval, calendar: Calendar.current)
        let leading: Int = BilansStats.weekdayIndex(interval.start, calendar: Calendar.current) - 1
        if cells.isEmpty {
            CTNote(text: "Aucune session sur cette période : la grille reste vide.")
        }
        ScrollView(.horizontal) {
            grid(days: days, leading: leading, cells: cells, leaves: facts.leaves)
        }
        legend
        if let day = selected {
            detail(day, facts: facts)
        } else {
            CTNote(text: "Touche une case pour le détail du jour.")
        }
    }

    private func grid(days: [Date], leading: Int, cells: [Date: BLCell], leaves: [LeaveFact]) -> some View {
        let step: CGFloat = cell + gap
        let columns: Int = (leading + days.count + 6) / 7
        return Canvas { context, _ in
            for (i, day) in days.enumerated() {
                let slot: Int = leading + i
                let rect: CGRect = CGRect(x: CGFloat(slot / 7) * step, y: CGFloat(slot % 7) * step, width: cell, height: cell)
                let path: Path = Path(roundedRect: rect, cornerRadius: 3)
                let value: BLCell = cells[day] ?? BLCell()
                let level: Int = BilansStats.level(minutes: minutes(value))
                context.fill(path, with: .color(level == 0 ? palette.fill : color(value).opacity(0.25 * Double(level))))
                if value.doubt && level > 0 {
                    var hatch: Path = Path()
                    hatch.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                    hatch.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                    context.stroke(hatch, with: .color(palette.textPrimary), lineWidth: 1)
                }
                if leaves.contains(where: { $0.startDay <= day && $0.endDay >= day }) {
                    context.stroke(path, with: .color(palette.textSecondary), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                }
                if selected == day {
                    context.stroke(path, with: .color(palette.textPrimary), lineWidth: 2)
                }
            }
        }
        .frame(width: CGFloat(columns) * step, height: 7 * step)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { value in
            let index: Int = Int(value.location.x / step) * 7 + Int(value.location.y / step) - leading
            if index >= 0 && index < days.count { selected = days[index] }
        })
        .accessibilityLabel(summary(cells))
    }

    private func summary(_ cells: [Date: BLCell]) -> String {
        let total: Int = cells.values.reduce(0) { $0 + minutes($1) }
        let count: Int = cells.values.filter { minutes($0) > 0 }.count
        return "\(count) jours avec de l'activité, \(Formatting.duration(minutes: total)) au total."
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Text("0 h").font(.caption)
                ForEach(1...4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3).fill(palette.work.opacity(0.25 * Double(level))).frame(width: cell, height: cell)
                }
                Text("8 h et plus").font(.caption)
            }
            CTNote(text: "Couleur taf ou cours selon le plus long. Trait : à confirmer. Pointillés : congé.")
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ day: Date, facts: AppFacts) -> some View {
        let list: [SessionFact] = facts.sessions(in: FactPeriods.day(day, calendar: Calendar.current), now: Date())
        return PLTCard {
            Text(Formatting.dayTitle(day, calendar: Calendar.current)).font(.headline)
            if list.isEmpty { CTNote(text: "Rien ce jour-là.") }
            ForEach(list) { s in
                Text("\(s.activity.title) \(Formatting.clock(s.start, calendar: Calendar.current)), \(Formatting.duration(minutes: s.countedMinutes(base: facts.base, now: Date(), calendar: Calendar.current)))")
            }
        }
    }
}
