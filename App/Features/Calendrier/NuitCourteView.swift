import SwiftUI

/// Alerte nuit courte (section 33) : la prochaine nuit, puis les réglages.
struct NuitCourteView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette

    @State private var threshold: Int = ShortNightSettings().thresholdMinutes
    @State private var notifyEnabled: Bool = ShortNightSettings().notifyEnabled
    /// Change après la réponse à la fenêtre d'iOS, pour reprogrammer l'alerte.
    @State private var permissionVersion: Int = 0
    @State private var showPlanning: Bool = false

    var body: some View {
        FactsReader { (facts: AppFacts) in
            content(facts: facts)
        }
        .navigationDestination(isPresented: $showPlanning) { PlanningJourView(day: Date()) }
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
            hero(upcoming, facts: facts, now: now)
        } content: {
            if let result = upcoming { hours(result) }
            settingsCard
        }
        .task(id: "\(threshold)-\(notifyEnabled)-\(list.count)-\(permissionVersion)") {
            await reschedule(list)
        }
    }

    /// Se préparer et faire le trajet, comme le réveil les compte.
    private func readyMinutes(_ result: ShortNightResult, facts: AppFacts, now: Date) -> Int {
        let prep: Int = WakeAlarmService.store.load(defaultValue: WakeAlarmSettings()).prepMinutes
        let shift: ShiftFact? = ClassDayReader.planned(facts: facts, from: now, days: 14, calendar: Calendar.current).first { $0.start == result.nextStart }
        return prep + (shift.map { WakeAlarmService.minutes(to: $0, facts: facts) } ?? 0)
    }

    @ViewBuilder
    private func hero(_ upcoming: ShortNightResult?, facts: AppFacts, now: Date) -> some View {
        if let result = upcoming {
            let calendar: Calendar = Calendar.current
            let plan: NightPlan? = ShortNightRules.plan(result, readyMinutes: readyMinutes(result, facts: facts, now: now), calendar: calendar)
            NuitCiel(start: result.lastEnd, end: result.nextStart, plan: plan)
            if result.isShort {
                Label("Nuit courte", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(palette.heroOver)
            }
            if let plan = plan, plan.sleepMinutes >= ShortNightRules.wantedSleep {
                PLTHeroFigure(Formatting.clock(plan.bed, calendar: calendar))
                PLTHeroCaption("Au lit, pour 8 h avant de te lever à \(Formatting.clock(plan.wake, calendar: calendar))")
            } else if let plan = plan {
                PLTHeroFigure(Formatting.duration(minutes: plan.sleepMinutes))
                PLTHeroCaption("Pour dormir, au plus. Lever à \(Formatting.clock(plan.wake, calendar: calendar))")
            } else {
                PLTHeroFigure("Grasse mat permise")
            }
        } else {
            PLTEmptyState(symbol: "moon.zzz", title: "Prochaine nuit inconnue", message: "Aucun créneau ni cours à venir.",
                          actionTitle: "Voir le planning", action: { showPlanning = true })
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
