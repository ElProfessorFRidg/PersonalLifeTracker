import Foundation

/// Un jour de congé acquis, dessiné comme un soleil.
struct LeaveSun: Equatable {
    enum State: Equatable {
        case taken
        case planned
        case left
    }

    let state: State
    /// 1 pour un jour entier, moins pour le dernier s'il n'est pas complet.
    let size: Double
}

enum LeaveSuns {
    /// Au-delà, les chiffres suffisent.
    static let limit: Int = 40

    /// Les jours pris d'abord, puis les prévus, puis ceux qui restent. Un jour à cheval prend l'état de sa plus grande part.
    static func all(acquired: Double, taken: Double, planned: Double) -> [LeaveSun] {
        guard acquired > 0.01, acquired <= Double(limit) else { return [] }
        let count: Int = Int((acquired - 0.01).rounded(.up))
        return (0..<count).map { (index: Int) -> LeaveSun in
            let size: Double = min(1, acquired - Double(index))
            let middle: Double = Double(index) + size / 2
            let state: LeaveSun.State = middle < taken ? .taken : (middle < taken + planned ? .planned : .left)
            return LeaveSun(state: state, size: size)
        }
    }
}
