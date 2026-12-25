import SwiftUI

struct BLWeekendView: View {
    @Environment(\.palette) private var palette
    /// Indices des jours (1 lundi ... 7 dimanche) collés en une chaîne.
    @AppStorage("plt.weekend_preview.days") private var daysRaw: String = "67"
    @AppStorage("plt.weekend_preview.hour") private var hour: Int = 18
    @AppStorage("plt.weekend_preview.week") private var showsWeek: Bool = true

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
                .onChange(of: daysRaw) { _, _ in schedule(facts) }
                .onChange(of: hour) { _, _ in schedule(facts) }
                .onChange(of: showsWeek) { _, _ in schedule(facts) }
                .onAppear { schedule(facts) }
        }
    }

    private var selected: Set<Int> {
        return Set(daysRaw.compactMap { $0.wholeNumberValue })
    }

    @ViewBuilder
    private func page(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let block: [Date] = BilansStats.nextBlock(selected: selected, from: Date(), calendar: calendar)
        let planned: Int = plannedMinutes(block, facts)
        FonctionPage(title: "Ta fin de semaine", hero: {
            ReponseHero(label: "Prévu", value: planned == 0 ? "Rien" : Formatting.duration(minutes: planned),
                        note: remaining(facts))
        }, content: {
            NotificationAccessBanner(onGranted: { schedule(facts) })
            if block.isEmpty {
                CTEmpty(symbol: "calendar", title: "Aucun jour choisi", actionTitle: "Choisir samedi et dimanche",
                        action: { daysRaw = "67" })
            } else {
                PLTListGroup {
                    ForEach(block, id: \.self) { day in
                        PlanningJourLien(day: day, title: DonneesText.capitalized(DonneesText.dayTitle(day, calendar: calendar)), subtitle: detail(day, facts),
                                         showsSeparator: day != block.last)
                    }
                }
                if facts.shifts.isEmpty { BLImportPlanningLink() }
            }
        }, settings: {
            settingsCard
        })
    }

    private func remaining(_ facts: AppFacts) -> String? {
        guard let rest = BilansStats.remainingQuota(facts: facts, now: Date(), calendar: Calendar.current) else { return nil }
        return "Contrat : reste \(Formatting.duration(minutes: rest)) cette semaine, hors créneaux à venir"
    }

    /// Un créneau de nuit sur deux jours n'est compté qu'une fois.
    private func plannedMinutes(_ block: [Date], _ facts: AppFacts) -> Int {
        var seen: Set<UUID> = []
        var seconds: TimeInterval = 0
        for day in block {
            for shift in facts.shifts(in: FactPeriods.day(day, calendar: Calendar.current)) where seen.insert(shift.id).inserted {
                seconds += shift.end.timeIntervalSince(shift.start)
            }
        }
        return Int(seconds / 60)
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
            Toggle("Ma semaine, le dimanche", isOn: $showsWeek)
                .frame(minHeight: 44)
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
        .buttonStyle(.pltTap)
        .accessibilityLabel(BilansStats.weekdayNames[index - 1].capitalized)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func toggle(_ index: Int) {
        var set: Set<Int> = selected
        if set.contains(index) { set.remove(index) } else { set.insert(index) }
        daysRaw = set.sorted().map(String.init).joined()
    }

    private func schedule(_ facts: AppFacts) {
        Task { await ModuleReminderSync.weekend(facts: facts) }
    }
}
