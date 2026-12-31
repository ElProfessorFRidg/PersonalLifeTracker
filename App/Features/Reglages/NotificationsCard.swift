import SwiftUI
import UserNotifications

/// État des notifications : lu sans rien demander, demandé seulement quand l'utilisateur touche un bouton.
enum NotificationGate {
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
    static let hiddenKey: String = "plt.notifications.bannerHidden"

    var title: String = "Aucun rappel ne sonnera"
    /// Un écran qui rappelle de lui-même : tu peux t'en passer. Faux pour un rappel que tu as allumé, qui doit dire qu'il ne sonnera pas.
    var isOptional: Bool = false
    var onGranted: () -> Void = {}

    @Environment(\.scenePhase) private var scenePhase
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(NotificationAccessBanner.hiddenKey) private var isHidden: Bool = false
    @State private var status: UNAuthorizationStatus? = nil

    var body: some View {
        Group {
            if let status, !NotificationGate.allows(status), !(isOptional && isHidden) {
                PLTBanner(kind: .warning,
                          title: title,
                          actionTitle: status == .notDetermined ? "Autoriser les notifications" : "Réglages de l'iPhone",
                          onClose: isOptional ? { hide() } : nil,
                          action: { repair() })
            } else {
                // Une vue toujours présente : sans elle, la lecture de l'état ne partirait jamais.
                Color.clear.frame(height: 0)
            }
        }
        .task(id: scenePhase) { await refresh() }
    }

    /// Fermé une fois, fermé sur tous les écrans qui rappellent d'eux-mêmes.
    private func hide() {
        withAnimation(.snappy) { isHidden = true }
        undoCenter?.register(message: "Bandeau masqué partout") {
            UserDefaults.standard.set(false, forKey: NotificationAccessBanner.hiddenKey)
        }
    }

    private func refresh() async {
        let before: UNAuthorizationStatus? = status
        let now: UNAuthorizationStatus = await NotificationGate.status()
        status = now
        // Autorisées puis coupées plus tard : le bandeau a de nouveau quelque chose à dire.
        if isHidden && NotificationGate.allows(now) { isHidden = false }
        if let before, !NotificationGate.allows(before), NotificationGate.allows(now) { onGranted() }
    }

    private func repair() {
        Task { @MainActor in
            let now: UNAuthorizationStatus = await NotificationGate.repair()
            status = now
            if NotificationGate.allows(now) { onGranted() }
        }
    }
}

/// Interrupteur d'un rappel. L'allumer ouvre directement la fenêtre d'iOS ; un refus se voit dessous, avec le bouton qui le répare.
struct ReminderToggle: View {
    private let title: String
    @Binding private var isOn: Bool
    /// Faux quand plusieurs interrupteurs partagent un seul bandeau.
    private let showsBanner: Bool
    private let onGranted: () -> Void
    /// Change après la réponse à la fenêtre d'iOS, pour relire l'état.
    @State private var answers: Int = 0

    init(_ title: String, isOn: Binding<Bool>, showsBanner: Bool = true, onGranted: @escaping () -> Void = {}) {
        self.title = title
        self.showsBanner = showsBanner
        self._isOn = isOn
        self.onGranted = onGranted
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .frame(minHeight: 44)
            .onChange(of: isOn) { if isOn { ask() } }
        if isOn && showsBanner {
            NotificationAccessBanner(onGranted: onGranted)
                .id(answers)
        }
    }

    private func ask() {
        Task { @MainActor in
            guard await NotificationGate.status() == .notDetermined else { return }
            let status: UNAuthorizationStatus = await NotificationGate.repair()
            answers += 1
            if NotificationGate.allows(status) { onGranted() }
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
        case .notDetermined: return "À donner"
        @unknown default: return "Inconnu"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Notifications")
            PLTListGroup {
                PLTRow(symbol: "bell.fill",
                       title: status == .denied ? "Réglages de l'iPhone" : "Autorisation",
                       value: statusText,
                       showsChevron: true,
                       action: { repair() })
                NavigationLink {
                    PLTLazyScreen { ModuleScreenHost(moduleID: "smart_notifications") }
                } label: {
                    PLTRow(symbol: "slider.horizontal.3", title: "Lesquelles et quand", showsChevron: true)
                }
                .buttonStyle(.pltRow)
                PLTRow(symbol: "bell.badge",
                       title: "Tester une notification",
                       subtitle: result,
                       showsSeparator: false,
                       action: { test() })
            }
        }
        .task(id: scenePhase) {
            status = await NotificationGate.status()
        }
    }

    private func repair() {
        Task { @MainActor in
            // Déjà autorisées : la ligne mène aux Réglages, pour le son et les bannières.
            status = await NotificationGate.repair()
            onChange()
        }
    }

    private func test() {
        Task { @MainActor in
            var now: UNAuthorizationStatus = await NotificationGate.status()
            if now == .notDetermined { now = await NotificationGate.repair() }
            status = now
            onChange()
            if !NotificationGate.allows(now) {
                result = "Autorise d'abord les notifications"
                return
            }
            result = await NotificationGate.sendTest() ? "Envoyée, elle arrive dans 3 s" : "Pas envoyée, réessaie"
        }
    }
}
