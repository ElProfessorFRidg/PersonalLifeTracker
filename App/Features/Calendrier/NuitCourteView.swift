import SwiftUI

/// Alerte nuit courte (section 33) : la prochaine nuit, puis les réglages.
struct NuitCourteView: View {
    @Environment(ModuleStore.self) private var modules

    @State private var threshold: Int = ShortNightSettings().thresholdMinutes
    @State private var notifyEnabled: Bool = ShortNightSettings().notifyEnabled

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts: facts)
        }
    }

    private func slots(_ facts: AppFacts, now: Date) -> [ShortNightSlot] {
        let calendar: Calendar = Calendar.current
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: ecoleActiveIDs(modules),
                                                      from: now, days: 14, calendar: calendar)
        return EcoleClasses.nightSlots(facts: facts, classes: classes)
    }

    private func content(facts: AppFacts) -> some View {
        let now: Date = Date()
        let list: [ShortNightSlot] = slots(facts, now: now)
        let upcoming: ShortNightResult? = ShortNightRules.nextNight(now: now, slots: list, thresholdMinutes: threshold,
                                                                    calendar: Calendar.current)
        return PLTScreen(title: "Alerte nuit courte") {
            nightBanner(upcoming)
            settingsCard
        }
        .task(id: "\(threshold)-\(notifyEnabled)-\(list.count)") {
            await reschedule(list)
        }
    }

    @ViewBuilder
    private func nightBanner(_ upcoming: ShortNightResult?) -> some View {
        if let result = upcoming {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if result.isShort {
                    PLTBanner(kind: .warning, title: "Nuit courte")
                }
                PLTListGroup {
                    PLTRow(title: "Tu finis", value: Formatting.clock(result.lastEnd, calendar: Calendar.current))
                    PLTRow(title: "Tu reprends", value: Formatting.clock(result.nextStart, calendar: Calendar.current))
                    PLTRow(title: "Pour dormir, au plus", value: DonneesText.glued(Formatting.duration(minutes: result.restMinutes)),
                           showsSeparator: false)
                }
            }
        } else {
            PLTEmptyState(symbol: "moon.zzz", title: "Prochaine nuit inconnue", message: "Aucun créneau ni cours à venir.")
        }
    }

    private var settingsCard: some View {
        PLTCard {
            PLTStepperRow("Me prévenir sous", valueText: Formatting.duration(minutes: threshold), value: $threshold,
                          in: ShortNightRules.minThresholdMinutes...ShortNightRules.maxThresholdMinutes, step: 30)
            .onChange(of: threshold) { (_: Int, newValue: Int) in
                let settings: ShortNightSettings = ShortNightSettings()
                settings.thresholdMinutes = newValue
            }
            Toggle("Notification la veille à 20:00", isOn: $notifyEnabled)
                .frame(minHeight: 44)
                .onChange(of: notifyEnabled) { (_: Bool, newValue: Bool) in
                    let settings: ShortNightSettings = ShortNightSettings()
                    settings.notifyEnabled = newValue
                }
        }
    }

    private func reschedule(_ list: [ShortNightSlot]) async {
        var reminders: [ModuleReminder] = []
        if notifyEnabled {
            _ = await EcoleNotifications.requestAuthorization()
            var snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
            snapshot.nightThresholdMinutes = threshold
            reminders = EcoleReminders.shortNights(slots: list, snapshot: snapshot, active: ecoleActiveIDs(modules),
                                                   now: Date(), calendar: Calendar.current)
        }
        await ModuleReminderScheduler.replace(moduleID: "short_night", with: reminders)
    }
}
