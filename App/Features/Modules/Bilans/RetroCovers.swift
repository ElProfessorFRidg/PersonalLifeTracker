import Foundation
import Observation

/// Les objets tombés au fond des couvertures. La chute se calcule hors de l'écran, une fois par dessin : ouvrir Bilans n'attend plus.
@MainActor
@Observable
final class RetroCovers {
    static let shared: RetroCovers = RetroCovers()

    /// Plus personne n'y touche une fois calculé.
    private struct Settled: @unchecked Sendable {
        let stage: RetroStage
    }

    private var ready: [String: Settled] = [:]
    @ObservationIgnored private var running: Set<String> = []

    var isBusy: Bool { return !running.isEmpty }

    static func key(_ theme: RetroTheme, _ activities: [ActivityType]) -> String { return "\(theme) \(activities)" }

    /// Nil : pas encore calculé.
    func stage(_ key: String) -> RetroStage? { return ready[key]?.stage }

    func prepare(_ theme: RetroTheme, _ activities: [ActivityType], width: Double, height: Double) async {
        let key: String = RetroCovers.key(theme, activities)
        if ready[key] != nil || running.contains(key) { return }
        running.insert(key)
        ready[key] = await Task.detached(priority: .userInitiated) { () -> Settled in
            Settled(stage: RetroStage.settled(RetroPlan.cover(activities, theme: theme, width: width, height: height), theme: theme))
        }.value
        running.remove(key)
    }
}
