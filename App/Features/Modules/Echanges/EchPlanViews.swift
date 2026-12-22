import SwiftData
import SwiftUI

struct EchProposalView: View {
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @AppStorage("plt.plan_proposals.hours") private var hours: Int = 0
    @AppStorage("plt.plan_proposals.length") private var length: Int = 5
    @AppStorage("plt.plan_proposals.start") private var startHour: Int = 9
    @AppStorage("plt.plan_proposals.avoidSunday") private var avoidSunday: Bool = true
    @State private var offset: Int = 1
    @State private var chosen: EchProposal? = nil
    @State private var result: String? = nil

    var body: some View {
        PLTScreen(title: "Plannings proposés") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: offset, calendar: calendar)
        let quota: Int = Int(facts.contract(on: monday, calendar: calendar)?.weeklyHours ?? 0)
        let target: Int = hours > 0 ? hours : quota
        let proposals: [EchProposal] = make(facts, monday: monday, target: target)
        Picker("Semaine", selection: $offset) {
            Text("Cette semaine").tag(0)
            Text("La prochaine").tag(1)
            Text("Dans 2 semaines").tag(2)
        }
        .pickerStyle(.segmented)
        if target == 0 {
            PLTCard { Text("Je ne connais pas ton quota : règle les heures visées ci-dessous.").font(.subheadline) }
        } else if proposals.isEmpty {
            PLTCard { Text("Aucune proposition possible avec ces contraintes.").font(.subheadline) }
        }
        ForEach(proposals) { proposal in
            card(proposal, target: target)
        }
        if let result = result { Text(result).font(.footnote) }
        settingsCard(quota: quota)
    }

    private func make(_ facts: AppFacts, monday: Date, target: Int) -> [EchProposal] {
        let calendar: Calendar = Calendar.current
        let week: DateInterval = FactPeriods.week(monday, calendar: calendar)
        let range: DateInterval = DateInterval(start: week.start.addingTimeInterval(-86_400), end: week.end.addingTimeInterval(86_400))
        let c: EchConstraints = EchConstraints.make(facts: facts, blocksActive: modules.isActive("blocked_periods"),
                                                    calendarActive: modules.isActive("calendar_constraints"), range: range, calendar: calendar)
        let already: Int = facts.shifts(in: week, activity: .work).reduce(0) { $0 + $1.minutes }
        let request: EchPlanRequest = EchPlanRequest(monday: monday, targetMinutes: target * 60 - already, shiftMinutes: length * 60,
                                                     startHour: startHour, avoidedDays: avoidSunday ? [6] : [])
        return EchPlanRules.proposals(request, busy: c.hard, work: c.work, blocked: c.soft, now: Date(), calendar: calendar)
    }

    private func card(_ p: EchProposal, target: Int) -> some View {
        return PLTCard {
            Text(p.name).font(.headline)
            Text(p.why).font(.footnote).foregroundStyle(palette.textSecondary)
            ForEach(p.slots.indices, id: \.self) { i in
                Text(line(p.slots[i])).font(.body.monospacedDigit())
            }
            Text("\(Formatting.duration(minutes: p.minutes)) à ajouter, objectif de la semaine : \(target) h.")
                .font(.subheadline)
            ShareLink(item: text(p)) {
                Label("Partager comme proposition", systemImage: "square.and.arrow.up").frame(minHeight: 44)
            }
            Button("Ajouter à mon planning") { chosen = p }.buttonStyle(.pltSecondary)
        }
        .confirmationDialog("Ajouter « \(p.name) » à ton planning prévu ?",
                            isPresented: Binding(get: { chosen?.id == p.id }, set: { if !$0 { chosen = nil } }),
                            titleVisibility: .visible) {
            Button("Ajouter") { apply(p) }
        }
    }

    private func line(_ slot: EchBusy) -> String {
        return "\(Formatting.dayTitle(slot.start, calendar: Calendar.current)) : \(HorText.span(slot.start, slot.end))"
    }

    private func text(_ p: EchProposal) -> String {
        return (["Proposition de planning (à valider) :"] + p.slots.map { line($0) }).joined(separator: "\n")
    }

    private func apply(_ p: EchProposal) {
        let items: [HorPlanned] = p.slots.map { HorPlanned(start: $0.start, end: $0.end, activity: .work) }
        let added: Int? = HorShiftWriter.add(items, source: "manual", note: "Proposition", context: context, undo: undoCenter)
        result = added.map { "\($0) créneau(x) ajouté(s). Ton employeur décide toujours." } ?? "L'enregistrement a échoué."
        chosen = nil
    }

    private func settingsCard(quota: Int) -> some View {
        return PLTCard {
            Stepper(hours == 0 ? "Heures visées : mon contrat (\(quota) h)" : "Heures visées : \(hours) h", value: $hours, in: 0...48)
            Stepper("Créneaux de \(length) h", value: $length, in: 2...10)
            Stepper("Début à \(startHour) h", value: $startHour, in: 5...20)
            Toggle("Éviter le dimanche", isOn: $avoidSunday)
            Text("Respecte cours, congés, blocages et \(EchRest.minimumHours) h de repos entre deux journées (à vérifier selon ta convention).")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }
}

struct EchAvailabilityView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @State private var offset: Int = 1
    @State private var overrides: [String: EchAvailability] = [:]

    var body: some View {
        PLTScreen(title: "Mes disponibilités") {
            FactsReader { facts in
                content(facts)
            }
        }
        .onAppear { if modules.isActive("calendar_constraints") { EchCalendarReader.refresh() } }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: offset, calendar: calendar)
        let days: [Date] = PlanningRules.days(ofWeekStarting: monday, calendar: calendar)
        let statuses: [[EchAvailability]] = grid(facts, days: days)
        Picker("Semaine", selection: $offset) {
            Text("Cette semaine").tag(0)
            Text("La prochaine").tag(1)
            Text("Dans 2 semaines").tag(2)
        }
        .pickerStyle(.segmented)
        ShareLink(item: EchAvailabilityRules.message(days: days, statuses: statuses, calendar: calendar)) {
            Label("Envoyer mes disponibilités", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.pltPrimary)
        Text("Calculé à partir de ce que je connais. Touche une case pour la changer.")
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
        ForEach(days.indices, id: \.self) { i in
            dayCard(days[i], row: statuses[i])
        }
    }

    private func grid(_ facts: AppFacts, days: [Date]) -> [[EchAvailability]] {
        let calendar: Calendar = Calendar.current
        guard let first = days.first else { return [] }
        let week: DateInterval = FactPeriods.week(first, calendar: calendar)
        let range: DateInterval = DateInterval(start: week.start.addingTimeInterval(-86_400), end: week.end.addingTimeInterval(86_400))
        let c: EchConstraints = EchConstraints.make(facts: facts, blocksActive: modules.isActive("blocked_periods"),
                                                    calendarActive: modules.isActive("calendar_constraints"), range: range, calendar: calendar)
        return days.map { (day: Date) -> [EchAvailability] in
            return EchAvailabilityRules.bands.indices.map { (band: Int) -> EchAvailability in
                if let chosen = overrides[EchAvailabilityRules.key(day: day, band: band, calendar: calendar)] { return chosen }
                return EchAvailabilityRules.status(day: day, band: EchAvailabilityRules.bands[band], busy: c.all, soft: c.soft,
                                                   work: c.work, calendar: calendar)
            }
        }
    }

    private func dayCard(_ day: Date, row: [EchAvailability]) -> some View {
        return PLTCard {
            Text(Formatting.dayTitle(day, calendar: Calendar.current)).font(.headline)
            HStack {
                ForEach(row.indices, id: \.self) { band in
                    Button {
                        overrides[EchAvailabilityRules.key(day: day, band: band, calendar: Calendar.current)] = row[band].next
                    } label: {
                        VStack {
                            Text(EchAvailabilityRules.bands[band].name).font(.caption)
                            Text(row[band].title).font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }
}
