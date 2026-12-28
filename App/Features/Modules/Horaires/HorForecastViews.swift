import SwiftUI

/// Heure de fin probable du prochain taf, d'après les fins passées.
struct HorEndView: View {
    @AppStorage("plt.end_prediction.minimum") private var minimum: Int = HorEndRules.minimumSamples

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .toolSettings {
            PLTCard {
                PLTStepperRow("Créneaux comparables exigés", valueText: "\(minimum)", value: $minimum, in: 3...30)
            }
        }
    }

    private func content(_ facts: AppFacts) -> some View {
        let samples: [HorEndSample] = HorEndRules.samples(shifts: facts.shifts, sessions: facts.sessions, now: Date(), calendar: Calendar.current)
        let upcoming: [ShiftFact] = Array(facts.withoutLeaveShifts(calendar: Calendar.current).shifts.filter { $0.activity == .work && $0.end > Date() }.prefix(5))
        let best: Int = upcoming.map { comparable($0, samples: samples).count }.max() ?? 0
        return PLTHeroScreen(title: "Heure de fin") {
            hero(upcoming, samples: samples, best: best)
        } content: {
            if upcoming.isEmpty {
                HorImportButton()
            } else {
                PLTListGroup {
                    ForEach(upcoming) { shift in
                        row(shift, samples: samples, showsMissing: best >= minimum, isLast: shift.id == upcoming.last?.id)
                    }
                }
                if best >= minimum { DOMention(text: "Estimation d'après tes fins passées") }
            }
        }
    }

    /// Le premier créneau qui a une prévision, sinon où en est l'apprentissage.
    @ViewBuilder
    private func hero(_ upcoming: [ShiftFact], samples: [HorEndSample], best: Int) -> some View {
        if upcoming.isEmpty {
            ToolHeadline("Aucun créneau à venir")
        } else if let shift = upcoming.first(where: { predicted($0, samples: samples) != nil }), let end = predicted(shift, samples: samples) {
            PLTHeroCaption(DonneesText.capitalized(DonneesText.nearDay(shift.start, calendar: Calendar.current)))
            PLTHeroFigure("≈ \(Formatting.clock(end, calendar: Calendar.current))")
            PLTHeroCaption("Prévu \(Formatting.clock(shift.end, calendar: Calendar.current))")
        } else {
            ToolHeadline("Pas encore de prévision")
            PLTSegmentBar(done: min(best, minimum), total: minimum)
            PLTHeroCaption("\(best) sur \(minimum) créneaux comparables terminés")
        }
    }

    private func predicted(_ shift: ShiftFact, samples: [HorEndSample]) -> Date? {
        return HorEndRules.predict(comparable(shift, samples: samples), minimum: minimum)
            .map { shift.end.addingTimeInterval(Double($0.deltaMinutes) * 60) }
    }

    private func comparable(_ shift: ShiftFact, samples: [HorEndSample]) -> [HorEndSample] {
        return HorEndRules.comparable(samples, placeID: shift.placeID, plannedMinutes: shift.minutes)
    }

    private func row(_ shift: ShiftFact, samples: [HorEndSample], showsMissing: Bool, isLast: Bool) -> some View {
        let calendar: Calendar = Calendar.current
        let close: [HorEndSample] = comparable(shift, samples: samples)
        let planned: String = "Prévu \(Formatting.clock(shift.end, calendar: calendar))"
        guard let p = HorEndRules.predict(close, minimum: minimum) else {
            let missing: String = showsMissing ? ", \(close.count) comparables sur \(minimum)" : ""
            return PlanningJourLien(day: shift.start, title: DonneesText.capitalized(DonneesText.nearDay(shift.start, calendar: Calendar.current)), subtitle: planned + missing, showsSeparator: !isLast)
        }
        let end: Date = shift.end.addingTimeInterval(Double(p.deltaMinutes) * 60)
        let trust: String = p.isStable ? "écarts réguliers" : "écarts très variables"
        return PlanningJourLien(day: shift.start, title: DonneesText.capitalized(DonneesText.nearDay(shift.start, calendar: Calendar.current)), subtitle: "\(planned), \(trust)",
                                value: "≈ \(Formatting.clock(end, calendar: calendar))", showsSeparator: !isLast)
    }
}

/// Taf et cours prévus d'une semaine, jour par jour.
struct HorLoadView: View {
    @AppStorage("plt.load_forecast.maxHours") private var maxHours: Int = 0
    /// Nil : la semaine prochaine, ou celle-ci tant que la prochaine n'a pas de planning.
    @State private var chosen: Int? = nil

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .toolSettings {
            PLTCard {
                PLTStepperRow("Alerte au-dessus de", valueText: maxHours == 0 ? "Ma moyenne" : "\(maxHours) h", value: $maxHours, in: 0...80)
            }
        }
    }

    private func content(_ all: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let facts: AppFacts = all.withoutLeaveShifts(calendar: calendar)
        let offset: Int = chosen ?? HorLoadRules.opening(shifts: facts.shifts, now: Date(), calendar: calendar)
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: offset, calendar: calendar)
        let load: HorWeekLoad = HorLoadRules.load(shifts: facts.shifts, monday: monday, calendar: calendar)
        let average: Int? = HorLoadRules.average(shifts: facts.shifts, before: monday, calendar: calendar)
        let heavy: Bool = HorLoadRules.isHeavy(total: load.total, average: average, maximum: maxHours > 0 ? maxHours * 60 : nil)
        return PLTHeroScreen(title: "Charge à venir") {
            HorWeekPicker(offset: Binding<Int>(get: { offset }, set: { chosen = $0 }))
            if load.total == 0 {
                ToolHeadline("Pas de planning")
            } else {
                PLTHeroFigure(Formatting.duration(minutes: load.total), suffix: "taf et cours")
                PLTHeroCaption(caption(heavy: heavy, total: load.total, average: average))
            }
        } content: {
            if load.total == 0 {
                HorImportButton()
            } else {
                PLTCard { PLTBarChart(items: bars(load, monday: monday, shifts: facts.shifts)) }
                days(load, monday: monday)
            }
        }
    }

    private func caption(heavy: Bool, total: Int, average: Int?) -> String {
        let isLight: Bool = HorLoadRules.isLight(total: total, average: average)
        let state: String = heavy ? "Semaine chargée" : (isLight ? "Semaine légère" : "Semaine dans tes habitudes")
        return average.map { "\(state), moyenne \(Formatting.duration(minutes: $0))" } ?? state
    }

    private func bars(_ load: HorWeekLoad, monday: Date, shifts: [ShiftFact]) -> [PLTBarItem] {
        let calendar: Calendar = Calendar.current
        let work: [Int] = HorLoadRules.load(shifts: shifts.filter { $0.activity == .work }, monday: monday, calendar: calendar).days
        let dates: [Date] = PlanningRules.days(ofWeekStarting: monday, calendar: calendar)
        return dates.indices.map { (i: Int) -> PLTBarItem in
            let name: String = HorText.day(dates[i])
            let parts: [PLTBarItem.Part] = [PLTBarItem.Part(tone: .work, value: Double(work[i])),
                                            PLTBarItem.Part(tone: .study, value: Double(load.days[i] - work[i]))].filter { $0.value > 0 }
            return PLTBarItem(id: i, label: String(name.prefix(1)).uppercased(), done: Double(load.days[i]),
                              isCurrent: calendar.isDateInToday(dates[i]), parts: parts, summary: "\(name), \(Formatting.duration(minutes: load.days[i]))")
        }
    }

    private func days(_ load: HorWeekLoad, monday: Date) -> some View {
        let dates: [Date] = PlanningRules.days(ofWeekStarting: monday, calendar: Calendar.current)
        let busy: [Int] = dates.indices.filter { load.days[$0] > 0 }
        return PLTListGroup {
            ForEach(busy, id: \.self) { (i: Int) in
                PlanningJourLien(day: dates[i], title: DonneesText.capitalized(DonneesText.nearDay(dates[i], calendar: Calendar.current)),
                                 subtitle: load.days[i] >= 600 ? "Journée de 10 h ou plus" : (load.busiest == i ? "La plus remplie" : nil),
                                 value: Formatting.duration(minutes: load.days[i]), showsSeparator: i != busy.last)
            }
        }
    }
}

/// Semaines à venir sous les heures du contrat.
struct HorLowView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage("plt.low_period_alert.weeks") private var count: Int = 6

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .toolSettings {
            PLTCard {
                PLTStepperRow("Regarder sur", valueText: "\(count) semaines", value: $count, in: 4...8)
            }
        }
    }

    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let next: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: 1, calendar: calendar)
        let weeks: [HorLowWeek] = HorLowRules.weeks(facts: facts, blocks: HorStores.activeBlocks(modules.isActive("blocked_periods")),
                                                    from: next, count: count, calendar: calendar)
        return PLTHeroScreen(title: "Périodes creuses") {
            hero(weeks, hasPastContract: !facts.contracts.isEmpty)
        } content: {
            if weeks.isEmpty {
                NavigationLink { EmploiView() } label: { Text(facts.contracts.isEmpty ? "Ajouter mon contrat" : "Prolonger mon contrat") }
                    .buttonStyle(.pltPrimary)
            } else {
                if weeks.contains(where: { $0.hasPlanning }) {
                    PLTCard { PLTBarChart(items: bars(weeks)) }
                } else {
                    HorImportButton()
                }
                PLTListGroup {
                    ForEach(weeks) { week in
                        if week.hasPlanning || week.contractEnded {
                            PLTRow(title: HorText.week(week.monday), subtitle: detail(week, facts: facts), value: shortfall(week),
                                   showsSeparator: week.id != weeks.last?.id)
                        } else {
                            NavigationLink { PlanningImportView(week: week.monday) } label: {
                                PLTRow(title: HorText.week(week.monday), subtitle: detail(week, facts: facts), value: "Remplir", showsChevron: true,
                                       showsSeparator: week.id != weeks.last?.id, isValuePlaceholder: true)
                            }
                            .buttonStyle(.pltRow)
                        }
                    }
                }
                DOMention(text: "Estimation d'après ton planning saisi")
            }
        }
    }

    /// Ce qui manque au total sur les semaines qui ont un planning.
    @ViewBuilder
    private func hero(_ weeks: [HorLowWeek], hasPastContract: Bool) -> some View {
        let known: [HorLowWeek] = weeks.filter { $0.hasPlanning && !$0.contractEnded }
        let missing: Int = known.reduce(0) { $0 + $1.shortfallMinutes }
        if weeks.isEmpty {
            ToolHeadline(hasPastContract ? "Pas de contrat à venir" : "Pas de contrat avec des heures")
        } else if known.isEmpty {
            ToolHeadline("Pas encore de planning")
        } else if missing == 0 {
            ToolHeadline("Aucun creux")
        } else {
            PLTHeroFigure(Formatting.duration(minutes: missing), suffix: "en moins")
            PLTHeroCaption("sur \(DonneesText.plural(known.count, "semaine planifiée", "semaines planifiées"))")
        }
    }

    private func bars(_ weeks: [HorLowWeek]) -> [PLTBarItem] {
        return weeks.indices.map { (i: Int) -> PLTBarItem in
            let week: HorLowWeek = weeks[i]
            return PLTBarItem(id: i, label: "\(Calendar.current.component(.day, from: week.monday))", done: Double(week.plannedMinutes),
                              summary: "\(HorText.week(week.monday)), \(Formatting.duration(minutes: week.plannedMinutes)) prévues")
        }
    }

    private func shortfall(_ week: HorLowWeek) -> String? {
        if week.contractEnded || !week.hasPlanning || week.shortfallMinutes == 0 { return nil }
        return HoursGap.less(week.shortfallMinutes).text
    }

    private func detail(_ week: HorLowWeek, facts: AppFacts) -> String {
        var lines: [String] = [status(week)]
        if week.leaveDays > 0 {
            let hours: String = week.leaveMinutes > 0 ? ", \(Formatting.duration(minutes: week.leaveMinutes))" : ""
            lines.append("Congés : \(DonneesText.plural(week.leaveDays, "jour", "jours"))\(hours)")
        }
        if week.blockedDays > 0 { lines.append("Bloqué : \(DonneesText.plural(week.blockedDays, "jour", "jours"))") }
        if week.hasPlanning, week.shortfallMinutes > 0, let amount = money(week, facts: facts) {
            lines.append("≈ \(settings.privateMoney(amount)) brut en moins")
        }
        return lines.joined(separator: "\n")
    }

    private func status(_ week: HorLowWeek) -> String {
        if week.contractEnded { return "Contrat terminé" }
        if !week.hasPlanning { return "Pas encore de planning" }
        if week.isLackExcused { return "Semaine avec congé" }
        if week.shortfallMinutes == 0 { return "Quota atteint" }
        return "Quota : \(Formatting.duration(minutes: week.targetMinutes))"
    }

    private func money(_ week: HorLowWeek, facts: AppFacts) -> Double? {
        // Deux jobs : on ne sait pas lequel donnera les heures.
        guard facts.weekContract(on: week.monday, calendar: Calendar.current)?.isSum != true, let contract = facts.contract(on: week.monday, calendar: Calendar.current),
              let rate = facts.hourlyGross(on: week.monday, contract: contract) else { return nil }
        return Double(week.shortfallMinutes) / 60 * rate
    }
}
