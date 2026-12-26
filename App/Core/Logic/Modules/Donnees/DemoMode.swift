import Foundation
import Observation

/// Mode démo (module privacy_shield) : l'app affiche une base fictive en mémoire. Jamais gardé d'un lancement à l'autre.
/// À utiliser depuis le fil principal.
@Observable
final class DemoMode {
    static let shared: DemoMode = DemoMode()
    var isOn: Bool = false

    init() {}
}
