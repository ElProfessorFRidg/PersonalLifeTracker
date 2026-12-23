import Foundation

/// Réponse en un toucher à « C'est ton taf ? ». La supposition de l'app vient en premier.
struct PlaceSuggestionAnswer: Equatable, Identifiable {
    let type: PlaceType
    var alsoWorksHere: Bool = false
    let title: String
    let isGuess: Bool

    var id: String { return type.rawValue + (alsoWorksHere ? "+taf" : "") }

    static func title(_ type: PlaceType) -> String {
        return type == .cours ? "École" : type.title
    }

    static func answers(for decision: PlaceKindDecision?) -> [PlaceSuggestionAnswer] {
        let guess: PlaceType? = decision?.leaning
        var result: [PlaceSuggestionAnswer] = []
        if let first = guess { result.append(PlaceSuggestionAnswer(type: first, title: title(first), isGuess: true)) }
        // On y travaille et on y fait aussi ses courses : un seul lieu pour les deux.
        if decision?.isErrandToo == true {
            result.append(PlaceSuggestionAnswer(type: .courses, alsoWorksHere: true, title: "Taf et courses", isGuess: false))
        }
        for type in [PlaceType.taf, .cours, .domicile, .courses] where type != guess {
            result.append(PlaceSuggestionAnswer(type: type, title: title(type), isGuess: false))
        }
        return result
    }
}
