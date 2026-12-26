import Foundation

/// Icônes de l'app au choix. Le nom brut est celui des images dans Assets.xcassets (dessins : design/icones).
/// iOS garde lui-même l'icône choisie : rien n'est stocké dans les réglages.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case origine
    case cadran
    case mallette
    case hibou
    case epingle
    case coche
    case sourire
    case joursoir
    case ticket
    case crayon
    case lettre

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .origine: return "D'origine"
        case .cadran: return "Journée"
        case .mallette: return "Mallette"
        case .hibou: return "Hibou"
        case .epingle: return "Épingle"
        case .coche: return "Planning"
        case .sourire: return "Sourire"
        case .joursoir: return "Jour et soir"
        case .ticket: return "Ticket"
        case .crayon: return "Crayon"
        case .lettre: return "Lettre P"
        }
    }

    /// Nom demandé à iOS, nil pour l'icône principale.
    var alternateName: String? { return self == .origine ? nil : "AppIcon-\(rawValue)" }

    /// Une icône d'app ne se relit pas comme une image : l'aperçu a la sienne.
    var previewName: String { return "IconPreview-\(rawValue)" }

    /// Choix correspondant au nom donné par iOS. Une icône retirée d'une version suivante redevient celle d'origine.
    static func matching(alternateName: String?) -> AppIconChoice {
        return allCases.first { $0.alternateName == alternateName } ?? .origine
    }
}
