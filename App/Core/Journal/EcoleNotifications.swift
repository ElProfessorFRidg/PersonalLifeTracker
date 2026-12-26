import Foundation
import UserNotifications

/// Demande d'autorisation des notifications, quand l'utilisateur active un rappel.
enum EcoleNotifications {
    static func requestAuthorization() async -> Bool {
        let granted: Bool? = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return granted ?? false
    }
}
