import SwiftUI

/// Semaines d'un mois : prévu et fait. Deux semaines choisies se comparent.
struct HorArchiveView: View {
    @Environment(\.palette) private var palette
    /// Nil : le dernier mois rempli.
    @State private var chosenOffset: Int? = nil
    @State private var picked: [Date] = []

    /// `week` : la première des deux semaines, choisie dans le Planning.
    init(week: Date? = nil) {
        guard let week = week else { return }
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.weekStart(for: week, calendar: calendar)
        _picked = State(initialValue: [monday])
        _chosenOffset = State(initialValue: calendar.dateComponents([.month], from: FactPeriods.month(Date(), calendar: calendar).start,
                                                                    to: FactPeriods.month(monday, calendar: calendar).start).month)
    }

    var body: some View {
        FactsReader { facts in
            content(facts.confirmedOnly)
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

    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        // La semaine en cours se lit dans Planning : ici, ce qui est derrière toi.
        let current: Date = PlanningRules.weekStart(for: Date(), calendar: calendar)
        let last: Int? = HorArchiveRules.lastMonth(facts: facts, before: current, now: Date(), calendar: calendar)
        let monthOffset: Int = chosenOffset ?? last ?? 0
        let month: DateInterval = FactPeriods.month(Date(), calendar: calendar, offset: monthOffset)
        let weeks: [Date] = mondays(month).filter { $0 < current && !isEmpty($0, facts: facts) }
        let total: Int = facts.minutes(in: month, activity: .work, now: Date(), calendar: calendar)
        return PLTHeroScreen(title: "Comparer deux semaines") {
            DOPeriodNav(title: DonneesText.capitalized(monthTitle(month.start)), previousLabel: "Mois précédent", nextLabel: "Mois suivant",
                        canGoForward: monthOffset < 0, move: { (step: Int) in
                chosenOffset = monthOffset + step
                picked = []
            })
            if weeks.isEmpty {
                ToolHeadline(last == nil ? "Rien derrière toi" : "Rien ce mois-ci")
            } else {
                PLTHeroFigure(Formatting.duration(minutes: total), suffix: "de taf fait")
            }
        } content: {
            if let last = last {
                // Un mois vide mène au dernier qui ne l'est pas.
                if weeks.isEmpty, last != monthOffset {
                    Button(DonneesText.capitalized(monthTitle(FactPeriods.month(Date(), calendar: calendar, offset: last).start))) { withAnimation(.snappy) { chosenOffset = last } }.buttonStyle(.pltSecondary)
                }
            } else {
                HorImportButton()
            }
            if !weeks.isEmpty { weekList(weeks, facts: facts) }
            if picked.count == 2 { comparison(facts) }
            ForEach(picked, id: \.self) { monday in
                detail(monday, facts: facts)
            }
        }
    }

    private func weekList(_ weeks: [Date], facts: AppFacts) -> some View {
        let drawn: [Date: (planned: [Int], done: [Int])] = Dictionary(uniqueKeysWithValues: weeks.map { ($0, days($0, facts: facts)) })
        let top: Int = drawn.values.flatMap { $0.planned + $0.done }.max() ?? 1
        return PLTListGroup {
            ForEach(weeks, id: \.self) { (monday: Date) in
                Button { withAnimation(.snappy) { toggle(monday) } } label: {
                    weekRow(monday, week: drawn[monday] ?? ([], []), top: top, facts: facts)
                }
                .buttonStyle(.pltTap)
                .accessibilityAddTraits(picked.contains(monday) ? [.isSelected] : [])
                if monday != weeks.last { Divider().padding(.leading, Theme.Spacing.m) }
            }
        }
    }

    private func weekRow(_ monday: Date, week: (planned: [Int], done: [Int]), top: Int, facts: AppFacts) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(HorText.week(monday)).font(.body.weight(.semibold)).foregroundStyle(palette.textPrimary)
                Text(summary(monday, facts: facts)).font(.subheadline.monospacedDigit()).foregroundStyle(palette.textSecondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            WeekStrip(planned: week.planned, done: week.done, top: top)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, 12)
        .background(picked.contains(monday) ? palette.workSoft : Color.clear)
        .contentShape(Rectangle())
    }

    /// Prévu et fait, jour par jour.
    private func days(_ monday: Date, facts: AppFacts) -> (planned: [Int], done: [Int]) {
        let calendar: Calendar = Calendar.current
        let planned: [Int] = HorLoadRules.load(shifts: facts.shifts.filter { $0.activity == .work }, monday: monday, calendar: calendar).days
        let done: [Int] = PlanningRules.days(ofWeekStarting: monday, calendar: calendar).map {
            facts.minutes(in: FactPeriods.day($0, calendar: calendar), activity: .work, now: Date(), calendar: calendar)
        }
        return (planned, done)
    }

    private func isEmpty(_ monday: Date, facts: AppFacts) -> Bool {
        let week: DateInterval = FactPeriods.week(monday, calendar: Calendar.current)
        return facts.shifts(in: week).isEmpty && done(monday, facts: facts) == 0
    }

    private func summary(_ monday: Date, facts: AppFacts) -> String {
        let plannedMinutes: Int = planned(monday, facts: facts)
        let doneMinutes: Int = done(monday, facts: facts)
        var parts: [String] = []
        if plannedMinutes > 0 { parts.append("prévu \(Formatting.duration(minutes: plannedMinutes))") }
        if doneMinutes > 0 { parts.append("fait \(Formatting.duration(minutes: doneMinutes))") }
        if parts.isEmpty { return "Pas de taf" }
        return DonneesText.capitalized(parts.joined(separator: ", "))
    }

    private func comparison(_ facts: AppFacts) -> some View {
        let sorted: [Date] = picked.sorted()
        let gap: Int = done(sorted[1], facts: facts) - done(sorted[0], facts: facts)
        let sign: String = gap < 0 ? "- " : "+ "
        return PLTCard(raised: true) {
            Text("Taf fait, seconde semaine contre première").font(.subheadline)
            ToolFigure(gap == 0 ? "Pareil" : sign + Formatting.duration(minutes: abs(gap)))
        }
    }

    private func detail(_ monday: Date, facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let shifts: [ShiftFact] = facts.shifts(in: FactPeriods.week(monday, calendar: calendar))
        return PLTCard {
            Text(HorText.week(monday)).font(.headline)
            if shifts.isEmpty {
                Text("Aucun créneau prévu.").font(.subheadline)
            } else {
                HorMiniWeek(slots: shifts.map { HorPatternRules.slot(for: $0, calendar: calendar) })
            }
            ForEach(shifts) { s in
                Text("\(HorText.day(s.start)) : \(HorText.span(s.start, s.end)) (\(s.activity.title))")
                    .font(.subheadline.monospacedDigit())
            }
            ShareLink(item: export(monday, shifts: shifts, facts: facts)) {
                Label("Partager le résumé", systemImage: "square.and.arrow.up")
            }
        }
    }

    private func export(_ monday: Date, shifts: [ShiftFact], facts: AppFacts) -> String {
        var lines: [String] = [HorText.week(monday)]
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
