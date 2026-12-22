import SwiftUI

/// Alerte nuit courte (section 33) : la prochaine nuit, puis les réglages.
struct NuitCourteView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette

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
            Text("Je compare la fin de ta dernière journée (prévue ou faite) et le début de ton prochain cours ou taf. C'est un maximum de temps pour dormir, pas un conseil de santé. Ce seuil est le tien : il est distinct du repos minimal du droit du travail.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
        .task(id: "\(threshold)-\(notifyEnabled)-\(list.count)") {
            await reschedule(list)
        }
    }

    @ViewBuilder
    private func nightBanner(_ upcoming: ShortNightResult?) -> some View {
        if let result = upcoming {
            PLTBanner(kind: result.isShort ? .warning : .info,
                      title: result.isShort ? "Prochaine nuit courte" : "Prochaine nuit",
                      message: ShortNightRules.message(result, calendar: Calendar.current))
        } else {
            PLTBanner(kind: .info, title: "Je ne sais pas encore",
                      message: "Ajoute des créneaux à ton planning ou des cours à ton emploi du temps.")
        }
    }

    private var settingsCard: some View {
        PLTCard {
            Stepper(value: $threshold,
                    in: ShortNightRules.minThresholdMinutes...ShortNightRules.maxThresholdMinutes,
                    step: 30) {
                Text("Seuil de repos : \(Formatting.duration(minutes: threshold))")
                    .font(.body.monospacedDigit())
            }
            .frame(minHeight: 44)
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
