import Foundation

/// Une minute pour souffler : six respirations, cinq secondes pour inspirer, cinq pour expirer. Pur.
enum Breath {
    static let half: Double = 5
    static let count: Int = 6
    static var length: Double { return half * 2 * Double(count) }

    struct Moment: Equatable {
        /// 0 vide, 1 plein.
        let fill: Double
        let isIn: Bool
        /// Respirations qui restent, celle en cours comprise.
        let left: Int
    }

    /// Nil une fois la minute passée.
    static func moment(_ seconds: Double) -> Moment? {
        guard seconds < length else { return nil }
        let t: Double = max(0, seconds)
        let cycle: Int = Int(t / (half * 2))
        let inside: Double = t - Double(cycle) * half * 2
        let isIn: Bool = inside < half
        let part: Double = isIn ? inside / half : 1 - (inside - half) / half
        return Moment(fill: 0.5 - 0.5 * cos(.pi * part), isIn: isIn, left: count - cycle)
    }
}
