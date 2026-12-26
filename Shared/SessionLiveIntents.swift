import Foundation
import AppIntents

// Boutons des widgets et de la Live Activity. Compilés dans les deux cibles : un LiveActivityIntent s'exécute dans le processus de l'APP
// (réveillée sans s'ouvrir), qui seule a la base. Le corps est donc vide côté extension (LIFE_TRACKER_WIDGETS).

struct EndSessionLiveIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Terminer la session affichée"
    static var isDiscoverable: Bool = false

    /// Session affichée au moment du dessin : un vieux widget ne doit pas arrêter une autre session.
    @Parameter(title: "Session")
    var sessionID: String

    init() {}

    init(sessionID: String) {
        self.sessionID = sessionID
    }

    func perform() async throws -> some IntentResult {
        #if !LIFE_TRACKER_WIDGETS
        await LiveActivityService.endSession(id: sessionID)
        #endif
        return .result()
    }
}

/// Met en pause la session affichée, ou la reprend.
struct TogglePauseLiveIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause ou reprise de la session affichée"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Session")
    var sessionID: String

    init() {}

    init(sessionID: String) {
        self.sessionID = sessionID
    }

    func perform() async throws -> some IntentResult {
        #if !LIFE_TRACKER_WIDGETS
        await LiveActivityService.togglePause(id: sessionID)
        #endif
        return .result()
    }
}

struct StartSessionLiveIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Démarrer depuis un widget"
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !LIFE_TRACKER_WIDGETS
        await LiveActivityService.startSession()
        #endif
        return .result()
    }
}

/// Bouton du Centre de contrôle : allumé démarre, éteint termine la session en cours.
@available(iOS 18.0, *)
struct ToggleSessionControlIntent: SetValueIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Démarrer ou terminer la session"
    static var isDiscoverable: Bool = false

    @Parameter(title: "En cours")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        #if !LIFE_TRACKER_WIDGETS
        if value {
            await LiveActivityService.startSession()
        } else {
            await LiveActivityService.endRunningSession()
        }
        #endif
        return .result()
    }
}
