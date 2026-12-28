import SwiftUI

/// Mode « bac en approche » (section 100) : combien tu peux bosser cette semaine sans casser tes révisions.
struct ExamBudgetView: View {
    @Environment(ModuleStore.self) private var modules

    @State private var settings: ExamBudgetSettings = EcoleSnapshotLoader.budgetSettings()
    /// Change après un choix : la période est relue.
    @State private var picks: Int = 0
    @State private var showsOther: Bool = false

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts: facts)
        }
        .toolSettings { settingsCard }
        .onChange(of: settings) { (_: ExamBudgetSettings, value: ExamBudgetSettings) in
            EcoleSnapshotLoader.saveBudget(value)
        }
    }

    private func content(facts: AppFacts) -> some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: ecoleActiveIDs(modules),
                                                      from: week.start, days: 7, calendar: calendar)
        let load = ExamBudgetRules.classLoad(classes, week: week, calendar: calendar)
        let budget: ExamBudget = ExamBudgetRules.budget(classMinutes: load.minutes, classDays: load.days, settings: settings)
        let work: Int = ExamBudgetRules.workMinutes(facts: facts, week: week, now: now, calendar: calendar)
        let done: Int = ExamBudgetRules.doneMinutes(facts: facts, week: week, now: now, calendar: calendar)
        let revisionDone: Int = ExamBudgetRules.revisionDoneMinutes(facts: facts, week: week, now: now, calendar: calendar)
        let room: Int = ExamBudgetRules.room(classes: classes, revisionDone: revisionDone, plannedMinutes: max(0, work - done), settings: settings,
                                             week: week, now: now, calendar: calendar)
        let contract: Int = Int(((facts.weekContract(on: now, calendar: calendar)?.weeklyHours ?? 0) * 60).rounded())
        let isNear: Bool = ExamBudgetRules.isApproaching(snapshot.examPeriod, now: now, calendar: calendar)
        return PLTHeroScreen(title: "Bac en approche") {
            if isNear {
                gauge(budget: budget, work: work, left: ExamBudgetRules.left(budget: budget, workMinutes: work, room: room))
            } else {
                farHeadline(snapshot.examPeriod, now: now, calendar: calendar)
            }
        } content: {
            if isNear {
                contractBlock(contract: contract, budget: budget.workMinutes)
                if load.minutes == 0 {
                    PLTBanner(kind: .warning, title: "Aucun cours connu cette semaine", message: "Rien n'est retiré pour les cours.")
                    if modules.isActive("school_timetable") {
                        NavigationLink {
                            SchoolTimetableView()
                        } label: {
                            Text("Ajouter mes cours")
                        }
                        .buttonStyle(.pltSecondary)
                    }
                }
                revision(done: revisionDone)
                breakdown(budget)
            } else if let period = snapshot.examPeriod, let next = period.next(after: now) {
                let path: [ExamPathDay] = ExamPath.days(period, facts: facts, isBreak: SchoolCalendarRules.breakTest(in: snapshot.breaks, zone: snapshot.zone, calendar: calendar),
                                                         now: now, calendar: calendar)
                if !path.isEmpty { PLTCard { ExamPathView(days: path) }.id(next) }
                NavigationLink { ExamModeView() } label: { Text("Mes épreuves") }
                    .buttonStyle(.pltPrimary)
            }
        }
        .sheet(isPresented: $showsOther) {
            ExamPeriodSheet(initial: nil) { (saved: ExamPeriod?) in ExamModeStore().save(saved) }
        }
        .sensoryFeedback(.success, trigger: picks)
    }

    /// Encore loin : combien de jours. Rien de posé, ou tout est passé : le choix en un toucher.
    @ViewBuilder
    private func farHeadline(_ period: ExamPeriod?, now: Date, calendar: Calendar) -> some View {
        if let period = period, let next = period.next(after: now) {
            let days: Int = max(0, SchoolCalendarRules.daysBetween(now, next, calendar: calendar))
            PLTHeroCaption(period.title.isEmpty ? "Épreuves" : period.title)
            PLTHeroFigure("\(days)", suffix: days > 1 ? "jours" : "jour")
        } else {
            ToolHeadline(OfficialExams.upcoming(now: now, calendar: calendar).isEmpty ? "Pas d'épreuves dans les 30 jours" : "Tu passes quoi ?")
            OfficialExamPicker(now: now, onPick: { (chosen: ExamPeriod) in
                ExamModeStore().save(chosen)
                withAnimation(.smooth) { picks += 1 }
            }, onOther: { showsOther = true })
        }
    }

    /// Travail fait et prévu face à ce que la semaine permet : « encore » ou « de trop », jamais les deux.
    private func gauge(budget: ExamBudget, work: Int, left: Int) -> some View {
        let total: String = Formatting.duration(minutes: budget.workMinutes)
        let done: String = Formatting.duration(minutes: work)
        return PLTArcGauge(done: Double(work), target: Double(budget.workMinutes), tone: .work,
                           summary: "\(done) de travail fait et prévu sur \(total) possibles cette semaine") {
            VStack(spacing: Theme.Spacing.xs) {
                PLTHeroCaption(left >= 0 ? "Encore possible" : "De trop")
                PLTHeroFigure(Formatting.duration(minutes: abs(left)))
                PLTHeroCaption("\(done) sur \(total)")
            }
        }
    }

    private func revision(done: Int) -> some View {
        let target: Int = settings.revisionMinutesPerWeek
        let text: String = "\(Formatting.duration(minutes: done)) sur \(Formatting.duration(minutes: target))"
        return PLTCard {
            HStack {
                Text("Révision").font(.headline)
                Spacer(minLength: Theme.Spacing.s)
                DOInfoButton(title: "Révision", message: "Seules les sessions perso avec « révision » dans la note comptent.")
            }
            ToolFigure(text)
            PLTProgressTrack(fraction: target > 0 ? Double(done) / Double(target) : 0, tone: .study, summary: "Révision, \(text)")
        }
    }

    @ViewBuilder
    private func contractBlock(contract: Int, budget: Int) -> some View {
        if contract > budget {
            PLTBanner(kind: .warning, title: "Contrat au-dessus du budget",
                      message: "Ton contrat prévoit \(Formatting.duration(minutes: contract)), ton budget en autorise \(Formatting.duration(minutes: budget)).")
            ShareLink(item: ExamBudgetRules.draft(budgetMinutes: budget)) {
                Label("Préparer un message", systemImage: "square.and.pencil")
                    .frame(minHeight: 44)
            }
        }
    }

    private func breakdown(_ budget: ExamBudget) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Sur les 168 h de la semaine")
            PLTListGroup {
                PLTRow(title: "Cours", value: Formatting.duration(minutes: budget.classMinutes))
                PLTRow(title: "Trajets de cours", value: Formatting.duration(minutes: budget.travelMinutes))
                PLTRow(title: "Révision visée", value: Formatting.duration(minutes: budget.revisionMinutes))
                PLTRow(title: "Sommeil et vie quotidienne", value: Formatting.duration(minutes: budget.restMinutes),
                       showsSeparator: false)
            }
        }
    }

    private var settingsCard: some View {
        PLTCard {
            stepper("Révision par semaine", value: $settings.revisionMinutesPerWeek, range: 0...(60 * 60), step: 60)
            stepper("Sommeil par nuit", value: $settings.sleepMinutesPerNight, range: (5 * 60)...(11 * 60), step: 30)
            stepper("Vie quotidienne par jour", value: $settings.lifeMinutesPerDay, range: 0...(10 * 60), step: 30)
            stepper("Trajet par jour de cours", value: $settings.travelMinutesPerClassDay, range: 0...240, step: 10)
        }
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        PLTStepperRow(title, valueText: Formatting.duration(minutes: value.wrappedValue), value: value, in: range, step: step)
    }
}
