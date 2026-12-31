import SwiftUI

/// Module morning_brief (section 87) : la notification du matin et son heure. La journée elle-même se lit dans le Planning.
struct BriefReminderCard: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    let isMuted: Bool
    let onTurnedOn: () -> Void
    @State private var settings: QuoBriefSettings = QuoStores.brief.load(defaultValue: QuoBriefSettings())

    private var isOn: Bool { return modules.isActive("morning_brief") && !isMuted }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            card(facts)
                .onChange(of: settings) { (_: QuoBriefSettings, value: QuoBriefSettings) in
                    QuoStores.brief.save(value)
                    schedule(facts)
                }
        }
    }

    private func card(_ facts: AppFacts) -> some View {
        PLTCard {
            Toggle("Brief du matin", isOn: Binding<Bool>(get: { isOn }, set: { (on: Bool) in
                modules.setEnabled("morning_brief", on)
                if on {
                    onTurnedOn()
                    ModulePermissions.ask(for: "morning_brief")
                }
                schedule(facts)
            }))
            .font(.headline)
            .frame(minHeight: 44)
            if isOn {
                preview(facts)
                times
                Toggle("Sessions à confirmer", isOn: $settings.showsPending)
                    .frame(minHeight: 44)
                Toggle("Taf prévu dans la semaine", isOn: $settings.showsWeekTotal)
                    .frame(minHeight: 44)
            }
        }
    }

    /// Le prochain brief tel qu'il arrivera.
    @ViewBuilder
    private func preview(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        if let next = QuotidienReminders.brief(facts: facts, settings: settings, now: Date(), calendar: calendar).first {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("\(QuoText.sentenceCase(DonneesText.nearDay(next.date, calendar: calendar))) à \(Formatting.clock(next.date, calendar: calendar))")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text(next.body)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("Rien de prévu ces 7 jours")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        }
    }

    @ViewBuilder
    private var times: some View {
        Toggle("Heure automatique", isOn: $settings.isAutomatic)
            .frame(minHeight: 44)
        if settings.isAutomatic {
            PLTStepperRow("Avant ton premier créneau", valueText: Formatting.duration(minutes: settings.leadMinutes),
                          value: $settings.leadMinutes, in: 15...180, step: 15)
            PLTStepperRow("Jamais avant", valueText: Formatting.clock(minutesFromMidnight: settings.earliestMinutes),
                          value: $settings.earliestMinutes, in: 300...600, step: 30)
        } else {
            PLTStepperRow("Tous les jours à", valueText: Formatting.clock(minutesFromMidnight: settings.fixedMinutes),
                          value: $settings.fixedMinutes, in: 300...720, step: 15)
        }
    }

    private func schedule(_ facts: AppFacts) {
        Task { await QuotidienReminders.sync("morning_brief", facts: facts) }
    }
}
