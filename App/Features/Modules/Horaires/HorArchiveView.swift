import SwiftUI

struct HorArchiveView: View {
    @Environment(\.palette) private var palette
    @State private var monthOffset: Int = 0
    @State private var picked: [Date] = []

    var body: some View {
        PLTScreen(title: "Historique des plannings") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    private func mondays(_ month: DateInterval) -> [Date] {
        let calendar: Calendar = Calendar.current
        var monday: Date = PlanningRules.weekStart(for: month.start, calendar: calendar)
        var result: [Date] = []
        while monday < month.end && result.count < 7 {
            result.append(monday)
            monday = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
        }
        return result
    }

    private func done(_ monday: Date, facts: AppFacts) -> Int {
        let calendar: Calendar = Calendar.current
        return facts.minutes(in: FactPeriods.week(monday, calendar: calendar), activity: .work, now: Date(), calendar: calendar)
    }

    private func planned(_ monday: Date, facts: AppFacts) -> Int {
        return HorLoadRules.load(shifts: facts.shifts.filter { $0.activity == .work }, monday: monday, calendar: Calendar.current).total
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let month: DateInterval = FactPeriods.month(Date(), calendar: Calendar.current, offset: monthOffset)
        HStack {
            Button("Mois d'avant") { monthOffset -= 1 }
            Spacer()
            Button("Mois d'après") { monthOffset += 1 }.disabled(monthOffset >= 0)
        }
        .frame(minHeight: 44)
        PLTSectionHeader(title: monthTitle(month.start))
        PLTListGroup {
            ForEach(mondays(month), id: \.self) { monday in
                PLTRow(symbol: picked.contains(monday) ? "checkmark.circle.fill" : "calendar",
                       title: PlanningRules.weekTitle(weekStart: monday, calendar: Calendar.current),
                       subtitle: "Prévu \(Formatting.duration(minutes: planned(monday, facts: facts))), fait \(Formatting.duration(minutes: done(monday, facts: facts)))",
                       action: { toggle(monday) })
            }
        }
        Text("Touche deux semaines pour les comparer.")
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
        ForEach(picked, id: \.self) { monday in
            detail(monday, facts: facts)
        }
    }

    private func detail(_ monday: Date, facts: AppFacts) -> some View {
        let shifts: [ShiftFact] = facts.shifts(in: FactPeriods.week(monday, calendar: Calendar.current))
        return PLTCard {
            Text(PlanningRules.weekTitle(weekStart: monday, calendar: Calendar.current)).font(.headline)
            if shifts.isEmpty { Text("Aucun créneau prévu.").font(.subheadline) }
            ForEach(shifts) { s in
                Text("\(HorText.day(s.start)) : \(HorText.span(s.start, s.end)) (\(s.activity.title))")
                    .font(.subheadline)
            }
            ShareLink(item: export(monday, shifts: shifts, facts: facts)) {
                Label("Partager le résumé", systemImage: "square.and.arrow.up").frame(minHeight: 44)
            }
        }
    }

    private func export(_ monday: Date, shifts: [ShiftFact], facts: AppFacts) -> String {
        var lines: [String] = [PlanningRules.weekTitle(weekStart: monday, calendar: Calendar.current)]
        lines += shifts.map { "\(HorText.day($0.start)) : \(HorText.span($0.start, $0.end)) (\($0.activity.title))" }
        lines.append("Taf fait : \(Formatting.duration(minutes: done(monday, facts: facts)))")
        return lines.joined(separator: "\n")
    }

    private func toggle(_ monday: Date) {
        if let i = picked.firstIndex(of: monday) {
            picked.remove(at: i)
        } else {
            picked = Array((picked + [monday]).suffix(2))
        }
    }

    private func monthTitle(_ date: Date) -> String {
        return date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR")))
    }
}
