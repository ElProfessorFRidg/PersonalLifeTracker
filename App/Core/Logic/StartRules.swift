import Foundation

/// Lieu proposé au démarrage d'une session. Pur.
enum StartRules {
    /// Un lieu de courses où l'utilisateur travaille aussi se propose pour le taf.
    static func accepts(type: PlaceType, alsoWorksHere: Bool, activity: ActivityType) -> Bool {
        if type.defaultActivity == activity { return true }
        return activity == .work && type == .courses && alsoWorksHere
    }

    /// Le dernier lieu utilisé s'il convient encore, sinon le seul possible. nil s'il y en a plusieurs : on ne devine pas.
    static func place(last: UUID?, candidates: [UUID]) -> UUID? {
        if let known = last, candidates.contains(known) { return known }
        return candidates.count == 1 ? candidates.first : nil
    }
}
