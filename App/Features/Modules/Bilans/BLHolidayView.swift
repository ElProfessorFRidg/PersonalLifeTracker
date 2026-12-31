import SwiftUI

/// Onglet Fériés : le prochain, ceux de l'année, les ponts.
struct BLHolidayView<Top: View>: View {
    private struct Pont: Identifiable {
        let id: Date
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsPast: Bool = false
    @State private var pont: Pont? = nil
    @State private var toLog: ClosedHoliday? = nil
    @Environment(\.modelContext) private var context
    /// Gardé tel quel après ta réponse : le rideau reste baissé sous tes yeux.
    @State private var closed: [ClosedHoliday]? = nil
    @Environment(ModuleStore.self) private var modules
    private let top: Top

    /// `top` : le choix de la page, au-dessus du chiffre.
    init(@ViewBuilder top: () -> Top) { self.top = top() }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
                .onAppear {
                    if modules.isActive("holiday_outlook") { schedule(facts) }
                    if closed == nil {
                        let worked: Set<String> = HolidayWorkedAnswers.load()
                        closed = ClosedHolidays.find(facts: facts, now: Date(), calendar: Calendar.current).filter { !worked.contains(HolidayWorkedAnswers.id($0.day)) }
                    }
                }
                .sheet(item: $toLog) { (holiday: ClosedHoliday) in
                    SessionAjoutView(plannedShift: holiday.shiftID.flatMap { PlanningActions.shift($0, context: context) },
                                     suggestedInterval: DateInterval(start: holiday.start, end: holiday.end))
                }
                .sheet(item: $pont) { (p: Pont) in CongesEditSheet(entry: nil, defaultDay: p.id) }
        }
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: Date())
        let year: Int = calendar.component(.year, from: today)
        let current: [BLHoliday] = BilansStats.holidays(year: year, calendar: calendar)
        let coming: [BLHoliday] = current.filter { $0.date >= today }
        let past: [BLHoliday] = current.filter { $0.date < today }
        let nextYear: [BLHoliday] = BilansStats.holidays(year: year + 1, calendar: calendar)
        let next: BLHoliday? = coming.first ?? nextYear.first
        FonctionPage(title: "Vacances et fériés", hero: {
            top
            HStack(spacing: Theme.Spacing.s) {
                ReponseHero(label: next?.name ?? "Prochain férié", value: next.map { countdown($0.date, today: today) } ?? "Aucun",
                            note: next.map { Formatting.dayTitle($0.date, calendar: calendar) })
                    .frame(maxWidth: .infinity, alignment: .leading)
                // En très grand texte, le nombre prend toute la largeur.
                if !typeSize.isAccessibilitySize, let kind = next.flatMap({ FeastKind.named($0.name) }) { FeastObject(kind: kind, side: 124) }
            }
        }, content: {
            ForEach(closed ?? []) { (holiday: ClosedHoliday) in ClosedHolidayCard(holiday: holiday, onWorked: { worked(holiday) }) }
            if !coming.isEmpty { section(year, coming, facts) }
            section(year + 1, nextYear, facts)
            if !past.isEmpty {
                DisclosureGroup("Déjà passés (\(past.count))", isExpanded: $showsPast) {
                    group(past, facts)
                }
            }
            PLTCard {
                Toggle("Me prévenir avant un férié", isOn: reminder(facts)).frame(minHeight: 44)
            }
            if modules.isActive("holiday_outlook") {
                NotificationAccessBanner(title: "Le rappel d'avant férié ne sonnera pas", isOptional: true, onGranted: { schedule(facts) })
            }
            CTNote(text: "Hors Alsace-Moselle et outre-mer.")
        })
    }

    private func reminder(_ facts: AppFacts) -> Binding<Bool> {
        return Binding<Bool>(get: { modules.isActive("holiday_outlook") }, set: { (on: Bool) in
            modules.setEnabled("holiday_outlook", on)
            if on {
                ModulePermissions.ask(for: "holiday_outlook")
                schedule(facts)
            }
        })
    }

    private func worked(_ holiday: ClosedHoliday) {
        HolidayWorkedAnswers.add(holiday.day)
        withAnimation(.snappy) { closed?.removeAll { $0.id == holiday.id } }
        // Pas encore fini : la détection s'en charge.
        if holiday.end <= Date() { toLog = holiday }
    }

    @ViewBuilder
    private func section(_ year: Int, _ list: [BLHoliday], _ facts: AppFacts) -> some View {
        let days: [[Bool]] = HolidayWeekView.days(list, calendar: Calendar.current)
        // Deux ou trois fériés se lisent très bien dans la liste.
        let isDrawn: Bool = list.count > 3
        PLTSectionHeader(title: String(year), value: isDrawn ? "\(HolidayWeekView.inWeek(days)) en semaine" : nil)
        if isDrawn { PLTCard { HolidayWeekView(days: days) } }
        group(list, facts)
    }

    private func countdown(_ date: Date, today: Date) -> String {
        let left: Int = Calendar.current.dateComponents([.day], from: today, to: date).day ?? 0
        if left <= 0 { return "Aujourd'hui" }
        return left == 1 ? "Demain" : "\(left) jours"
    }

    private func group(_ list: [BLHoliday], _ facts: AppFacts) -> some View {
        PLTListGroup {
            ForEach(list) { h in
                let bridge: Date? = openBridge(h, facts)
                PLTRow(title: h.name, subtitle: detail(h, facts),
                       value: DonneesText.ordinal(Formatting.formatter("EEE d MMM", calendar: Calendar.current).string(from: h.date)),
                       showsSeparator: bridge == nil && h.id != list.last?.id)
                if let day = bridge {
                    PLTRow(symbol: "plus", title: "Faire le pont", subtitle: DonneesText.capitalized(DonneesText.dayTitle(day, calendar: Calendar.current)),
                           showsSeparator: h.id != list.last?.id) { pont = Pont(id: day) }
                }
            }
        }
    }

    /// Le jour à poser pour faire le pont, s'il est à venir et pas déjà posé.
    private func openBridge(_ h: BLHoliday, _ facts: AppFacts) -> Date? {
        let calendar: Calendar = Calendar.current
        guard let day = BilansStats.bridge(for: h.date, calendar: calendar), day > Date(),
              !facts.leaves.contains(where: { $0.startDay <= day && $0.endDay >= day }) else { return nil }
        return day
    }

    private func detail(_ h: BLHoliday, _ facts: AppFacts) -> String? {
        let calendar: Calendar = Calendar.current
        let isPast: Bool = h.date < calendar.startOfDay(for: Date())
        var parts: [String] = []
        if facts.leaves.contains(where: { $0.kind == LeaveKindChoice.holiday.rawValue && calendar.isDate($0.startDay, inSameDayAs: h.date) }) {
            parts.append("Fermé, payé.")
        } else if isPast {
            let minutes: Int = facts.minutes(in: FactPeriods.day(h.date, calendar: calendar), activity: .work, now: Date(), calendar: calendar)
            if minutes > 0 { parts.append("\(Formatting.duration(minutes: minutes)) de taf.") }
        } else {
            if let text = planned(h, facts) { parts.append(text) }
        }
        if let text = history(h, facts) { parts.append(text) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private func planned(_ h: BLHoliday, _ facts: AppFacts) -> String? {
        let calendar: Calendar = Calendar.current
        let day: DateInterval = FactPeriods.day(h.date, calendar: calendar)
        if let s = facts.withoutLeaveShifts(calendar: calendar).shifts(in: day, activity: .work).first {
            return "Prévu au taf de \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(s.end, calendar: calendar))."
        }
        return nil
    }

    /// Ce que tu as fait ce même férié les années d'avant.
    private func history(_ h: BLHoliday, _ facts: AppFacts) -> String? {
        let calendar: Calendar = Calendar.current
        let year: Int = calendar.component(.year, from: h.date)
        var parts: [String] = []
        for past in [year - 1, year - 2] {
            guard let same = BilansStats.holidays(year: past, calendar: calendar).first(where: { $0.name == h.name }) else { continue }
            let minutes: Int = facts.minutes(in: FactPeriods.day(same.date, calendar: calendar), activity: .work, now: Date(), calendar: calendar)
            if minutes > 0 { parts.append("En \(past) : \(Formatting.duration(minutes: minutes)) de taf.") }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func schedule(_ facts: AppFacts) {
        Task { await ModuleReminderSync.holidays(facts: facts) }
    }
}
