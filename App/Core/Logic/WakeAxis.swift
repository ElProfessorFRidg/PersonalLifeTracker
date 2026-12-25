import Foundation

/// La matinée du réveil sur une ligne : la nuit, se préparer, la route, puis le taf tout à droite.
struct WakeAxis: Equatable {
    /// Minutes montrées en tout.
    let span: Int

    static let prepRange: ClosedRange<Int> = 10...180
    static let step: Int = 5

    /// La nuit garde toujours une place à gauche.
    init(prep: Int, travel: Int) { span = max(0, travel) + (prep <= 90 ? 120 : 200) }

    /// De 0 (à gauche) à 1 (le début du créneau).
    func position(minutesBefore minutes: Int) -> Double {
        return min(1, max(0, 1 - Double(minutes) / Double(span)))
    }

    /// Le réveil glissé de `distance` sur une ligne de `width` : vers la gauche, plus de temps pour se préparer.
    func prep(from start: Int, travel: Int, distance: Double, width: Double) -> Int {
        guard width > 0 else { return start }
        let raw: Double = Double(start) - distance / width * Double(span)
        let rounded: Int = Int((raw / Double(WakeAxis.step)).rounded()) * WakeAxis.step
        let widest: Int = min(WakeAxis.prepRange.upperBound, span - travel - WakeAxis.step)
        return min(widest, max(WakeAxis.prepRange.lowerBound, rounded))
    }
}
