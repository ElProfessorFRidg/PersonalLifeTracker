import SwiftUI

struct BLWeekendView: View {
    /// Indices des jours (1 lundi ... 7 dimanche) collés en une chaîne.
    @AppStorage("plt.weekend_preview.days") private var daysRaw: String = "67"
    @AppStorage("plt.weekend_preview.hour") private var hour: Int = 18

    var body: some View {
        PLTScreen(title: "Ta fin de semaine") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    content(facts)
                }
            }
            settingsCard
        }
        .onChange(of: daysRaw) { _, _ in schedule() }
        .onChange(of: hour) { _, _ in schedule() }
        .onAppear { schedule() }
    }

    private var selected: Set<Int> {
        return Set(daysRaw.compactMap { $0.wholeNumberValue })
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let block: [Date] = BilansStats.nextBlock(selected: selected, from: Date(), calendar: calendar)
        PLTListGroup {
            ForEach(block, id: \.self) { day in
                PLTRow(symbol: "calendar", title: Formatting.dayTitle(day, calendar: calendar), subtitle: detail(day, facts))
            }
        }
        if facts.shifts.isEmpty {
            CTNote(text: "Je n'ai aucun planning : je ne peux pas dire si ces jours sont libres.")
        }
        if let rest = BilansStats.remainingQuota(facts: facts, now: Date(), calendar: calendar) {
            StatTile(label: "Reste à faire cette semaine", value: Formatting.duration(minutes: rest),
                     note: "Heures faites seulement, hors créneaux à venir", tone: .work)
        }
    }

    private func detail(_ day: Date, _ facts: AppFacts) -> String {
        let calendar: Calendar = Calendar.current
        let shifts: [ShiftFact] = facts.shifts(in: FactPeriods.day(day, calendar: calendar))
        var parts: [String] = shifts.map { (s: ShiftFact) -> String in
            return "\(s.activity.title) \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(s.end, calendar: calendar))"
        }
        let year: Int = calendar.component(.year, from: day)
        if let h = BilansStats.holidays(year: year, calendar: calendar).first(where: { calendar.isDate($0.date, inSameDayAs: day) }) {
            parts.append(h.name)
        }
        return parts.isEmpty ? "Rien de prévu" : parts.joined(separator: ", ")
    }

    private var settingsCard: some View {
        PLTCard {
            Text("Ma fin de semaine").font(.headline)
            ForEach(1...7, id: \.self) { index in
                Toggle(BilansStats.weekdayNames[index - 1].capitalized, isOn: Binding<Bool>(get: { selected.contains(index) }, set: { on in
                    var set: Set<Int> = selected
                    if on { set.insert(index) } else { set.remove(index) }
                    daysRaw = set.sorted().map(String.init).joined()
                }))
            }
            Stepper("Rappel la veille à \(hour) h", value: $hour, in: 8...21)
        }
    }

    private func schedule() {
        let calendar: Calendar = Calendar.current
        var reminders: [ModuleReminder] = []
        let block: [Date] = BilansStats.nextBlock(selected: selected, from: Date().addingTimeInterval(86_400), calendar: calendar)
        if let first = block.first, let eve = calendar.date(byAdding: .day, value: -1, to: first),
           let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: eve) {
            reminders.append(ModuleReminder(key: "eve", date: date, title: "Ta fin de semaine", body: "Regarde ce qui t'attend."))
        }
        Task { await ModuleReminderScheduler.replace(moduleID: "weekend_preview", with: reminders) }
    }
}
