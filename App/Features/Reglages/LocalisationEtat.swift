import SwiftUI

/// Les quatre états de la localisation, avec les mêmes mots dans Réglages, l'onboarding et le diagnostic.
extension LocationAccessLevel {
    var etat: String {
        switch self {
        case .notDetermined: return "Pas demandée"
        case .whenInUse: return "Pendant l'utilisation"
        case .always: return "Toujours"
        case .denied, .restricted: return "Refusée"
        }
    }

    /// Ce que ça change, seulement quand la détection ne marche pas.
    var consequence: String? {
        switch self {
        case .always: return nil
        case .notDetermined: return "Rien n'est détecté."
        case .whenInUse: return "Choisis « Toujours », sinon je rate tes arrivées."
        case .denied, .restricted: return "Choisis « Toujours », ou lance tes sessions à la main."
        }
    }

    var symbole: String {
        switch self {
        case .always: return "checkmark"
        case .notDetermined, .whenInUse: return "location.fill"
        case .denied, .restricted: return "location.slash.fill"
        }
    }

    /// iOS ne montre sa fenêtre qu'une fois : ensuite, tout se passe dans Réglages.
    var bouton: String? {
        switch self {
        case .always: return nil
        case .notDetermined: return "Continuer"
        case .whenInUse, .denied, .restricted: return "Réglages de l'iPhone"
        }
    }
}
