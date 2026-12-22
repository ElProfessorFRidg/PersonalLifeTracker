import SwiftUI
import UserNotifications

/// État des notifications : lu sans rien demander, demandé seulement quand l'utilisateur touche un bouton.
enum NotificationAccess {
    static func status() async -> UNAuthorizationStatus {
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func allows(_ status: UNAuthorizationStatus) -> Bool {
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    /// Jamais demandé : la fenêtre du système. Déjà refusé : les Réglages, seul endroit qui peut le changer.
    @MainActor
    static func repair() async -> UNAuthorizationStatus {
        let before: UNAuthorizationStatus = await status()
        if before == .notDetermined {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } else {
            PermissionRequester().openSystemSettings()
        }
        return await status()
    }

    /// Une notification dans quelques secondes, pour entendre que ça marche. Faux si elle n'a pas pu être programmée.
    static func sendTest() async -> Bool {
        let content: UNMutableNotificationContent = UNMutableNotificationContent()
        content.title = "Life Tracker"
        content.body = "Les rappels marchent."
        content.sound = UNNotificationSound.default
        let trigger: UNTimeIntervalNotificationTrigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "plt.test", content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }
}

/// Bandeau posé sur une fonction qui prévient : sans autorisation, le rappel ne sonnerait jamais.
struct NotificationAccessBanner: View {
    var title: String = "Aucun rappel ne sonnera"
    var onGranted: () -> Void = {}

    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatus? = nil

    var body: some View {
        Group {
            if let status, !NotificationAccess.allows(status) {
                PLTBanner(kind: .warning,
                          title: title,
                          actionTitle: status == .notDetermined ? "Autoriser les notifications" : "Ouvrir Réglages",
                          action: { repair() })
            } else {
                // Une vue toujours présente : sans elle, la lecture de l'état ne partirait jamais.
                Color.clear.frame(height: 0)
            }
        }
        .task(id: scenePhase) { await refresh() }
    }

    private func refresh() async {
        let before: UNAuthorizationStatus? = status
        let now: UNAuthorizationStatus = await NotificationAccess.status()
        status = now
        if let before, !NotificationAccess.allows(before), NotificationAccess.allows(now) { onGranted() }
    }

    private func repair() {
        Task { @MainActor in
            let now: UNAuthorizationStatus = await NotificationAccess.repair()
            status = now
            if NotificationAccess.allows(now) { onGranted() }
        }
    }
}

/// Réglages : où en sont les notifications, et un bouton pour en recevoir une tout de suite.
struct NotificationsCard: View {
    var onChange: () -> Void = {}

    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var result: String? = nil

    private var statusText: String {
        switch status {
        case .authorized, .ephemeral: return "Autorisées"
        case .provisional: return "En silence"
        case .denied: return "Refusées"
        case .notDetermined: return "À autoriser"
        @unknown default: return "Inconnu"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Notifications")
            PLTListGroup {
                PLTRow(symbol: "bell.fill",
                       title: NotificationAccess.allows(status) ? "État" : (status == .notDetermined ? "Autoriser" : "Ouvrir Réglages"),
                       value: statusText,
                       showsChevron: true,
                       action: { repair() })
                PLTRow(symbol: "bell.badge",
                       title: "Tester une notification",
                       subtitle: result,
                       showsSeparator: false,
                       action: { test() })
            }
        }
        .task(id: scenePhase) {
            status = await NotificationAccess.status()
        }
    }

    private func repair() {
        Task { @MainActor in
            // Déjà autorisées : la ligne mène aux Réglages, pour le son et les bannières.
            status = await NotificationAccess.repair()
            onChange()
        }
    }

    private func test() {
        Task { @MainActor in
            var now: UNAuthorizationStatus = await NotificationAccess.status()
            if now == .notDetermined { now = await NotificationAccess.repair() }
            status = now
            onChange()
            if !NotificationAccess.allows(now) {
                result = "Autorise d'abord les notifications"
                return
            }
            result = await NotificationAccess.sendTest() ? "Envoyée, elle arrive dans 3 s" : "Pas envoyée, réessaie"
        }
    }
}
