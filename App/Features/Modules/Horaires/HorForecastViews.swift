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
        let upcoming: [ShiftFact] = Array(facts.shifts.filter { $0.activity == .work && $0.end > Date() }.prefix(3))
        if upcoming.isEmpty {
            HorNoPlanningCard(message: "Aucun créneau à venir, donc aucune fin à prévoir.")
        }
        ForEach(upcoming) { shift in
            row(shift, samples: samples)
        }
        PLTCard {
            Stepper("Créneaux comparables exigés : \(minimum)", value: $minimum, in: 3...30)
            Text("Calculé à partir de tes écarts passés entre fin prévue et fin réelle.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func row(_ shift: ShiftFact, samples: [HorEndSample]) -> some View {
        let calendar: Calendar = Calendar.current
        let close: [HorEndSample] = HorEndRules.comparable(samples, placeID: shift.placeID, plannedMinutes: shift.minutes)
        let prediction: HorEndPrediction? = HorEndRules.predict(close, minimum: minimum)
        return PLTCard {
            Text(HorText.day(shift.start)).font(.headline)
            Text("Prévu : \(Formatting.clock(shift.end, calendar: calendar))")
            if let p = prediction {
                Text("Fin probable : \(Formatting.clock(shift.end.addingTimeInterval(Double(p.deltaMinutes) * 60), calendar: calendar))")
                    .font(.title2.weight(.bold).monospacedDigit())
                Text("\(p.samples) créneaux comparables, \(p.isStable ? "écarts réguliers" : "écarts très variables").")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            } else {
                Text("Pas assez de données (\(close.count) sur \(minimum)).")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}

struct HorLoadView: View {
    @Environment(\.palette) private var palette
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
        Picker("Semaine", selection: $offset) {
            Text("Cette semaine").tag(0)
            Text("La prochaine").tag(1)
            Text("Dans 2 semaines").tag(2)
        }
        .pickerStyle(.segmented)
        if load.total == 0 {
            HorNoPlanningCard(message: "Pas de planning connu pour cette semaine, je ne calcule rien.")
        } else {
            summary(load, average: average)
            days(load, monday: monday)
        }
        PLTCard {
            Stepper(maxHours == 0 ? "Repère : ta moyenne" : "Maximum : \(maxHours) h", value: $maxHours, in: 0...80)
            Text("Compte les cours et le taf prévus. Les trajets et révisions ne sont pas inclus.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func summary(_ load: HorWeekLoad, average: Int?) -> some View {
        let heavy: Bool = HorLoadRules.isHeavy(total: load.total, average: average, maximum: maxHours > 0 ? maxHours * 60 : nil)
        let base: String = average.map { "Moyenne passée : \(Formatting.duration(minutes: $0))." } ?? "Pas encore de moyenne."
        return PLTCard {
            Text(heavy ? "Semaine chargée" : "Semaine dans tes habitudes").font(.headline)
            Text(Formatting.duration(minutes: load.total)).font(.largeTitle.weight(.bold).monospacedDigit())
            Text(base).font(.subheadline)
            if heavy {
                Text("Pistes : décaler une révision, refuser un remplacement. C'est toi qui vois.").font(.footnote)
            }
        }
    }

    private func days(_ load: HorWeekLoad, monday: Date) -> some View {
        let dates: [Date] = PlanningRules.days(ofWeekStarting: monday, calendar: Calendar.current)
        return PLTListGroup {
            ForEach(dates.indices, id: \.self) { i in
                PLTRow(title: HorText.day(dates[i]),
                       subtitle: load.days[i] >= 600 ? "Journée de 10 h ou plus" : (load.busiest == i ? "La plus remplie" : nil),
                       value: Formatting.duration(minutes: load.days[i]))
            }
        }
    }
}

struct HorLowView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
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
                Text("Il me faut un contrat en cours avec des heures par semaine.").font(.subheadline)
                NavigationLink { EmploiView() } label: { Text("Renseigner mon emploi") }
                    .buttonStyle(.pltPrimary)
            }
        }
        ForEach(weeks) { week in
            row(week, facts: facts)
        }
        PLTCard {
            Stepper("Horizon : \(count) semaines", value: $count, in: 4...8)
            Text("Estimation à partir de ce que tu as saisi, jamais une certitude.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func row(_ week: HorLowWeek, facts: AppFacts) -> some View {
        return PLTCard {
            Text(PlanningRules.weekTitle(weekStart: week.monday, calendar: Calendar.current)).font(.headline)
            Text(status(week)).font(.subheadline)
            if week.leaveDays > 0 || week.blockedDays > 0 {
                Text("Congés : \(week.leaveDays) j. Jours avec blocage : \(week.blockedDays).").font(.footnote)
            }
            if week.hasPlanning, week.shortfallMinutes > 0, let amount = money(week, facts: facts) {
                Text("Environ \(settings.formatMoney(amount)) brut en moins.").font(.footnote)
            }
        }
    }

    private func status(_ week: HorLowWeek) -> String {
        if week.contractEnded { return "Contrat terminé à cette date." }
        if !week.hasPlanning { return "Pas encore de planning." }
        if week.shortfallMinutes == 0 { return "Quota atteint sur le prévu." }
        return "Il manquerait \(Formatting.duration(minutes: week.shortfallMinutes)) sur \(Formatting.duration(minutes: week.targetMinutes))."
    }

    private func money(_ week: HorLowWeek, facts: AppFacts) -> Double? {
        guard let contract = facts.contract(on: week.monday, calendar: Calendar.current),
              let rate = facts.hourlyGross(on: week.monday, contract: contract) else { return nil }
        return Double(week.shortfallMinutes) / 60 * rate
    }
}
