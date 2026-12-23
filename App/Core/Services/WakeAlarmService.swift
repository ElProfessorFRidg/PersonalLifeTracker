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

    /// Trajet et marge jusqu'au lieu du créneau, 0 s'il n'est pas connu.
    static func minutes(to shift: ShiftFact, facts: AppFacts) -> Int {
        guard let place = shift.placeID, let known = facts.place(place), known.type != .domicile else { return 0 }
        let travel: TravelSettings = TravelSettingsStore.shared.settings
        return TravelDepartureRules.minutesCeil(EcoleReminders.offlineSeconds(to: place, places: facts.places, settings: travel)) + travel.marginMinutes
    }

    static func sync(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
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
