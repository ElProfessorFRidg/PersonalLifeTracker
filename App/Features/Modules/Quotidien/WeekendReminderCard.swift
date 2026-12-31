import SwiftUI

/// Rappel de la veille du week-end et de la semaine à venir. Les jours eux-mêmes se lisent dans le Planning.
struct WeekendReminderCard: View {
    @Environment(ModuleStore.self) private var modules
    let isMuted: Bool
    let onTurnedOn: () -> Void
    @Environment(\.palette) private var palette
    /// Indices des jours (1 lundi ... 7 dimanche) collés en une chaîne.
    @AppStorage("plt.weekend_preview.days") private var daysRaw: String = "67"
    @AppStorage("plt.weekend_preview.hour") private var hour: Int = 18
    @AppStorage("plt.weekend_preview.week") private var showsWeek: Bool = true

    var body: some View {
        FactsReader { (facts: AppFacts) in
            settingsCard(facts)
                .onChange(of: daysRaw) { _, _ in schedule(facts) }
                .onChange(of: hour) { _, _ in schedule(facts) }
                .onChange(of: showsWeek) { _, _ in schedule(facts) }
        }
    }

    private var isOn: Bool { return modules.isActive("weekend_preview") && !isMuted }

    private var selected: Set<Int> {
        return Set(daysRaw.compactMap { $0.wholeNumberValue })
    }

    private func settingsCard(_ facts: AppFacts) -> some View {
        PLTCard {
            Toggle("Ce qui t'attend, la veille", isOn: Binding<Bool>(get: { isOn }, set: { (on: Bool) in
                modules.setEnabled("weekend_preview", on)
                if on {
                    onTurnedOn()
                    ModulePermissions.ask(for: "weekend_preview")
                    schedule(facts)
                }
            }))
            .font(.headline)
            .frame(minHeight: 44)
            if isOn {
                HStack(spacing: 0) {
                    ForEach(1...7, id: \.self) { index in
                        dayPill(index)
                    }
                }
                PLTStepperRow("Heure du rappel", valueText: "\(hour) h", value: $hour, in: 8...21)
                Toggle("Ma semaine, le dimanche", isOn: $showsWeek)
                    .frame(minHeight: 44)
            }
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
        if !modules.isActive("weekend_preview") { return }
        Task { await ModuleReminderSync.weekend(facts: facts) }
    }
}
