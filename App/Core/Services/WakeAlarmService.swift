import Foundation
import SwiftUI
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit
#endif

enum WakeAlarmAccess: Equatable {
    /// Vrai réveil iPhone (iOS 26) : sonne même en silencieux.
    case alarm
    /// Avant iOS 26 : une notification.
    case notification
    case notAsked
    case refused
}

/// Pose les réveils de la semaine. iOS les garde : ils sonnent même app fermée.
@MainActor
enum WakeAlarmService {
    static let moduleID: String = "wake_alarm"
    static let store: JSONFileStore<WakeAlarmSettings> = JSONFileStore(fileName: "module_wake_alarm.json")
    private static let keysKey: String = "plt.wake_alarm.notificationKeys"

    static func alarms(facts: AppFacts, settings: WakeAlarmSettings, now: Date = Date(), calendar: Calendar = Calendar.current) -> [WakeAlarm] {
        if VacationPauseStore().isPaused(now: now) { return [] }
        return WakeAlarmRules.alarms(shifts: ClassDayReader.planned(facts: facts, from: now, days: WakeAlarmRules.days, calendar: calendar),
                                     leaves: facts.leaves, settings: settings, now: now, calendar: calendar) { minutes(to: $0, facts: facts) }
    }

    /// Trajet depuis le domicile jusqu'au lieu du créneau. Nil si le lieu n'est pas connu.
    static func trip(to shift: ShiftFact, facts: AppFacts) -> TravelEstimate? {
        guard let place = shift.placeID, let known = facts.place(place), known.type != .domicile else { return nil }
        return HomeTravel.estimate(to: place, arrival: shift.start, places: facts.places, settings: TravelSettingsStore.shared.settings)
    }

    /// La nuit qui vient : le coucher et le lever, trajet et préparation comptés. Nil si rien ne presse le lendemain.
    static func night(facts: AppFacts, now: Date, calendar: Calendar) -> NightPlan? {
        let shifts: [ShiftFact] = ClassDayReader.planned(facts: facts, from: now, days: 14, calendar: calendar)
        let slots: [ShortNightSlot] = (shifts.map { ShortNightSlot(start: $0.start, end: $0.end) }
            + facts.sessions.suffix(3).map { ShortNightSlot(start: $0.start, end: $0.end ?? now) })
        guard let result = ShortNightRules.nextNight(now: now, slots: slots, thresholdMinutes: 0, calendar: calendar),
              let shift = shifts.first(where: { $0.start == result.nextStart }) else { return nil }
        return ShortNightRules.plan(result, readyMinutes: store.load(defaultValue: WakeAlarmSettings()).prepMinutes + minutes(to: shift, facts: facts), calendar: calendar)
    }

    /// Trajet et marge jusqu'au lieu du créneau, 0 s'il n'est pas connu.
    static func minutes(to shift: ShiftFact, facts: AppFacts) -> Int {
        guard let estimate = trip(to: shift, facts: facts) else { return 0 }
        return TravelDepartureRules.minutesCeil(estimate.seconds) + TravelSettingsStore.shared.settings.marginMinutes
    }

    private static var refresh: Task<Void, Never>? = nil

    /// Les réveils sont posés tout de suite avec ce qu'on sait, puis recalés si Plans donne un meilleur trajet.
    static func sync(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        let seen: Int = HomeTravelService.shared.updates
        await post(facts: facts, now: now, calendar: calendar)
        refresh?.cancel()
        guard ModuleFlag.isEnabled(moduleID) else { return }
        refresh = Task { @MainActor in
            let next: [WakeAlarm] = alarms(facts: facts, settings: store.load(defaultValue: WakeAlarmSettings()), now: now, calendar: calendar)
            let arrivals: [(placeUID: UUID, date: Date)] = next.compactMap { (a: WakeAlarm) -> (placeUID: UUID, date: Date)? in
                a.first.placeID.map { ($0, a.first.start) }
            }
            await HomeTravelService.shared.refresh(arrivals, places: facts.places, now: now)
            if HomeTravelService.shared.updates != seen && !Task.isCancelled { await post(facts: facts, now: Date(), calendar: calendar) }
        }
    }

    private static func post(facts: AppFacts, now: Date, calendar: Calendar) async {
        let isOn: Bool = ModuleFlag.isEnabled(moduleID)
        let settings: WakeAlarmSettings = store.load(defaultValue: WakeAlarmSettings())
        let rings: [WakeRing] = isOn
            ? WakeAlarmRules.rings(alarms(facts: facts, settings: settings, now: now, calendar: calendar), ringsTwice: settings.ringsTwice, calendar: calendar)
            : []
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            await setSystemAlarms(rings)
            clearNotifications()
            return
        }
        #endif
        await setNotifications(rings)
    }

    // MARK: Autorisation

    static func access() async -> WakeAlarmAccess {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized: return .alarm
            case .denied: return .refused
            case .notDetermined: return .notAsked
            @unknown default: return .refused
            }
        }
        #endif
        let status: UNAuthorizationStatus = await NotificationGate.status()
        if NotificationGate.allows(status) { return .notification }
        return status == .notDetermined ? .notAsked : .refused
    }

    /// Jamais demandé : la fenêtre d'iOS. Déjà refusé : ses Réglages.
    static func requestAccess() async -> WakeAlarmAccess {
        let before: WakeAlarmAccess = await access()
        if before == .refused {
            PermissionRequester().openSystemSettings()
            return before
        }
        guard before == .notAsked else { return before }
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            _ = try? await AlarmManager.shared.requestAuthorization()
            return await access()
        }
        #endif
        _ = await NotificationGate.repair()
        return await access()
    }

    // MARK: Réveils d'iOS 26

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private static func setSystemAlarms(_ rings: [WakeRing]) async {
        let manager: AlarmManager = AlarmManager.shared
        guard manager.authorizationState == .authorized else { return }
        var kept: Set<UUID> = []
        for alarm in (try? manager.alarms) ?? [] {
            if let wanted = rings.first(where: { $0.id == alarm.id }), case .fixed(let date)? = alarm.schedule,
               abs(date.timeIntervalSince(wanted.date)) < 1 {
                kept.insert(alarm.id)
            } else if alarm.state != .alerting {
                try? manager.cancel(id: alarm.id)
            }
        }
        for ring in rings where !kept.contains(ring.id) {
            let title: LocalizedStringResource = LocalizedStringResource(stringLiteral: ring.title)
            let alert: AlarmPresentation.Alert
            if #available(iOS 26.1, *) {
                alert = AlarmPresentation.Alert(title: title)
            } else {
                alert = AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Arrêter", textColor: .white, systemImageName: "stop.fill"))
            }
            let attributes: AlarmAttributes<WakeAlarmMetadata> = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                                                                metadata: WakeAlarmMetadata(), tintColor: .orange)
            let configuration: AlarmManager.AlarmConfiguration<WakeAlarmMetadata> = AlarmManager.AlarmConfiguration(
                schedule: .fixed(ring.date), attributes: attributes)
            _ = try? await manager.schedule(id: ring.id, configuration: configuration)
        }
    }
    #endif

    // MARK: Avant iOS 26

    private static func clearNotifications(defaults: UserDefaults = UserDefaults.standard) {
        for key in defaults.stringArray(forKey: keysKey) ?? [] { NotificationCoordinator.cancel(moduleID: moduleID, key: key) }
        defaults.removeObject(forKey: keysKey)
    }

    private static func setNotifications(_ rings: [WakeRing]) async {
        clearNotifications()
        guard NotificationGate.allows(await NotificationGate.status()) else { return }
        for ring in rings {
            await NotificationCoordinator.scheduleExact(moduleID: moduleID, key: ring.id.uuidString, at: ring.date, title: "Debout", body: ring.title)
        }
        UserDefaults.standard.set(rings.map { $0.id.uuidString }, forKey: keysKey)
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
nonisolated struct WakeAlarmMetadata: AlarmMetadata {}
#endif
