import SwiftUI

/// Bac en approche (section 100), dans Mode examens : combien tu peux bosser cette semaine sans casser tes révisions.
/// Rien tant que les épreuves sont loin.
struct ExamBudgetSection: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    let facts: AppFacts
    let now: Date

    @State private var settings: ExamBudgetSettings = EcoleSnapshotLoader.budgetSettings()
    @State private var showsSettings: Bool = false

    var body: some View {
        let calendar: Calendar = Calendar.current
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        if ExamBudgetRules.isApproaching(snapshot.examPeriod, now: now, calendar: calendar) {
            content(snapshot, calendar: calendar)
                .sheet(isPresented: $showsSettings) { ToolSheet("Ma semaine") { settingsCard } }
                .onChange(of: settings) { (_: ExamBudgetSettings, value: ExamBudgetSettings) in EcoleSnapshotLoader.saveBudget(value) }
        }
    }

    private func content(_ snapshot: EcoleSnapshot, calendar: Calendar) -> some View {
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
        return VStack(alignment: .leading, spacing: 20) {
            workCard(budget: budget, work: work, left: ExamBudgetRules.left(budget: budget, workMinutes: work, room: room))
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
        }
    }

    /// Travail fait et prévu face à ce que la semaine permet : « encore » ou « de trop », jamais les deux.
    private func workCard(budget: ExamBudget, work: Int, left: Int) -> some View {
        let text: String = "\(Formatting.duration(minutes: work)) sur \(Formatting.duration(minutes: budget.workMinutes))"
        return PLTCard {
            Text(left >= 0 ? "Taf encore possible cette semaine" : "Taf en trop cette semaine").font(.headline)
            ToolFigure(Formatting.duration(minutes: abs(left)))
            PLTProgressTrack(fraction: budget.workMinutes > 0 ? min(1, Double(work) / Double(budget.workMinutes)) : 1, tone: .work,
                             summary: "\(text) possibles cette semaine")
            Text(text)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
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
            PLTSectionHeader(title: "Sur les 168 h de la semaine", actionTitle: "Modifier", action: { showsSettings = true })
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
