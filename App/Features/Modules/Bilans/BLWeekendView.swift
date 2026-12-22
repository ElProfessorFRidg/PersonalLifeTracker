import SwiftUI

struct BLWeekendView: View {
    @Environment(\.palette) private var palette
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
        if block.isEmpty {
            CTNote(text: "Aucun jour choisi.")
        } else {
            PLTListGroup {
                ForEach(block, id: \.self) { day in
                    PLTRow(title: Formatting.dayTitle(day, calendar: calendar), subtitle: detail(day, facts), showsSeparator: day != block.last)
                }
            }
        }
        if let rest = BilansStats.remainingQuota(facts: facts, now: Date(), calendar: calendar) {
            StatTile(label: "Reste à faire cette semaine", value: Formatting.duration(minutes: rest),
                     note: "Hors créneaux à venir", tone: .work)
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
        if parts.isEmpty { return facts.shifts.isEmpty ? "Pas de planning" : "Rien de prévu" }
        return parts.joined(separator: ", ")
    }

    private var settingsCard: some View {
        PLTCard {
            Text("Ma fin de semaine").font(.headline)
            HStack(spacing: 0) {
                ForEach(1...7, id: \.self) { index in
                    dayPill(index)
                }
            }
            PLTStepperRow("Rappel la veille", valueText: "\(hour) h", value: $hour, in: 8...21)
        }
    }

    private func dayPill(_ index: Int) -> some View {
        let isOn: Bool = selected.contains(index)
        return Button { toggle(index) } label: {
            Text(BilansStats.weekdayInitials[index - 1])
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOn ? palette.accentOn : palette.textPrimary)
                .frame(width: 36, height: 36)
                .background(isOn ? palette.accent : palette.fill, in: Circle())
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BilansStats.weekdayNames[index - 1].capitalized)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func toggle(_ index: Int) {
        var set: Set<Int> = selected
        if set.contains(index) { set.remove(index) } else { set.insert(index) }
        daysRaw = set.sorted().map(String.init).joined()
    }

    private func schedule() {
        Task { await ModuleReminderSync.weekend() }
    }
}
