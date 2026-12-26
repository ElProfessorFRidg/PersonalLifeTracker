import Foundation

/// L'objet dessiné pour chaque jour férié. Pur.
enum FeastKind: String, CaseIterable, Identifiable {
    case newYear, easter, mayDay, cornflower, bridge, kite, fireworks, parasol, chrysanthemum, tree

    var id: String { return rawValue }

    /// D'après le nom affiché ; nil pour un férié sans dessin.
    static func named(_ name: String) -> FeastKind? {
        switch name {
        case "Jour de l'an": return .newYear
        case "Lundi de Pâques": return .easter
        case "Fête du Travail": return .mayDay
        // Le bleuet de France se porte ces deux jours-là.
        case "Victoire 1945", "Armistice 1918": return .cornflower
        // Toujours un jeudi : c'est le pont.
        case "Ascension": return .bridge
        case "Lundi de Pentecôte": return .kite
        case "Fête nationale": return .fireworks
        case "Assomption": return .parasol
        case "Toussaint": return .chrysanthemum
        case "Noël": return .tree
        default: return nil
        }
    }
}
