import Foundation

/// Dernière Live Activity lancée avec succès, gardée dans UserDefaults.
struct LiveActivityRecord: Codable, Equatable {
    var sessionID: UUID
    var requestedAt: Date
}

enum LiveActivityAction: Equatable {
    case none
    case start
    /// Bientôt 8 h : on en relance une neuve, puis on ferme l'ancienne.
    case renew
    case update
}

/// Règles de la Live Activity. Pures. iOS arrête une Live Activity au bout de 8 h.
enum LiveActivityRules {
    static let systemLimit: TimeInterval = 8 * 3600
    static let renewAfter: TimeInterval = 7 * 3600 + 45 * 60
    static let reminderAfter: TimeInterval = 7 * 3600 + 50 * 60
    static let endedStays: TimeInterval = 5 * 60
    static let toConfirmStays: TimeInterval = 2 * 3600

    /// Que faire pour la session en cours. Sans Live Activity visible mais lancée il y a peu : l'utilisateur l'a balayée, on n'insiste pas.
    static func action(sessionID: UUID, isShown: Bool, contentChanged: Bool, record: LiveActivityRecord?, now: Date) -> LiveActivityAction {
        var isOld: Bool = false
        var isKnown: Bool = false
        if let r = record, r.sessionID == sessionID {
            isKnown = true
            isOld = now.timeIntervalSince(r.requestedAt) >= renewAfter
        }
        if isShown {
            if isOld { return .renew }
            return contentChanged ? .update : .none
        }
        return isKnown && !isOld ? .none : .start
    }

    /// État affiché d'une session. `stoppedByButton` : l'utilisateur vient de la terminer lui-même, rien à confirmer.
    static func state(for s: SessionFact, plannedEnd: Date?, showPlace: Bool, stoppedByButton: Bool,
                      pausedAt: Date? = nil, canPause: Bool = false) -> SessionActivityAttributes.ContentState {
        var phase: SessionActivityAttributes.Phase = .running
        if s.end != nil {
            phase = (s.source == .gps && !s.isConfirmed && !stoppedByButton) ? .toConfirm : .ended
        }
        return SessionActivityAttributes.ContentState(activityRaw: s.activity.rawValue, placeName: showPlace ? s.placeName : nil,
                                                      start: s.start, plannedEnd: plannedEnd, end: s.end, phase: phase,
                                                      pausedAt: phase == .running ? pausedAt : nil, canPause: phase == .running && canPause)
    }
}

/// Réglages du module, lisibles sans vue.
enum LiveActivitySettings {
    static let enabledKey: String = "plt.live_activity_widgets.liveActivity"
    static let showPlaceKey: String = "plt.live_activity_widgets.showPlace"

    static func isEnabled(_ defaults: UserDefaults = UserDefaults.standard) -> Bool {
        return (defaults.object(forKey: enabledKey) as? Bool) ?? true
    }

    static func showsPlace(_ defaults: UserDefaults = UserDefaults.standard) -> Bool {
        return (defaults.object(forKey: showPlaceKey) as? Bool) ?? true
    }
}
