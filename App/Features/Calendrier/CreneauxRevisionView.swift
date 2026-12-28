import SwiftUI
import SwiftData

/// Moment de la journée où l'utilisateur veut réviser. Les bornes restent dans les heures calmes de l'app (8 h à 21 h).
enum StudyDayPart: String, CaseIterable, Identifiable {
    case all
    case morning
    case afternoon
    case evening

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .all: return "Tout"
        case .morning: return "Matin"
        case .afternoon: return "Après-midi"
        case .evening: return "Soir"
        }
    }

    var startMinutes: Int {
        switch self {
        case .all, .morning: return StudySlotsRules.defaultDayStartMinutes
        case .afternoon: return 12 * 60
        case .evening: return 18 * 60
        }
    }

    var endMinutes: Int {
        switch self {
        case .all, .evening: return StudySlotsRules.defaultDayEndMinutes
        case .morning: return 12 * 60
        case .afternoon: return 18 * 60
        }
    }
}

/// Créneaux libres de révision (section 34). "Réserver" ajoute un créneau prévu d'activité perso,
/// note "Révision". Aucune culpabilisation : ce sont des idées, pas des devoirs.
struct CreneauxRevisionView: View {
    static let minMinutesKey: String = "plt.study.minMinutes"
    static let perDay: Int = 3
    /// Créneaux posés d'un coup pour une semaine.
    static let perWeek: Int = 3

    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    @State private var minMinutes: Int = CreneauxRevisionView.storedMinMinutes()
    @State private var errorMessage: String? = nil
    @State private var expanded: Set<Date> = []
    @AppStorage("plt.study.dayPart") private var dayPart: StudyDayPart = .all

    private var calendar: Calendar { return Calendar.current }

    static func storedMinMinutes() -> Int {
        let stored: Int = UserDefaults.standard.integer(forKey: minMinutesKey)
        if stored == 0 { return StudySlotsRules.defaultMinMinutes }
        return max(15, min(180, stored))
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let slots: [StudySlot]
        var id: TimeInterval { return day.timeIntervalSince1970 }
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts: facts)
        }
    }

    private func content(facts: AppFacts) -> some View {
        let now: Date = Date()
        let slots: [StudySlot] = computeSlots(facts: facts.withOwnTimes(), now: now)
        let groups: [DayGroup] = group(slots, now: now)
        let first: StudySlot? = slots.first
        return PLTHeroScreen(title: "Créneaux de révision", tone: .neutral) {
            if modules.isActive("exam_mode") && ExamMode.isActive(now: now, calendar: calendar) {
                PLTHeroCaption("Mode examens en cours")
            }
            if let first = first {
                let label: String = StudySlotsRules.dayLabel(calendar.startOfDay(for: first.start), now: now, calendar: calendar)
                PLTHeroFigure(Formatting.duration(minutes: first.minutes))
                PLTHeroCaption("\(DonneesText.capitalized(DonneesText.ordinal(label))), \(PlanningSupport.range(start: first.start, end: first.end))")
                Button("Réserver") { reserve(first) }
                    .buttonStyle(.pltPrimary)
            } else {
                nothing(facts: facts, now: now)
            }
        } content: {
            if let message = errorMessage {
                PLTBanner(kind: .error, title: message)
            }
            if typeSize.isAccessibilitySize {
                settingsCard
                ForEach(groups) { (g: DayGroup) in
                    daySection(g, now: now)
                }
            } else {
                week(facts: facts, slots: slots, now: now)
                settingsCard
            }
        }
    }

    /// Rien d'assez long : la durée ou le moment qui en trouve est à un toucher.
    @ViewBuilder
    private func nothing(facts: AppFacts, now: Date) -> some View {
        let all: AppFacts = facts.withOwnTimes()
        let shorter: Int? = [90, 60, 45, 30, 15].first { $0 < minMinutes && !computeSlots(facts: all, now: now, atLeast: $0).isEmpty }
        if let shorter = shorter {
            PLTEmptyState(symbol: "book", title: "Rien de \(Formatting.duration(minutes: minMinutes)) sur 7 jours",
                          actionTitle: "Voir dès \(Formatting.duration(minutes: shorter))", action: { withAnimation(.snappy) { minMinutes = shorter } })
        } else if dayPart != .all {
            PLTEmptyState(symbol: "book", title: "Aucun créneau libre", actionTitle: "Voir toute la journée", action: { withAnimation(.snappy) { dayPart = .all } })
        } else {
            PLTEmptyState(symbol: "book", title: "Aucun créneau libre sur 7 jours")
        }
    }

    // MARK: Calcul

    private func computeSlots(facts: AppFacts, now: Date, atLeast minutes: Int? = nil) -> [StudySlot] {
        var config = StudySlotConfig()
        config.minMinutes = minutes ?? minMinutes
        config.dayStartMinutes = dayPart.startMinutes
        config.dayEndMinutes = dayPart.endMinutes
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: ecoleActiveIDs(modules),
                                                      from: now, days: config.horizonDays, calendar: calendar)
        var busy: [StudyBusy] = facts.withoutLeaveShifts(calendar: calendar).shifts.map { StudyBusy(start: $0.start, end: $0.end) }
        busy += facts.sessions.map { StudyBusy(start: $0.start, end: $0.end ?? now) }
        busy += LivedShifts.likely(facts, from: now, days: config.horizonDays, now: now, calendar: calendar).map { StudyBusy(start: $0.start, end: $0.end) }
        busy += classes.map { StudyBusy(start: $0.start, end: $0.end) }
        var exams: [StudyExam] = []
        if modules.isActive("exam_mode"), let period = snapshot.examPeriod {
            for e in period.exams where e.start >= now {
                exams.append(StudyExam(title: e.title, start: e.start))
            }
        }
        return StudySlotsRules.slots(now: now, busy: busy, exams: exams, config: config, calendar: calendar)
    }

    private func group(_ slots: [StudySlot], now: Date) -> [DayGroup] {
        var order: [Date] = []
        var byDay: [Date: [StudySlot]] = [:]
        for s in slots {
            let d: Date = calendar.startOfDay(for: s.start)
            if byDay[d] == nil {
                byDay[d] = []
                order.append(d)
            }
            byDay[d]?.append(s)
        }
        var result: [DayGroup] = []
        for d in order {
            result.append(DayGroup(day: d, slots: byDay[d] ?? []))
        }
        return result
    }

    // MARK: Vues

    /// La semaine d'un coup d'œil : les trous se réservent là où ils sont.
    private func week(facts: AppFacts, slots: [StudySlot], now: Date) -> some View {
        let today: Date = calendar.startOfDay(for: now)
        let days: [Date] = (0..<StudySlotsRules.defaultHorizonDays).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let end: Date = calendar.date(byAdding: .day, value: days.count, to: today) ?? now
        let shifts: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.end > today && $0.start < end }
        let reserved: [ShiftFact] = shifts.filter { $0.note == StudySlotsRules.reservedNote }
        let classes: [ClassSlot] = ClassDayReader.classes(facts: facts, from: now, days: days.count, calendar: calendar)
        let taken: [ShiftFact] = shifts.filter { $0.note != StudySlotsRules.reservedNote && $0.activity != .education && $0.end > $0.start }
        var busy: [StudyWeekMap.Busy] = taken.map { StudyWeekMap.Busy(interval: DateInterval(start: $0.start, end: $0.end), tone: $0.activity.tone) }
        busy += classes.map { StudyWeekMap.Busy(interval: DateInterval(start: $0.start, end: $0.end), tone: .study) }
        let plan: [StudySlot] = StudySlotsRules.spread(slots, taken: reserved.map { $0.start }, count: CreneauxRevisionView.perWeek, calendar: calendar)
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PLTCard {
                StudyWeekMap(days: days, busy: busy, free: slots, reserved: reserved, calendar: calendar,
                             reserve: { (slot: StudySlot) in withAnimation(.spring(duration: 0.4, bounce: 0.3)) { reserve(slot) } },
                             release: { (shift: ShiftFact) in withAnimation(.snappy) { release(shift) } })
                    .sensoryFeedback(.impact(weight: .light), trigger: reserved.count)
            }
            if plan.count > 1 {
                Button("En placer \(plan.count) dans ma semaine") { withAnimation(.spring(duration: 0.5, bounce: 0.3)) { place(plan) } }
                    .buttonStyle(.pltSecondary)
            }
        }
    }

    private var settingsCard: some View {
        PLTCard {
            Picker("Moment", selection: $dayPart) {
                ForEach(StudyDayPart.allCases) { (part: StudyDayPart) in
                    Text(part.title).tag(part)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            PLTStepperRow("Durée minimale", valueText: Formatting.duration(minutes: minMinutes), value: $minMinutes, in: 15...180, step: 15)
            .onChange(of: minMinutes) { (_: Int, newValue: Int) in
                UserDefaults.standard.set(newValue, forKey: CreneauxRevisionView.minMinutesKey)
            }
        }
    }

    private func daySection(_ g: DayGroup, now: Date) -> some View {
        let label: String = StudySlotsRules.dayLabel(g.day, now: now, calendar: calendar)
        let tag: String? = dayTag(g.day)
        let shown: [StudySlot] = expanded.contains(g.day) ? g.slots : Array(g.slots.prefix(CreneauxRevisionView.perDay))
        let hidden: Int = g.slots.count - shown.count
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                PLTSectionHeader(title: DonneesText.capitalized(DonneesText.ordinal(label)))
                Spacer(minLength: Theme.Spacing.s)
                if let tag = tag {
                    PLTChip(tag, kind: .neutral)
                }
            }
            PLTListGroup {
                ForEach(shown) { (slot: StudySlot) in
                    slotRow(slot, showsSeparator: hidden > 0 || slot.id != shown.last?.id)
                }
                if hidden > 0 {
                    PLTRow(symbol: "chevron.down", title: "Plus (\(hidden))", showsSeparator: false,
                           action: { expanded.insert(g.day) })
                }
            }
        }
    }

    private func dayTag(_ day: Date) -> String? {
        if let name = SchoolCalendar.holidayName(day, calendar: calendar) { return name }
        if modules.isActive("school_calendar") && SchoolCalendar.isSchoolBreak(day, calendar: calendar) { return "Vacances" }
        return nil
    }

    private func slotRow(_ slot: StudySlot, showsSeparator: Bool) -> some View {
        let start: String = Formatting.clock(slot.start, calendar: calendar)
        let end: String = Formatting.clock(slot.end, calendar: calendar)
        let duration: String = Formatting.duration(minutes: slot.minutes)
        var subtitle: String = duration
        if let hint = StudySlotsRules.examHint(slot) { subtitle += ", " + hint }
        return HStack(spacing: Theme.Spacing.s) {
            PLTRow(title: "\(start) à \(end)",
                   subtitle: subtitle,
                   showsSeparator: false)
            Button("Réserver") { reserve(slot) }
                .buttonStyle(.pltText)
                .fixedSize()
                .padding(.trailing, Theme.Spacing.m)
                .accessibilityLabel("Réserver le créneau de \(start) à \(end)")
        }
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle().fill(palette.separator).frame(height: 0.5).padding(.leading, Theme.Spacing.m)
            }
        }
    }

    /// Rend le créneau, avec de quoi le reprendre.
    private func release(_ shift: ShiftFact) {
        guard SessionControls.acceptsTap() else { return }
        for one in stored([shift.id]) { context.delete(one) }
        context.saveOrReport()
        let ctx: ModelContext = context
        undoCenter?.register(message: "Créneau rendu") {
            ctx.insert(PlannedShift(start: shift.start, end: shift.end, activity: .personal, source: StudySlotsRules.reservedSource, note: StudySlotsRules.reservedNote))
            ctx.saveOrReport()
        }
    }

    private func stored(_ ids: [UUID]) -> [PlannedShift] {
        return (try? context.fetch(FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { ids.contains($0.uid) }))) ?? []
    }

    private func reserve(_ slot: StudySlot) { place([slot]) }

    private func place(_ slots: [StudySlot]) {
        // Le créneau suivant prend sa place sous le doigt : un double toucher n'en réserve qu'un.
        guard SessionControls.acceptsTap() else { return }
        let added: [PlannedShift] = slots.map { (slot: StudySlot) -> PlannedShift in
            PlannedShift(start: slot.start, end: slot.end, activity: .personal, source: StudySlotsRules.reservedSource, note: StudySlotsRules.reservedNote)
        }
        for shift in added { context.insert(shift) }
        do {
            try context.save()
            errorMessage = nil
            let ctx: ModelContext = context
            let ids: [UUID] = added.map { $0.uid }
            undoCenter?.register(message: added.count > 1 ? "\(added.count) créneaux réservés" : "Créneau réservé") {
                // Relu d'abord : il a pu être supprimé depuis le planning.
                let all: [PlannedShift] = (try? ctx.fetch(FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { ids.contains($0.uid) }))) ?? []
                for reserved in all { ctx.delete(reserved) }
                ctx.saveOrReport()
            }
        } catch {
            errorMessage = "Rien de réservé, réessaie."
        }
    }
}
