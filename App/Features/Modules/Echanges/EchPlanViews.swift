import SwiftData
import SwiftUI

/// Plannings possibles pour une semaine : un choix, sa semaine en barres, puis ses créneaux.
struct EchProposalView: View {
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage("plt.plan_proposals.hours") private var hours: Int = 0
    /// 0 : ton horaire habituel.
    @AppStorage("plt.plan_proposals.length") private var length: Int = 0
    @AppStorage("plt.plan_proposals.start") private var startHour: Int = 0
    /// 0 : d'après tes habitudes, 1 : évité, 2 : comme les autres jours.
    @AppStorage("plt.plan_proposals.sunday") private var sundayChoice: Int = 0
    @State private var offset: Int = 1
    @State private var selected: String? = nil
    @State private var isConfirming: Bool = false
    @State private var result: String? = nil

    var body: some View {
        FactsReader { facts in
            // Un seul conteneur : la feuille de réglages reste ouverte même si les propositions changent.
            ZStack {
                content(facts)
            }
            .toolSettings { settings(facts) }
        }
        .onChange(of: offset) { (_: Int, _: Int) in result = nil }
    }

    private func targetMonday() -> Date {
        let calendar: Calendar = Calendar.current
        return PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: offset, calendar: calendar)
    }

    private func settings(_ facts: AppFacts) -> some View {
        let start: Date = targetMonday()
        let quota: Int = Int(facts.weekContract(on: start, calendar: Calendar.current)?.weeklyHours ?? 0)
        let suggested: Int = suggestion(facts, monday: start, quota: quota)
        return settingsCard(facts, quota: quota, suggested: suggested, target: hours > 0 ? hours : suggested)
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let monday: Date = targetMonday()
        let quota: Int = Int(facts.weekContract(on: monday, calendar: calendar)?.weeklyHours ?? 0)
        let suggested: Int = suggestion(facts, monday: monday, quota: quota)
        let target: Int = hours > 0 ? hours : suggested
        let proposals: [EchProposal] = make(facts, monday: monday, target: target)
        if let shown = proposals.first(where: { $0.name == selected }) ?? proposals.first {
            PLTHeroScreen(title: "Plannings proposés") {
                hero(figure: Formatting.duration(minutes: shown.minutes), suffix: "en plus")
            } content: {
                choices(proposals, shown: shown)
                week(shown, facts: facts, monday: monday)
                slots(shown)
                if let result = result { ToolNote(result) }
            } bar: {
                Button("Ajouter à mon planning") { isConfirming = true }
                    .buttonStyle(.pltPrimary)
                    .confirmationDialog("Ajouter « \(shown.name) » à ton planning prévu ?", isPresented: $isConfirming, titleVisibility: .visible) {
                        Button("Ajouter") { apply(shown) }
                    }
                ShareLink(item: text(shown)) {
                    Label("Envoyer comme proposition", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pltSecondary)
            }
        } else {
            PLTHeroScreen(title: "Plannings proposés") {
                HorWeekPicker(offset: $offset)
                ToolHeadline(emptyText(facts, monday: monday, target: target))
            } content: {
                if let result = result { ToolNote(result) }
                settingsCard(facts, quota: quota, suggested: suggested, target: target)
            }
        }
    }

    @ViewBuilder
    private func hero(figure: String, suffix: String) -> some View {
        HorWeekPicker(offset: $offset)
        PLTHeroFigure(figure, suffix: suffix)
    }

    @ViewBuilder
    private func choices(_ proposals: [EchProposal], shown: EchProposal) -> some View {
        if proposals.count > 1 {
            DOFlowLayout {
                ForEach(proposals) { proposal in
                    DOPill(title: proposal.name, isOn: proposal.id == shown.id) { selected = proposal.name }
                }
            }
        }
    }

    /// La semaine : déjà prévu en plein, proposé au-dessus.
    private func week(_ p: EchProposal, facts: AppFacts, monday: Date) -> some View {
        let calendar: Calendar = Calendar.current
        let days: [Date] = PlanningRules.days(ofWeekStarting: monday, calendar: calendar)
        let load: [Int] = HorLoadRules.load(shifts: facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work }, monday: monday, calendar: calendar).days
        let items: [PLTBarItem] = days.indices.map { (i: Int) -> PLTBarItem in
            let known: Int = load.indices.contains(i) ? load[i] : 0
            let added: Int = p.slots.filter { calendar.isDate($0.start, inSameDayAs: days[i]) }
                .reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start)) / 60 }
            let name: String = DonneesText.dayTitle(days[i], calendar: calendar)
            return PLTBarItem(id: i, label: String(name.prefix(1)).uppercased(), done: Double(known), planned: Double(added),
                              summary: "\(name), \(Formatting.duration(minutes: known)) prévues, \(Formatting.duration(minutes: added)) proposées")
        }
        return PLTCard { PLTBarChart(items: items) }
    }

    private func slots(_ p: EchProposal) -> some View {
        PLTListGroup {
            ForEach(p.slots.indices, id: \.self) { i in
                PLTRow(symbol: ActivityType.work.symbolName, tone: .work, title: DonneesText.capitalized(DonneesText.nearDay(p.slots[i].start, calendar: Calendar.current)),
                       subtitle: HorText.span(p.slots[i].start, p.slots[i].end),
                       value: Formatting.duration(minutes: Int(p.slots[i].end.timeIntervalSince(p.slots[i].start)) / 60), showsSeparator: i < p.slots.count - 1)
            }
        }
    }

    /// Heures du contrat, sinon la moyenne des semaines passées, sinon 10 h.
    private func suggestion(_ facts: AppFacts, monday: Date, quota: Int) -> Int {
        if quota > 0 { return quota }
        let work: [ShiftFact] = facts.shifts.filter { $0.activity == .work }
        let average: Int = HorLoadRules.average(shifts: work, before: monday, calendar: Calendar.current) ?? 600
        return min(48, max(1, average / 60))
    }

    private func emptyText(_ facts: AppFacts, monday: Date, target: Int) -> String {
        let calendar: Calendar = Calendar.current
        let week: DateInterval = FactPeriods.week(monday, calendar: calendar)
        let already: Int = facts.withoutLeaveShifts(calendar: calendar).shifts(in: week, activity: .work).reduce(0) { $0 + $1.minutes }
        return already >= target * 60 ? "\(target) h déjà prévues" : "Aucune place libre"
    }

    private func make(_ facts: AppFacts, monday: Date, target: Int) -> [EchProposal] {
        let calendar: Calendar = Calendar.current
        let week: DateInterval = FactPeriods.week(monday, calendar: calendar)
        let range: DateInterval = DateInterval(start: week.start.addingTimeInterval(-86_400), end: week.end.addingTimeInterval(86_400))
        let c: EchConstraints = EchConstraints.make(facts: facts, active: modules.enabledIDs, range: range, calendar: calendar)
        let already: Int = facts.withoutLeaveShifts(calendar: calendar).shifts(in: week, activity: .work).reduce(0) { $0 + $1.minutes }
        let usual: PlanningHabitHours = usualHours(facts)
        var request: EchPlanRequest = EchPlanRequest(monday: monday, targetMinutes: target * 60 - already, shiftMinutes: length > 0 ? length * 60 : usual.lengthMinutes,
                                                     startHour: startHour > 0 ? startHour : usual.startMinutes / 60, avoidedDays: avoids(facts) ? [6] : [])
        if startHour == 0 { request.startMinute = usual.startMinutes % 60 }
        var habits: [Int: [PlanningHabitHours]] = [:]
        let known: [ShiftFact] = LivedShifts.habits(facts, now: Date(), calendar: calendar)
        for (index, day) in PlanningRules.days(ofWeekStarting: monday, calendar: calendar).enumerated() {
            habits[index] = PlanningHabits.ownHours(for: day, shifts: known, now: Date(), calendar: calendar)
        }
        return EchPlanRules.proposals(request, busy: c.hard, work: c.work, blocked: c.soft, habits: habits, now: Date(), calendar: calendar)
    }

    /// Sans créneau connu : 5 h à partir de 9 h.
    private func usualHours(_ facts: AppFacts) -> PlanningHabitHours {
        return PlanningHabits.usual(shifts: LivedShifts.habits(facts, now: Date(), calendar: Calendar.current), now: Date(), calendar: Calendar.current) ?? PlanningHabitHours(startMinutes: 540, lengthMinutes: 300)
    }

    /// Tant que tu n'as pas choisi : le dimanche est évité, sauf si tu bosses déjà ce jour-là.
    private func avoids(_ facts: AppFacts) -> Bool {
        if sundayChoice > 0 { return sundayChoice == 1 }
        // Le réglage d'avant, s'il avait été touché.
        if let old = UserDefaults.standard.object(forKey: "plt.plan_proposals.avoidSunday") as? Bool { return old }
        let calendar: Calendar = Calendar.current
        let sunday: Date = PlanningRules.days(ofWeekStarting: targetMonday(), calendar: calendar).last ?? targetMonday()
        return !PlanningHabits.knows(sunday, shifts: LivedShifts.habits(facts, now: Date(), calendar: calendar), now: Date(), calendar: calendar)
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
    }

    private func targetText(quota: Int, target: Int) -> String {
        if hours > 0 { return "\(target) h" }
        return quota > 0 ? "\(target) h (contrat)" : "\(target) h (proposé)"
    }

    private func settingsCard(_ facts: AppFacts, quota: Int, suggested: Int, target: Int) -> some View {
        // Revenir à la valeur proposée remet le réglage automatique.
        let goal: Binding<Int> = Binding(get: { target }, set: { hours = $0 == suggested ? 0 : $0 })
        let usual: PlanningHabitHours = usualHours(facts)
        let long: Binding<Int> = Binding(get: { length > 0 ? length : min(10, max(2, Int((Double(usual.lengthMinutes) / 60).rounded()))) }, set: { length = $0 })
        let start: Binding<Int> = Binding(get: { startHour > 0 ? startHour : min(20, max(5, usual.startMinutes / 60)) }, set: { startHour = $0 })
        let sunday: Binding<Bool> = Binding(get: { avoids(facts) }, set: { sundayChoice = $0 ? 1 : 2 })
        return PLTCard {
            PLTStepperRow("Heures visées", valueText: targetText(quota: quota, target: target), value: goal, in: 1...48)
            if quota == 0 {
                NavigationLink { EmploiView() } label: { Text("Ajouter mon contrat") }
            }
            PLTStepperRow("Durée d'un créneau", valueText: "\(long.wrappedValue) h", value: long, in: 2...10)
            PLTStepperRow("Début", valueText: "\(start.wrappedValue) h", value: start, in: 5...20)
            Toggle("Éviter le dimanche", isOn: sunday)
            DOMention(text: "\(EchRest.minimumHours) h de repos entre deux journées, à vérifier")
        }
    }
}

/// Une semaine de disponibilités à envoyer. Toucher une case change la réponse.
struct EchAvailabilityView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @State private var offset: Int = 1
    /// Réponses changées à la main, gardées d'une ouverture à l'autre.
    @State private var overrides: [String: EchAvailability] = [:]
    @State private var calendarRead: Int = 0
    @State private var sweeps: Int = 0
    private static let overridesKey: String = "plt.availability_planner.overrides"

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .onAppear {
            loadOverrides()
            if modules.isActive("calendar_constraints") {
                EchCalendarReader.refresh()
                calendarRead += 1
            }
        }
    }

    private func loadOverrides() {
        let stored: [String: String] = (UserDefaults.standard.dictionary(forKey: EchAvailabilityView.overridesKey) as? [String: String]) ?? [:]
        overrides = stored.compactMapValues { EchAvailability(rawValue: $0) }
    }

    private func storeOverrides() {
        UserDefaults.standard.set(overrides.mapValues { $0.rawValue }, forKey: EchAvailabilityView.overridesKey)
    }

    private func isChanged(_ days: [Date]) -> Bool {
        return keys(days).contains { overrides[$0] != nil }
    }

    private func keys(_ days: [Date]) -> [String] {
        return days.flatMap { (day: Date) -> [String] in
            return EchAvailabilityRules.bands.indices.map { EchAvailabilityRules.key(day: day, band: $0, calendar: Calendar.current) }
        }
    }

    private func reset(_ days: [Date]) {
        for key in keys(days) { overrides[key] = nil }
        storeOverrides()
    }

    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let days: [Date] = EchAvailabilityReader.days(offset: offset, now: Date(), calendar: calendar)
        let computed: [[EchAvailability]] = EchAvailabilityReader.statuses(facts: facts, offset: offset, active: modules.enabledIDs, now: Date(), calendar: calendar)
        let statuses: [[EchAvailability]] = grid(computed, days: days)
        let free: Int = statuses.flatMap { $0 }.filter { $0 == .free }.count
        return PLTHeroScreen(title: "Mes disponibilités") {
            HorWeekPicker(offset: $offset)
            PLTHeroFigure("\(free)", suffix: free > 1 ? "moments libres" : "moment libre")
        } content: {
            table(days, statuses: statuses, computed: computed)
                .id(calendarRead)
            if isChanged(days) {
                Button("Revenir au calcul") { reset(days) }
                    .buttonStyle(.pltText)
            }
        } bar: {
            ShareLink(item: DonneesText.ordinal(EchAvailabilityRules.message(days: days, statuses: statuses, calendar: calendar))) {
                Label("Envoyer mes disponibilités", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pltPrimary)
        }
    }

    /// Le calcul, puis les réponses changées à la main.
    private func grid(_ computed: [[EchAvailability]], days: [Date]) -> [[EchAvailability]] {
        let calendar: Calendar = Calendar.current
        return zip(days, computed).map { (day: Date, row: [EchAvailability]) -> [EchAvailability] in
            return row.indices.map { (band: Int) -> EchAvailability in
                overrides[EchAvailabilityRules.key(day: day, band: band, calendar: calendar)] ?? row[band]
            }
        }
    }

    /// Toute une ligne ou toute une colonne, en vague : les cases changent l'une après l'autre.
    private func sweep(_ cells: [(day: Date, band: Int)], shown: [EchAvailability], computed: [EchAvailability]) {
        let target: EchAvailability? = EchAvailabilityRules.sweep(shown, computed: computed)
        for (index, cell) in cells.enumerated() {
            let key: String = EchAvailabilityRules.key(day: cell.day, band: cell.band, calendar: Calendar.current)
            withAnimation(.snappy(duration: 0.25).delay(Double(index) * 0.03)) { overrides[key] = target }
        }
        sweeps += 1
        storeOverrides()
    }

    private func table(_ days: [Date], statuses: [[EchAvailability]], computed: [[EchAvailability]]) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                if !typeSize.isAccessibilitySize { Color.clear.frame(width: 44, height: 1) }
                ForEach(EchAvailabilityRules.bands.indices, id: \.self) { band in
                    Button {
                        sweep(days.map { ($0, band) }, shown: statuses.map { $0[band] }, computed: computed.map { $0[band] })
                    } label: {
                        Text(DonneesText.capitalized(EchAvailabilityRules.bands[band].name))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pltTap)
                    .accessibilityLabel("Toute la semaine, \(EchAvailabilityRules.bands[band].name)")
                    .accessibilityHint("Change les sept réponses")
                }
            }
            ForEach(statuses.indices, id: \.self) { i in
                dayRow(days[i], row: statuses[i], computed: computed[i])
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: sweeps)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .modifier(PLTGroupBackground(color: palette.surface))
    }

    private func dayRow(_ day: Date, row: [EchAvailability], computed: [EchAvailability]) -> some View {
        // En très grand texte, la date passe au-dessus : dans sa colonne, elle se couperait en deux.
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        let date: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs))
            : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            Button {
                sweep(row.indices.map { (day, $0) }, shown: row, computed: computed)
            } label: {
                date {
                    Text(String(DonneesText.dayTitle(day, calendar: Calendar.current).prefix(3)).uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    Text("\(Calendar.current.component(.day, from: day))")
                        .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                }
                .frame(width: typeSize.isAccessibilitySize ? nil : 44)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("\(DonneesText.dayTitle(day, calendar: Calendar.current)), toute la journée")
            .accessibilityHint("Change les trois réponses")
            HStack(spacing: Theme.Spacing.s) {
                ForEach(row.indices, id: \.self) { band in
                    cell(day, band: band, status: row[band])
                }
            }
        }
    }

    private func cell(_ day: Date, band: Int, status: EchAvailability) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { overrides[EchAvailabilityRules.key(day: day, band: band, calendar: Calendar.current)] = status.next }
            storeOverrides()
        } label: {
            VStack(spacing: Theme.Spacing.xxs) {
                Image(systemName: symbol(status)).font(.subheadline.weight(.bold)).contentTransition(.symbolEffect(.replace))
                Text(status.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(ink(status))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(fill(status), in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
        }
        .buttonStyle(.pltTap)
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
