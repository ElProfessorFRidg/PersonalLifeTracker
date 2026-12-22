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
        let suggested: Int = suggestion(facts, monday: monday, quota: quota)
        let target: Int = hours > 0 ? hours : suggested
        let proposals: [EchProposal] = make(facts, monday: monday, target: target)
        HorWeekPicker(offset: $offset)
        if proposals.isEmpty {
            PLTCard { Text(emptyText(facts, monday: monday, target: target)).font(.subheadline) }
        }
        ForEach(proposals) { proposal in
            card(proposal)
        }
        if let result = result { Text(result).font(.footnote) }
        settingsCard(quota: quota, suggested: suggested, target: target)
    }

    /// Heures du contrat, sinon la moyenne des semaines passées, sinon 10 h.
    private func suggestion(_ facts: AppFacts, monday: Date, quota: Int) -> Int {
        if quota > 0 { return quota }
        let work: [ShiftFact] = facts.shifts.filter { $0.activity == .work }
        let average: Int = HorLoadRules.average(shifts: work, before: monday, calendar: Calendar.current) ?? 600
        return min(48, max(1, average / 60))
    }

    private func emptyText(_ facts: AppFacts, monday: Date, target: Int) -> String {
        let week: DateInterval = FactPeriods.week(monday, calendar: Calendar.current)
        let already: Int = facts.shifts(in: week, activity: .work).reduce(0) { $0 + $1.minutes }
        return already >= target * 60 ? "\(target) h déjà prévues cette semaine-là." : "Aucune place avec ces contraintes."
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

    private func card(_ p: EchProposal) -> some View {
        return PLTCard {
            Text(p.name).font(.headline)
            ForEach(p.slots.indices, id: \.self) { i in
                Text(line(p.slots[i])).font(.body.monospacedDigit())
            }
            Text("\(Formatting.duration(minutes: p.minutes)) en plus").font(.subheadline).foregroundStyle(palette.textSecondary)
            ShareLink(item: text(p)) {
                Label("Envoyer comme proposition", systemImage: "square.and.arrow.up")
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
        return "\(DonneesText.dayTitle(slot.start, calendar: Calendar.current)) : \(HorText.span(slot.start, slot.end))"
    }

    private func text(_ p: EchProposal) -> String {
        return (["Proposition de planning (à valider) :"] + p.slots.map { line($0) }).joined(separator: "\n")
    }

    private func apply(_ p: EchProposal) {
        let items: [HorPlanned] = p.slots.map { HorPlanned(start: $0.start, end: $0.end, activity: .work) }
        let added: Int? = HorShiftWriter.add(items, source: "manual", note: "Proposition", context: context, undo: undoCenter)
        result = added.map { "\(DonneesText.plural($0, "créneau ajouté", "créneaux ajoutés"))." } ?? "L'enregistrement a échoué."
        chosen = nil
    }

    private func targetText(quota: Int, target: Int) -> String {
        if hours > 0 { return "\(target) h" }
        return quota > 0 ? "\(target) h (contrat)" : "\(target) h (proposé)"
    }

    private func settingsCard(quota: Int, suggested: Int, target: Int) -> some View {
        // Revenir à la valeur proposée remet le réglage automatique.
        let goal: Binding<Int> = Binding(get: { target }, set: { hours = $0 == suggested ? 0 : $0 })
        return PLTCard {
            PLTStepperRow("Heures visées", valueText: targetText(quota: quota, target: target), value: goal, in: 1...48)
            if quota == 0 {
                NavigationLink { EmploiView() } label: { Text("Ajouter mon contrat") }
            }
            PLTStepperRow("Durée d'un créneau", valueText: "\(length) h", value: $length, in: 2...10)
            PLTStepperRow("Début", valueText: "\(startHour) h", value: $startHour, in: 5...20)
            Toggle("Éviter le dimanche", isOn: $avoidSunday)
            DOMention(text: "\(EchRest.minimumHours) h de repos entre deux journées, à vérifier")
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
        HorWeekPicker(offset: $offset)
        ShareLink(item: DonneesText.ordinal(EchAvailabilityRules.message(days: days, statuses: statuses, calendar: calendar))) {
            Label("Envoyer mes disponibilités", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.pltPrimary)
        table(days, statuses: statuses)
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

    private func table(_ days: [Date], statuses: [[EchAvailability]]) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                Color.clear.frame(width: 44, height: 1)
                ForEach(EchAvailabilityRules.bands.indices, id: \.self) { band in
                    Text(DonneesText.capitalized(EchAvailabilityRules.bands[band].name))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(days.indices, id: \.self) { i in
                dayRow(days[i], row: statuses[i])
            }
        }
        .padding(Theme.Spacing.s)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }

    private func dayRow(_ day: Date, row: [EchAvailability]) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            VStack(spacing: 0) {
                Text(String(DonneesText.dayTitle(day, calendar: Calendar.current).prefix(3)).uppercased())
                    .font(.caption2.weight(.semibold))
                Text("\(Calendar.current.component(.day, from: day))").font(.headline.monospacedDigit())
            }
            .frame(width: 44)
            .accessibilityHidden(true)
            ForEach(row.indices, id: \.self) { band in
                cell(day, band: band, status: row[band])
            }
        }
    }

    private func cell(_ day: Date, band: Int, status: EchAvailability) -> some View {
        Button {
            overrides[EchAvailabilityRules.key(day: day, band: band, calendar: Calendar.current)] = status.next
        } label: {
            VStack(spacing: Theme.Spacing.xxs) {
                Image(systemName: symbol(status)).font(.subheadline.weight(.bold))
                Text(status.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(ink(status))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(fill(status), in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(DonneesText.dayTitle(day, calendar: Calendar.current)), \(EchAvailabilityRules.bands[band].name)")
        .accessibilityValue(status.title)
        .accessibilityHint("Change la réponse")
    }

    private func symbol(_ status: EchAvailability) -> String {
        switch status {
        case .free: return "checkmark"
        case .rather: return "questionmark"
        case .busy: return "xmark"
        }
    }

    private func ink(_ status: EchAvailability) -> Color {
        switch status {
        case .free: return palette.success
        case .rather: return palette.warning
        case .busy: return palette.danger
        }
    }

    private func fill(_ status: EchAvailability) -> Color {
        switch status {
        case .free: return palette.success.opacity(0.14)
        case .rather: return palette.warningSoft
        case .busy: return palette.dangerSoft
        }
    }
}
