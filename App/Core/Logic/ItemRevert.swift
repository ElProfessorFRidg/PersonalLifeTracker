import Foundation

/// Annuler une action sur une liste, sans toucher à ce qui a changé depuis. Pur.
enum ItemRevert {
    /// `before` et `after` : la liste autour de l'action. `now` : la liste d'aujourd'hui.
    static func items<Item: Identifiable & Equatable>(before: [Item], after: [Item], now: [Item]) -> [Item] {
        let old: [Item.ID: Item] = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let new: [Item.ID: Item] = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [Item] = now.compactMap { (one: Item) -> Item? in
            // Créé par l'action : il repart. Changé par l'action : il redevient comme avant.
            guard let was = old[one.id] else { return new[one.id] == nil ? one : nil }
            return new[one.id] == was ? one : was
        }
        let kept: Set<Item.ID> = Set(result.map { $0.id })
        for (index, one) in before.enumerated() where new[one.id] == nil && !kept.contains(one.id) { result.insert(one, at: min(index, result.count)) }
        return result
    }
}
