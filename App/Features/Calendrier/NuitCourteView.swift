import SwiftUI

/// Alerte nuit courte (section 33) : la prochaine nuit, puis les réglages.
struct NuitCourteView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette

    @State private var threshold: Int = ShortNightSettings().thresholdMinutes
    @State private var notifyEnabled: Bool = ShortNightSettings().notifyEnabled
    /// Change après la réponse à la fenêtre d'iOS, pour reprogrammer l'alerte.
    @State private var permissionVersion: Int = 0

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
        return PLTHeroScreen(title: "Alerte nuit courte") {
            hero(upcoming)
        } content: {
            if let result = upcoming { hours(result) }
            settingsCard
        }
        .task(id: "\(threshold)-\(notifyEnabled)-\(list.count)-\(permissionVersion)") {
            await reschedule(list)
        }
    }

    @ViewBuilder
    private func hero(_ upcoming: ShortNightResult?) -> some View {
        if let result = upcoming {
            if result.isShort {
                Label("Nuit courte", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(palette.heroOver)
            }
            if result.restMinutes >= 12 * 60 {
                PLTHeroFigure("Nuit tranquille")
                PLTHeroCaption("Plus de 12 h avant de reprendre")
            } else {
                PLTHeroFigure(Formatting.duration(minutes: result.restMinutes))
                PLTHeroCaption("Pour dormir, au plus")
            }
        } else {
            PLTEmptyState(symbol: "moon.zzz", title: "Prochaine nuit inconnue", message: "Aucun créneau ni cours à venir.")
        }
    }

    private func hours(_ result: ShortNightResult) -> some View {
        PLTCard {
            PLTTwinFigures(left: (label: "Tu finis", value: Formatting.clock(result.lastEnd, calendar: Calendar.current)),
                           right: (label: "Tu reprends", value: Formatting.clock(result.nextStart, calendar: Calendar.current)))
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
            ReminderToggle("Notification la veille à 20:00", isOn: $notifyEnabled, onGranted: { permissionVersion += 1 })
                .onChange(of: notifyEnabled) { (_: Bool, newValue: Bool) in
                    let settings: ShortNightSettings = ShortNightSettings()
                    settings.notifyEnabled = newValue
                }
        }
    }

    private func reschedule(_ list: [ShortNightSlot]) async {
        var reminders: [ModuleReminder] = []
        if notifyEnabled {
            var snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
            snapshot.nightThresholdMinutes = threshold
            reminders = EcoleReminders.shortNights(slots: list, snapshot: snapshot, active: ecoleActiveIDs(modules),
                                                   now: Date(), calendar: Calendar.current)
        }
        await ModuleReminderScheduler.replace(moduleID: "short_night", with: reminders)
    }
}
