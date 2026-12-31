import SwiftUI
import SwiftData

/// Détail d'un jour : total fait contre prévu, rubans, créneaux et congé, conflit à régler.
struct PlanningJourView: View {
    @Environment(ModuleStore.self) private var modules
    @State private var day: Date
    @State private var now: Date = Date()

    init(day: Date) {
        _day = State(initialValue: PlanningSupport.calendar.startOfDay(for: day))
    }

    var body: some View {
        let calendar: Calendar = PlanningSupport.calendar
        return FactsReader { (facts: AppFacts) in
            PlanningDayScreen(facts: facts, data: PlanningWeekData(facts: facts, weekStart: PlanningRules.weekStart(for: day, calendar: calendar),
                                                     active: ecoleActiveIDs(modules), now: max(now, Date()), calendar: calendar),
                              day: $day, refresh: { now = Date() })
        }
    }
}

private struct PlanningDayScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var shifts: [PlannedShift]
    /// Celles du jour, et celle qui tourne encore.
    @Query private var sessions: [WorkSession]

    let facts: AppFacts
    let data: PlanningWeekData
    @Binding var day: Date
    let refresh: () -> Void

    @State private var route: PlanningRoute = PlanningRoute()
    @State private var team: [EchMember] = []

    init(facts: AppFacts, data: PlanningWeekData, day: Binding<Date>, refresh: @escaping () -> Void) {
        self.facts = facts
        self.data = data
        self.refresh = refresh
        _day = day
        let bounds: DateInterval = FactPeriods.day(day.wrappedValue, calendar: PlanningSupport.calendar)
        let to: Date = bounds.end
        let from: Date = bounds.start.addingTimeInterval(-3 * 86_400)
        let after: Date = bounds.end.addingTimeInterval(3 * 86_400)
        // Le jour et ses voisins : le reste des créneaux ne s'affiche pas ici.
        _shifts = Query(filter: #Predicate<PlannedShift> { $0.start > from && $0.start < after }, sort: \PlannedShift.start)
        _sessions = Query(filter: #Predicate<WorkSession> { $0.startDate < to && ($0.startDate > from || $0.endDate == nil) }, sort: \WorkSession.startDate)
    }

    private var calendar: Calendar { return PlanningSupport.calendar }

    private var done: Int { return data.doneMinutes(on: day) }
    private var planned: Int { return data.plannedMinutes(on: day) }

    var body: some View {
        let clash: PlanningClash? = data.clash(on: day)
        return PLTHeroScreen(title: "Jour") {
            hero
        } content: {
            if done > 0 || planned > 0 || !sessionsToday.isEmpty { ribbons }
            if modules.isActive("day_assistant") && day <= data.now { UnusualDaySection(facts: facts, day: day).id("day_assistant") }
            personal
            PlanningDayCard(day: day, data: data, shifts: shifts, sessions: sessions,
                            actions: PlanningDayActions.standard(route: $route, day: day, hasSwaps: modules.isActive("shift_swaps"),
                                                                 context: context, undo: undoCenter))
            if let clash = clash {
                PlanningClashCard(clash: clash, moves: data.moves(for: clash),
                                  apply: { (move: PlanningMove) in PlanningActions.apply(move, to: clash, context: context, undo: undoCenter) },
                                  openAll: { route.sheet = .clash(clash) })
            }
            TeamDayCard(team: team, date: day, mine: ownWork, showsEveryone: true, offersImport: true)
            tools
        } bar: {
            if clash == nil {
                Button("Ajouter un créneau") { route.sheet = .add(day, isPicked: true) }.buttonStyle(.pltPrimary)
            } else {
                Button("Ajouter un créneau") { route.sheet = .add(day, isPicked: true) }.buttonStyle(.pltSecondary)
            }
        }
        .modifier(PlanningSheetHost(route: $route, facts: facts, now: data.now,
                                    horizon: { PlanningHorizonData(facts: facts, active: planningActiveIDs(modules), now: data.now, calendar: calendar) },
                                    moves: { (clash: PlanningClash) in data.moves(for: clash) }, show: { (saved: Date) in day = calendar.startOfDay(for: saved) },
                                    refresh: refresh))
        .onAppear { team = TeamImport.known(modules) }
    }

    /// Tes heures prévues, sinon celles que tu as faites sans planning.
    private var ownWork: [ShiftFact] {
        let planned: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }
        if !planned.isEmpty { return planned }
        return sessions.filter { $0.activity == .work && calendar.isDate($0.startDate, inSameDayAs: day) }
            .map { ShiftFact(start: $0.startDate, end: $0.endDate ?? max(data.now, $0.startDate)) }
    }

    /// Leçon de conduite, jour J : à ce jour-là, avec leur écran.
    @ViewBuilder
    private var personal: some View {
        let items: [PlanningPersonal] = PlanningPersonal.load(active: modules.enabledIDs, facts: facts, calendar: calendar)
            .filter { calendar.isDate($0.start, inSameDayAs: day) }
        if !items.isEmpty {
            PLTListGroup {
                ForEach(items) { (item: PlanningPersonal) in
                    NavigationLink { ModuleScreenHost(moduleID: item.moduleID) } label: {
                        PLTRow(symbol: item.symbol, title: item.title, value: item.end.map { PlanningSupport.range(start: item.start, end: $0) },
                               showsChevron: true, showsSeparator: item.id != items.last?.id)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    @ViewBuilder
    private var tools: some View {
        let today: Date = calendar.startOfDay(for: data.now)
        if day < today {
            ToolGroup(spot: .pastDay, screens: ["day_replay": { AnyView(BLReplayView(day: day)) }])
        } else if day > today {
            ToolGroup(spot: .comingDay, names: ["blocked_periods": "Bloquer ce jour"], screens: ["blocked_periods": { AnyView(BusyTimesView(day: day)) }])
        }
    }

    // MARK: Tête

    private var hero: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.s) {
                Text(DonneesText.capitalized(DonneesText.dayTitle(day, calendar: calendar)))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(palette.heroOn)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                arrow("chevron.left", label: "Jour précédent", by: -1)
                arrow("chevron.right", label: "Jour suivant", by: 1)
            }
            figures
            let marks: [String] = [SchoolCalendar.holidayName(day, calendar: calendar), isBlocked ? "Bloqué" : nil].compactMap { $0 }
            if !marks.isEmpty { PLTHeroCaption(marks.joined(separator: ", ")) }
        }
    }

    /// Une période bloquée touche ce jour (section 114).
    private var isBlocked: Bool {
        let blocks: [HorBlock] = HorStores.activeBlocks(modules.isActive("blocked_periods"))
        let start: Date = calendar.startOfDay(for: day)
        return !HorBlockedRules.blocks(blocks, touching: start, end: PlanningSupport.nextDay(start), hardOnly: false, calendar: calendar).isEmpty
    }

    /// Fait contre prévu. Aujourd'hui, tant qu'il reste du prévu, l'écart n'a pas encore de sens.
    @ViewBuilder
    private var figures: some View {
        let today: Date = calendar.startOfDay(for: data.now)
        let left: Int = day == today ? data.plannedMinutes(on: day, from: data.now) : 0
        if done == 0 && planned == 0 {
            PLTHeroFigure(day < today ? "Rien de noté" : "Rien de prévu")
        } else if done == 0 && day >= today {
            PLTHeroFigure(Formatting.duration(minutes: planned), suffix: "prévu")
        } else if planned == 0 {
            PLTHeroFigure(Formatting.duration(minutes: done), suffix: "fait")
            PLTHeroCaption("Rien de prévu")
        } else {
            PLTHeroFigure(Formatting.duration(minutes: done), suffix: "/ \(Formatting.duration(minutes: planned)) prévu")
            PLTHeroCaption(left > 0 ? "Encore \(DonneesText.glued(Formatting.duration(minutes: left))) prévu" : PlanningSupport.differenceText(minutes: done - planned))
        }
    }

    private func arrow(_ symbol: String, label: String, by delta: Int) -> some View {
        Button(action: { day = calendar.date(byAdding: .day, value: delta, to: day) ?? day }) {
            PLTHeroIcon(systemName: symbol)
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(label)
    }

    private var sessionsToday: [WorkSession] {
        return sessions.filter { calendar.isDate($0.startDate, inSameDayAs: day) }
    }

    // MARK: Rubans

    private var ribbons: some View {
        let plannedInputs: [DayTimelineInput] = data.busy.map { (b: PlanningBusy) -> DayTimelineInput in
            DayTimelineInput(start: b.start, end: b.end, activity: b.activity, isDoubt: false)
        }
        let plannedSegments: [DaySegment] = DayTimeline.segments(day: day, inputs: plannedInputs, now: data.now, calendar: calendar)
        let realSegments: [DaySegment] = DayTimeline.segments(day: day, inputs: sessions.map { $0.timelineInput }, now: data.now, calendar: calendar)
        let range: HourRange = DayTimeline.visibleRange(segments: plannedSegments + realSegments)
        let nowHour: Double? = DayTimeline.nowHour(day: day, now: data.now, calendar: calendar)
        // Un jour pas encore commencé n'a pas de « Réel » : une barre vide n'apprend rien.
        let hasBegun: Bool = day <= data.now
        return PLTCard {
            Text("Prévu")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            HourRibbon(segments: plannedSegments, range: range, nowHour: nowHour,
                       summary: "Prévu. " + DayTimeline.summary(segments: plannedSegments))
            if hasBegun {
                Text("Réel")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.top, Theme.Spacing.xs)
                HourRibbon(segments: realSegments, range: range, nowHour: nowHour,
                           summary: "Réel. " + DayTimeline.summary(segments: realSegments))
            }
        }
    }
}
