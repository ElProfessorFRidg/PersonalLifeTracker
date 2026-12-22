import SwiftUI

struct HorEndView: View {
    @Environment(\.palette) private var palette
    @AppStorage("plt.end_prediction.minimum") private var minimum: Int = HorEndRules.minimumSamples

    var body: some View {
        PLTScreen(title: "Fin probable") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let samples: [HorEndSample] = HorEndRules.samples(shifts: facts.shifts, sessions: facts.sessions, now: Date(), calendar: Calendar.current)
        let upcoming: [ShiftFact] = Array(facts.shifts.filter { $0.activity == .work && $0.end > Date() }.prefix(5))
        let counts: [Int] = upcoming.map { comparable($0, samples: samples).count }
        let best: Int = counts.max() ?? 0
        if upcoming.isEmpty {
            HorNoPlanningCard(message: "Aucun créneau à venir.")
        } else {
            if best < minimum { progress(best) }
            PLTListGroup {
                ForEach(upcoming) { shift in
                    row(shift, samples: samples, showsMissing: best >= minimum)
                }
            }
            if best >= minimum { DOMention(text: "Estimation d'après tes fins passées") }
        }
        PLTCard {
            PLTStepperRow("Créneaux comparables exigés", valueText: "\(minimum)", value: $minimum, in: 3...30)
        }
    }

    private func comparable(_ shift: ShiftFact, samples: [HorEndSample]) -> [HorEndSample] {
        return HorEndRules.comparable(samples, placeID: shift.placeID, plannedMinutes: shift.minutes)
    }

    private func progress(_ count: Int) -> some View {
        PLTCard {
            Text("Pas encore de prévision").font(.headline)
            ProgressView(value: Double(min(count, minimum)), total: Double(minimum))
                .accessibilityHidden(true)
            Text("\(count) sur \(minimum) créneaux comparables terminés")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func row(_ shift: ShiftFact, samples: [HorEndSample], showsMissing: Bool) -> some View {
        let calendar: Calendar = Calendar.current
        let close: [HorEndSample] = comparable(shift, samples: samples)
        let planned: String = "Prévu \(Formatting.clock(shift.end, calendar: calendar))"
        guard let p = HorEndRules.predict(close, minimum: minimum) else {
            let missing: String = showsMissing ? ", \(close.count) comparables sur \(minimum)" : ""
            return PLTRow(title: HorText.day(shift.start), subtitle: planned + missing)
        }
        let end: Date = shift.end.addingTimeInterval(Double(p.deltaMinutes) * 60)
        let trust: String = p.isStable ? "écarts réguliers" : "écarts très variables"
        return PLTRow(title: HorText.day(shift.start), subtitle: "\(planned), \(trust)",
                      value: "≈ \(Formatting.clock(end, calendar: calendar))")
    }
}

struct HorLoadView: View {
    @AppStorage("plt.load_forecast.maxHours") private var maxHours: Int = 0
    @State private var offset: Int = 1

    var body: some View {
        PLTScreen(title: "Charge de la semaine") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: offset, calendar: calendar)
        let load: HorWeekLoad = HorLoadRules.load(shifts: facts.shifts, monday: monday, calendar: calendar)
        let average: Int? = HorLoadRules.average(shifts: facts.shifts, before: monday, calendar: calendar)
        HorWeekPicker(offset: $offset)
        if load.total == 0 {
            HorNoPlanningCard(message: "Pas de planning cette semaine-là.")
        } else {
            summary(load, average: average)
            days(load, monday: monday)
        }
        PLTCard {
            PLTStepperRow("Alerte au-dessus de", valueText: maxHours == 0 ? "Ma moyenne" : "\(maxHours) h", value: $maxHours, in: 0...80)
        }
    }

    private func summary(_ load: HorWeekLoad, average: Int?) -> some View {
        let heavy: Bool = HorLoadRules.isHeavy(total: load.total, average: average, maximum: maxHours > 0 ? maxHours * 60 : nil)
        let base: String = average.map { "Taf et cours, moyenne \(Formatting.duration(minutes: $0))" } ?? "Taf et cours"
        return PLTCard {
            Text(heavy ? "Semaine chargée" : "Semaine dans tes habitudes").font(.headline)
            Text(Formatting.duration(minutes: load.total)).font(.largeTitle.weight(.bold).monospacedDigit())
            Text(base).font(.subheadline)
        }
    }

    private func days(_ load: HorWeekLoad, monday: Date) -> some View {
        let dates: [Date] = PlanningRules.days(ofWeekStarting: monday, calendar: Calendar.current)
        return PLTListGroup {
            ForEach(dates.indices, id: \.self) { i in
                PLTRow(title: HorText.day(dates[i]),
                       subtitle: load.days[i] >= 600 ? "Journée de 10 h ou plus" : (load.busiest == i ? "La plus remplie" : nil),
                       value: load.days[i] == 0 ? "Rien" : Formatting.duration(minutes: load.days[i]))
            }
        }
    }
}

struct HorLowView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage("plt.low_period_alert.weeks") private var count: Int = 6

    var body: some View {
        PLTScreen(title: "Périodes creuses") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let next: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: 1, calendar: calendar)
        let weeks: [HorLowWeek] = HorLowRules.weeks(facts: facts, blocks: HorStores.activeBlocks(modules.isActive("blocked_periods")),
                                                    from: next, count: count, calendar: calendar)
        if weeks.isEmpty {
            PLTCard {
                Text("Pas de contrat en cours avec des heures.").font(.subheadline)
                NavigationLink { EmploiView() } label: { Text("Renseigner mon emploi") }
                    .buttonStyle(.pltPrimary)
            }
        }
        if !weeks.isEmpty {
            PLTListGroup {
                ForEach(weeks) { week in
                    PLTRow(title: HorText.week(week.monday), subtitle: detail(week, facts: facts), value: shortfall(week))
                }
            }
            DOMention(text: "Estimation d'après ton planning saisi")
        }
        PLTCard {
            PLTStepperRow("Regarder sur", valueText: "\(count) semaines", value: $count, in: 4...8)
        }
    }

    private func shortfall(_ week: HorLowWeek) -> String? {
        if week.contractEnded || !week.hasPlanning || week.shortfallMinutes == 0 { return nil }
        return "- \(Formatting.duration(minutes: week.shortfallMinutes))"
    }

    private func detail(_ week: HorLowWeek, facts: AppFacts) -> String {
        var lines: [String] = [status(week)]
        if week.leaveDays > 0 { lines.append("Congés : \(DonneesText.plural(week.leaveDays, "jour", "jours"))") }
        if week.blockedDays > 0 { lines.append("Bloqué : \(DonneesText.plural(week.blockedDays, "jour", "jours"))") }
        if week.hasPlanning, week.shortfallMinutes > 0, let amount = money(week, facts: facts) {
            lines.append("Environ \(settings.formatMoney(amount)) brut en moins")
        }
        return lines.joined(separator: "\n")
    }

    private func status(_ week: HorLowWeek) -> String {
        if week.contractEnded { return "Contrat terminé" }
        if !week.hasPlanning { return "Pas encore de planning" }
        if week.shortfallMinutes == 0 { return "Quota atteint" }
        return "Quota : \(Formatting.duration(minutes: week.targetMinutes))"
    }

    private func money(_ week: HorLowWeek, facts: AppFacts) -> Double? {
        guard let contract = facts.contract(on: week.monday, calendar: Calendar.current),
              let rate = facts.hourlyGross(on: week.monday, contract: contract) else { return nil }
        return Double(week.shortfallMinutes) / 60 * rate
    }
}
