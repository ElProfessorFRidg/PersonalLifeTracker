import Foundation

/// Règles pures des écrans Lieux : avertissement de zones, total du mois, adresse après un déplacement.
enum PlaceViewRules {
    /// Au-delà, une adresse gardée telle quelle ne désigne plus la position.
    static let addressTolerance: Double = 100

    /// "Touche Supérette", "Touche A et B", "Touche A et 2 autres". nil si aucune zone n'est touchée.
    static func touchText(names: [String]) -> String? {
        guard let first = names.first else { return nil }
        switch names.count {
        case 1: return "Touche \(first)"
        case 2: return "Touche \(first) et \(names[1])"
        default: return "Touche \(first) et \(names.count - 1) autres"
        }
    }

    struct MonthTotal: Equatable {
        /// Sessions commencées ce mois-ci dans ce lieu.
        let visits: Int
        let seconds: Int
        /// Vrai si une heure reste à choisir (l'exact est compté).
        let hasProvisional: Bool
    }

    /// Taf et cours du mois dans un lieu, avec le même calcul que Stats. `inputs` : sessions confirmées seulement.
    static func countedMonth(inputs: [DaySessionInput], base: CalculationBase, now: Date, calendar: Calendar) -> MonthTotal {
        let result: StatsResult = StatsAggregator.aggregate(period: .month, reference: now, inputs: inputs,
                                                            base: base, now: now, calendar: calendar)
        let visits: Int = inputs.filter { (i: DaySessionInput) -> Bool in
            return i.start >= result.start && i.start < result.end && (i.activity == .work || i.activity == .education)
        }.count
        return MonthTotal(visits: visits, seconds: result.workSeconds + result.studySeconds, hasProvisional: result.hasProvisional)
    }

    /// Adresse à garder quand l'épingle bouge : vide si le lieu a changé d'endroit sans nouvelle adresse.
    static func address(previous: String, typed: String, movedMeters: Double) -> String {
        let clean: String = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean == previous && movedMeters > addressTolerance { return "" }
        return clean
    }

    /// Nom d'un nouveau lieu quand tu n'écris rien : le commerce ou l'école choisi dans la recherche, sinon le type.
    static func suggestedName(found: String?, address: String, type: PlaceType?, existingNames: [String]) -> String? {
        let place: String = PlaceRules.cleanedName(found ?? "")
        let isStreet: Bool = place.isEmpty || PlaceRules.comparisonKey(address).hasPrefix(PlaceRules.comparisonKey(place))
        guard let base = isStreet || type == .domicile ? type?.title : place else { return nil }
        return PlaceIdentityRules.freeName(base, address: address, existing: existingNames)
    }

    enum DraftIssue: Equatable {
        case position
        case name(PlaceRules.NameIssue)
        case type

        var message: String {
            switch self {
            case .position: return "Place l'épingle."
            case .name(let issue): return issue.message
            case .type: return "Choisis le type."
            }
        }
    }

    /// Premier point manquant d'un nouveau lieu, dans l'ordre de l'écran.
    static func draftIssue(positionChosen: Bool, name: String, existingNames: [String], hasType: Bool) -> DraftIssue? {
        if !positionChosen { return .position }
        if let issue = PlaceRules.nameIssue(name, existingNames: existingNames) { return .name(issue) }
        if !hasType { return .type }
        return nil
    }
}
