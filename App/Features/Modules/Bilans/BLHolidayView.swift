import SwiftUI

struct BLHolidayView: View {
    @State private var yearOffset: Int = 0

    var body: some View {
        PLTScreen(title: "Jours fériés") {
            Picker("Année", selection: $yearOffset) {
                Text("Cette année").tag(0)
                Text("L'an prochain").tag(1)
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                list(facts)
            }
            CTNote(text: "Les 11 fériés légaux, hors Alsace-Moselle et outre-mer. Majoration et repos : regarde ta convention et ton module Paie.")
        }
        .onAppear { schedule() }
    }

    private var year: Int {
        return Calendar.current.component(.year, from: Date()) + yearOffset
    }

    private func list(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        return ForEach(BilansStats.holidays(year: year, calendar: calendar)) { h in
            PLTCard {
                HStack {
                    Text(h.name).font(.headline)
                    Spacer()
                    Text("\(Formatting.dayTitle(h.date, calendar: calendar))").font(.subheadline)
                }
                CTNote(text: planned(h, facts))
                if let history = history(h, facts) { CTNote(text: history) }
                if let bridge = BilansStats.bridge(for: h.date, calendar: calendar) {
                    CTNote(text: "Pont possible en posant le \(Formatting.dayTitle(bridge, calendar: calendar)).")
                }
            }
        }
    }

    private func planned(_ h: BLHoliday, _ facts: AppFacts) -> String {
        let calendar: Calendar = Calendar.current
        let day: DateInterval = FactPeriods.day(h.date, calendar: calendar)
        if let s = facts.shifts(in: day, activity: .work).first {
            return "Prévu au taf de \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(s.end, calendar: calendar))."
        }
        return "Pas encore de planning pour ce jour."
    }

    /// Ce que tu as fait ce même férié les années d'avant.
    private func history(_ h: BLHoliday, _ facts: AppFacts) -> String? {
        let calendar: Calendar = Calendar.current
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
