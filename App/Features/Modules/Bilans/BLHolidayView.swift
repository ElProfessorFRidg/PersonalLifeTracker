import SwiftUI

struct BLHolidayView: View {
    @State private var showsPast: Bool = false

    var body: some View {
        PLTScreen(title: "Jours fériés") {
            FactsReader { facts in
                content(facts)
            }
            CTNote(text: "Hors Alsace-Moselle et outre-mer.")
        }
        .onAppear { schedule() }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: Date())
        let year: Int = calendar.component(.year, from: today)
        let current: [BLHoliday] = BilansStats.holidays(year: year, calendar: calendar)
        let coming: [BLHoliday] = current.filter { $0.date >= today }
        let past: [BLHoliday] = current.filter { $0.date < today }
        if !coming.isEmpty {
            PLTSectionHeader(title: String(year))
            group(coming, facts)
        }
        PLTSectionHeader(title: String(year + 1))
        group(BilansStats.holidays(year: year + 1, calendar: calendar), facts)
        if !past.isEmpty {
            DisclosureGroup("Déjà passés (\(past.count))", isExpanded: $showsPast) {
                group(past, facts)
            }
        }
    }

    private func group(_ list: [BLHoliday], _ facts: AppFacts) -> some View {
        PLTListGroup {
            ForEach(list) { h in
                PLTRow(title: h.name, subtitle: detail(h, facts),
                       value: Formatting.dayTitle(h.date, calendar: Calendar.current), showsSeparator: h.id != list.last?.id)
            }
        }
    }

    private func detail(_ h: BLHoliday, _ facts: AppFacts) -> String? {
        let calendar: Calendar = Calendar.current
        let isPast: Bool = h.date < calendar.startOfDay(for: Date())
        var parts: [String] = []
        if isPast {
            let minutes: Int = facts.minutes(in: FactPeriods.day(h.date, calendar: calendar), activity: .work, now: Date(), calendar: calendar)
            if minutes > 0 { parts.append("\(Formatting.duration(minutes: minutes)) de taf.") }
        } else {
            if let text = planned(h, facts) { parts.append(text) }
            if let bridge = BilansStats.bridge(for: h.date, calendar: calendar) {
                parts.append("Pont : pose le \(Formatting.dayTitle(bridge, calendar: calendar)).")
            }
        }
        if let text = history(h, facts) { parts.append(text) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private func planned(_ h: BLHoliday, _ facts: AppFacts) -> String? {
        let calendar: Calendar = Calendar.current
        let day: DateInterval = FactPeriods.day(h.date, calendar: calendar)
        if let s = facts.shifts(in: day, activity: .work).first {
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

    private func schedule() {
        Task { await ModuleReminderSync.holidays() }
    }
}
