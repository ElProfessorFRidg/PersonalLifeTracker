import Observation
import UIKit

/// L'icône de l'app : lue une seule fois au premier accès, puis suivie ici.
/// Relire `alternateIconName` pendant un changement bloque le fil principal jusqu'à la réponse d'iOS : l'app se fige.
@MainActor
@Observable
final class AppIconSwitcher {
    static let shared: AppIconSwitcher = AppIconSwitcher(
        isSupported: UIApplication.shared.supportsAlternateIcons,
        name: UIApplication.shared.alternateIconName,
        write: { (name: String?) in try await UIApplication.shared.setAlternateIconName(name) }
    )

    let isSupported: Bool
    private(set) var current: AppIconChoice
    private(set) var isChanging: Bool = false
    private let write: @MainActor (String?) async throws -> Void

    init(isSupported: Bool, name: String?, write: @escaping @MainActor (String?) async throws -> Void) {
        self.isSupported = isSupported
        self.current = AppIconChoice.matching(alternateName: name)
        self.write = write
    }

    /// Le choix s'affiche tout de suite. Si iOS refuse, l'ancien revient. Un seul changement à la fois.
    func apply(_ choice: AppIconChoice) async throws {
        if choice == current || isChanging { return }
        let previous: AppIconChoice = current
        current = choice
        isChanging = true
        defer { isChanging = false }
        do {
            try await write(choice.alternateName)
        } catch {
            current = previous
            throw error
        }
    }
}
