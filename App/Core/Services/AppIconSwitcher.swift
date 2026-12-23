import UIKit

/// Lit et change l'icône de l'app. iOS prévient lui-même du changement.
@MainActor
enum AppIconSwitcher {
    static var isSupported: Bool { return UIApplication.shared.supportsAlternateIcons }

    static var current: AppIconChoice {
        return AppIconChoice.matching(alternateName: UIApplication.shared.alternateIconName)
    }

    static func apply(_ choice: AppIconChoice) async throws {
        if UIApplication.shared.alternateIconName == choice.alternateName { return }
        try await UIApplication.shared.setAlternateIconName(choice.alternateName)
    }
}
