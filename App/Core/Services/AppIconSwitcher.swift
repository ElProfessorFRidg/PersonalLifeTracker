import UIKit

/// Lit et change l'icône de l'app. iOS prévient lui-même du changement.
@MainActor
enum AppIconSwitcher {
    static var isSupported: Bool { return UIApplication.shared.supportsAlternateIcons }

    /// Demandée une seule fois à iOS : la relire pendant un changement bloque l'écran jusqu'à ce qu'il soit fini.
    private static var known: AppIconChoice? = nil

    static var current: AppIconChoice {
        if let known = known { return known }
        let read: AppIconChoice = AppIconChoice.matching(alternateName: UIApplication.shared.alternateIconName)
        known = read
        return read
    }

    static func apply(_ choice: AppIconChoice) async throws {
        let previous: AppIconChoice = current
        if choice == previous { return }
        known = choice
        do {
            try await UIApplication.shared.setAlternateIconName(choice.alternateName)
        } catch {
            known = previous
            throw error
        }
    }
}
