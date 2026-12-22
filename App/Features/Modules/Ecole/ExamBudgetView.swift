import SwiftUI

/// Mode « bac en approche » (section 100) : combien tu peux bosser cette semaine sans casser tes révisions.
struct ExamBudgetView: View {
    @Environment(ModuleStore.self) private var modules

    @State private var settings: ExamBudgetSettings = EcoleSnapshotLoader.budgetSettings()

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts: facts)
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
        let contract: Int = Int(((facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0) * 60).rounded())
        return PLTScreen(title: "Bac en approche") {
            if ExamBudgetRules.isApproaching(snapshot.examPeriod, now: now, calendar: calendar) {
                headline(budget: budget, work: work)
                revisionLine(done: ExamBudgetRules.revisionDoneMinutes(facts: facts, week: week, now: now, calendar: calendar))
                contractBlock(contract: contract, budget: budget.workMinutes)
                if load.minutes == 0 {
                    PLTBanner(kind: .warning, title: "Aucun cours connu cette semaine", message: "Rien n'est retiré pour les cours.")
                }
                breakdown(budget)
            } else {
                PLTEmptyState(symbol: "hourglass", title: "Pas d'épreuves dans les 30 jours",
                              message: "Le budget de la semaine s'affiche à ce moment-là.")
                NavigationLink {
                    ExamModeView()
                } label: {
                    PLTRow(symbol: "graduationcap", tone: .study, title: "Régler ma période",
                           showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.plain)
            }
            settingsCard
        }
        .onChange(of: settings) { (_: ExamBudgetSettings, value: ExamBudgetSettings) in
            EcoleSnapshotLoader.saveBudget(value)
        }
    }

    private func headline(budget: ExamBudget, work: Int) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            StatTile(label: "Travail possible", value: DonneesText.glued(Formatting.duration(minutes: budget.workMinutes)),
                     note: "cette semaine", tone: .work)
            StatTile(label: "Fait et prévu", value: DonneesText.glued(Formatting.duration(minutes: work)),
                     note: work > budget.workMinutes ? "au-dessus" : nil, tone: work > budget.workMinutes ? .danger : .neutral)
        }
    }

    private func revisionLine(done: Int) -> some View {
        let target: String = DonneesText.glued(Formatting.duration(minutes: settings.revisionMinutesPerWeek))
        return DOMention(text: "Révision : \(DonneesText.glued(Formatting.duration(minutes: done))) sur \(target)",
                         detail: "Seules les sessions perso avec « révision » dans la note comptent.")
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
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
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
