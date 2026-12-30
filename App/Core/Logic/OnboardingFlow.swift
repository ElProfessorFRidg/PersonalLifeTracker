import Foundation

/// Les étapes de l'onboarding, dans l'ordre. Le nom est enregistré : ne pas le changer.
enum OnboardingStep: String, CaseIterable, Codable, Hashable {
    case welcome
    case modules
    case location
    /// Le domicile a son propre écran : c'est souvent là que tu installes l'app.
    case home
    case places
    case planningName
    case notifications
    case ready
}

/// Les trois lieux qui rendent la détection fiable.
enum OnboardingPlaceSlot: String, CaseIterable, Codable, Hashable, Identifiable {
    case home
    case work
    case school

    var id: String { return rawValue }

    var type: PlaceType {
        switch self {
        case .home: return .domicile
        case .work: return .taf
        case .school: return .cours
        }
    }

    var title: String {
        switch self {
        case .home: return "Domicile"
        case .work: return "Taf"
        case .school: return "Cours"
        }
    }

    var question: String {
        switch self {
        case .home: return "Tu habites où ?"
        case .work: return "Tu bosses où ?"
        case .school: return "Tu as cours où ?"
        }
    }

    /// Bouton qui ouvre la fiche.
    var addTitle: String {
        switch self {
        case .home: return "Ajouter mon domicile"
        case .work: return "Ajouter mon taf"
        case .school: return "Ajouter mes cours"
        }
    }

    /// Question quand la position actuelle n'est pas encore un lieu. On configure rarement l'app au taf.
    var hereQuestion: String { return self == .home ? "Tu es chez toi ?" : question }

    var hereTitle: String { return self == .home ? "Oui, c'est ici" : "J'y suis en ce moment" }

    /// Nom donné quand l'adresse n'en a pas.
    var defaultName: String {
        switch self {
        case .home: return "Domicile"
        case .work: return "Mon taf"
        case .school: return "Mes cours"
        }
    }

    /// Un commerce où tu travailles aussi compte comme lieu de taf.
    func matches(type placeType: PlaceType, alsoWorksHere: Bool) -> Bool {
        if placeType == type { return true }
        return self == .work && placeType == .courses && alsoWorksHere
    }
}

/// Un écran de l'onboarding, posé sur la pile de navigation.
struct OnboardingRoute: Codable, Hashable {
    let step: OnboardingStep
    /// Ouvert depuis le récap : « Continuer » y revient au lieu de refaire la suite.
    var isDetour: Bool = false
    /// Fiche d'un des trois lieux, ouverte depuis l'étape des lieux.
    var place: OnboardingPlaceSlot? = nil

    static let start: OnboardingRoute = OnboardingRoute(step: .welcome)
}

/// Ce que montre l'écran de la localisation. Seuls `ask` et `askAlways` ouvrent une fenêtre du système, au toucher du bouton.
enum LocationStage: Equatable {
    case ask
    case askAlways
    /// « Pendant l'utilisation », et iOS ne montrera plus sa fenêtre : tout se passe dans Réglages.
    case limited
    case refused
    /// « Toujours », mais sans la position exacte.
    case approximate
    case ready
}

/// Suit une fenêtre du système : elle est finie quand l'autorisation change, quand elle se ferme, ou si iOS n'a rien montré.
struct PromptWatcher: Equatable {
    static let stepSeconds: Double = 0.2
    /// Sans fenêtre au bout de 2 s, il n'y en aura pas.
    static let patience: Int = 10

    private var wasShown: Bool = false
    private var quietSteps: Int = 0
    private var closedSteps: Int = 0

    /// Une fenêtre du système rend l'app inactive. Un pas de plus après la fermeture laisse arriver la réponse.
    mutating func isOver(hasAnswer: Bool, isAppActive: Bool) -> Bool {
        if hasAnswer { return true }
        if !isAppActive {
            wasShown = true
            closedSteps = 0
            return false
        }
        if wasShown {
            closedSteps += 1
            return closedSteps >= 2
        }
        quietSteps += 1
        return quietSteps >= PromptWatcher.patience
    }
}

/// Préréglages de l'étape "Choix des modules".
enum OnboardingPreset: Equatable {
    /// Les valeurs par défaut et les fonctions utiles sans effet sur les heures ni la paie. Choix de départ.
    case recommande
    case essentiel
    case complet
    case choix
}

/// Niveau d'accès à la localisation, indépendant de CoreLocation (pour rester testable).
enum LocationAccessLevel: Equatable {
    case notDetermined
    /// "Pendant l'utilisation" : limitée, l'app rate les arrivées et départs en arrière-plan.
    case whenInUse
    case always
    case denied
    /// Restreint par le contrôle parental ou un profil : se traite comme un refus.
    case restricted
}

/// Niveau d'accès aux notifications, indépendant de UserNotifications.
enum NotificationAccessLevel: Equatable {
    case notDetermined
    case authorized
    case denied
}

/// Avertissement du récap final.
enum OnboardingWarning: Equatable {
    case locationNotAlways
    case locationDenied
    case notificationsDenied
}

/// Logique pure de l'onboarding : étapes, navigation, reprise, autorisations, lieux, préréglages.
enum OnboardingFlow {

    /// Module dont dépend l'étape « Ton nom sur le planning ».
    static let planningModuleID: String = "planning_ocr"
    /// Où tu en es, gardé si iOS ferme l'app en route. Le préfixe « plt.setup. » n'est jamais sauvegardé.
    static let pathKey: String = "plt.setup.onboardingPath"
    /// Vrai une fois la fenêtre « Toujours » demandée : iOS ne la montre qu'une fois.
    static let alwaysAskedKey: String = "plt.setup.alwaysAsked"

    /// Modules proposés à l'étape 2 (ceux du prototype), dans l'ordre d'affichage, par groupe.
    static let workModuleIDs: [String] = ["employment", "pay", "contract_hours", "leave", "multi_employer"]
    static let studyModuleIDs: [String] = ["school_calendar", "exam_mode", "study_slots"]
    static let dayModuleIDs: [String] = ["planning_ocr", "missing_hours", "now_card", "notes", "recaps",
                                         "weekly_review", "live_activity_widgets", "travel_departure"]

    static var offeredModuleIDs: [String] {
        return workModuleIDs + studyModuleIDs + dayModuleIDs
    }

    // MARK: Étapes

    /// Étapes affichées : celle du nom disparaît si l'import de planning est éteint.
    static func steps(enabledModules: Set<String>) -> [OnboardingStep] {
        return OnboardingStep.allCases.filter { (step: OnboardingStep) -> Bool in
            return step != .planningName || enabledModules.contains(planningModuleID)
        }
    }

    static func next(after step: OnboardingStep, enabledModules: Set<String>) -> OnboardingStep? {
        let all: [OnboardingStep] = OnboardingStep.allCases
        guard let index = all.firstIndex(of: step) else { return nil }
        let shown: [OnboardingStep] = steps(enabledModules: enabledModules)
        return all[(index + 1)...].first { (candidate: OnboardingStep) -> Bool in return shown.contains(candidate) }
    }

    // MARK: Pile d'écrans (sans l'écran de bienvenue, qui en est la racine)

    /// Après « Continuer » sur `route`. Un deuxième toucher, ou une réponse arrivée après un retour, ne fait rien.
    static func advancing(_ path: [OnboardingRoute], from route: OnboardingRoute, enabledModules: Set<String>) -> [OnboardingRoute] {
        guard (path.last ?? .start) == route else { return path }
        if route.isDetour || route.place != nil {
            return cleaned(Array(path.dropLast()), enabledModules: enabledModules)
        }
        guard let next = next(after: route.step, enabledModules: enabledModules) else { return path }
        return path + [OnboardingRoute(step: next)]
    }

    /// Corriger une réponse depuis le récap.
    static func detour(_ path: [OnboardingRoute], to step: OnboardingStep) -> [OnboardingRoute] {
        guard path.last?.isDetour != true else { return path }
        return path + [OnboardingRoute(step: step, isDetour: true)]
    }

    /// Ouvrir la fiche d'un lieu depuis l'étape des lieux.
    static func opening(_ slot: OnboardingPlaceSlot, in path: [OnboardingRoute]) -> [OnboardingRoute] {
        guard let top = path.last, top.step == .places, top.place == nil else { return path }
        return path + [OnboardingRoute(step: .places, isDetour: top.isDetour, place: slot)]
    }

    /// Retire les étapes dont la fonction vient d'être coupée : le retour ne passe plus dessus.
    static func cleaned(_ path: [OnboardingRoute], enabledModules: Set<String>) -> [OnboardingRoute] {
        let shown: [OnboardingStep] = steps(enabledModules: enabledModules)
        return path.filter { (route: OnboardingRoute) -> Bool in return shown.contains(route.step) }
    }

    /// À chaque changement de pile. Pendant une correction depuis le récap, on attend le retour au récap.
    static func settled(_ path: [OnboardingRoute], enabledModules: Set<String>) -> [OnboardingRoute] {
        return path.last?.isDetour == true ? path : cleaned(path, enabledModules: enabledModules)
    }

    // MARK: Reprise

    static func encoded(_ path: [OnboardingRoute]) -> Data? {
        return try? JSONEncoder().encode(path)
    }

    /// Pile enregistrée. Illisible ou absente : on repart du début.
    static func restored(from data: Data?) -> [OnboardingRoute] {
        guard let data = data, let path = try? JSONDecoder().decode([OnboardingRoute].self, from: data) else { return [] }
        return path
    }

    /// Numéro de l'étape (à partir de 1) et nombre d'étapes affichées. Nil si l'étape n'est pas affichée.
    static func position(of step: OnboardingStep, enabledModules: Set<String>) -> (number: Int, total: Int)? {
        let list = steps(enabledModules: enabledModules)
        guard let index = list.firstIndex(of: step) else { return nil }
        return (index + 1, list.count)
    }

    /// Fraction de la barre de progression : numéro d'étape divisé par le nombre d'étapes (0 si l'étape n'existe pas).
    static func progress(of step: OnboardingStep, enabledModules: Set<String>) -> Double {
        guard let p = position(of: step, enabledModules: enabledModules) else { return 0 }
        return Double(p.number) / Double(p.total)
    }

    // MARK: Autorisations

    /// Temps minimum entre l'affichage d'un écran et une fenêtre du système : le double toucher de l'écran d'avant n'en ouvre pas.
    static let readingSeconds: TimeInterval = 0.7

    static func canAsk(shownAt: Date, now: Date) -> Bool {
        return now.timeIntervalSince(shownAt) >= readingSeconds
    }

    static func locationStage(_ level: LocationAccessLevel, hasAskedAlways: Bool, isPrecise: Bool) -> LocationStage {
        switch level {
        case .notDetermined: return .ask
        case .whenInUse: return hasAskedAlways ? .limited : .askAlways
        case .denied, .restricted: return .refused
        case .always: return isPrecise ? .ready : .approximate
        }
    }

    // MARK: Lieux

    /// Lieux qui manquent. Le taf est toujours utile ; les cours seulement avec une fonction de cours. `hidden` : masqués à la main.
    static func missingPlaces(known: Set<OnboardingPlaceSlot>, enabledModules: Set<String>,
                              hidden: Set<OnboardingPlaceSlot> = []) -> [OnboardingPlaceSlot] {
        let studies: Bool = !enabledModules.isDisjoint(with: studyModuleIDs + ["school_timetable"])
        return OnboardingPlaceSlot.allCases.filter { (slot: OnboardingPlaceSlot) -> Bool in
            return !known.contains(slot) && !hidden.contains(slot) && (slot != .school || studies)
        }
    }

    /// Lieu proposé par le gros bouton de la liste. `homeWasAsked` : le domicile vient d'avoir son écran.
    static func proposedPlace(known: Set<OnboardingPlaceSlot>, homeWasAsked: Bool) -> OnboardingPlaceSlot? {
        if !homeWasAsked && !known.contains(.home) { return .home }
        return known.contains(.work) || known.contains(.school) ? nil : .work
    }

    /// En dessous, deux lieux sont au même endroit.
    static let samePlaceMeters: Double = 40

    /// Nom d'un lieu trouvé par la recherche : celui de l'établissement. Une simple adresse garde le nom actuel, sinon le nom habituel.
    static func placeName(_ slot: OnboardingPlaceSlot, found: String?, address: String?, current: String? = nil,
                          existingNames: [String]) -> String {
        let candidate: String = PlaceRules.cleanedName(found ?? "")
        let known: String = PlaceRules.comparisonKey(address ?? candidate)
        let isAddress: Bool = candidate.isEmpty || known.hasPrefix(PlaceRules.comparisonKey(candidate))
        let base: String = slot == .home || isAddress ? (current ?? slot.defaultName) : candidate
        var name: String = base
        var number: Int = 2
        while PlaceRules.nameIssue(name, existingNames: existingNames) != nil && number < 100 {
            name = "\(base) \(number)"
            number += 1
        }
        return name
    }

    /// Lieu déjà placé à cet endroit : évite de mettre le taf et le domicile au même point.
    static func placeAlreadyThere(latitude: Double, longitude: Double, among others: [PlaceRules.Zone]) -> String? {
        return others.first { (zone: PlaceRules.Zone) -> Bool in
            return PlaceRules.isInside(latitude: latitude, longitude: longitude, centerLatitude: zone.latitude,
                                       centerLongitude: zone.longitude, radius: samePlaceMeters)
        }?.name
    }

    // MARK: Préréglages

    /// Modules actifs pour un préréglage. `.choix` renvoie les valeurs par défaut du registre.
    /// Essentiel : les valeurs par défaut sans les modules proposés à l'étape 2, ni ceux qui en dépendent.
    /// Complet : tout le registre.
    static func presetIDs(_ preset: OnboardingPreset, registry: [ModuleDefinition] = ModuleRegistry.all) -> Set<String> {
        return ToolMerges.settled(chosenIDs(preset, registry: registry))
    }

    private static func chosenIDs(_ preset: OnboardingPreset, registry: [ModuleDefinition]) -> Set<String> {
        var mandatory: Set<String> = []
        var defaults: Set<String> = []
        var everything: Set<String> = []
        for m in registry {
            everything.insert(m.id)
            if m.isMandatory { mandatory.insert(m.id) }
            if m.defaultOn || m.isMandatory { defaults.insert(m.id) }
        }
        switch preset {
        case .complet:
            return everything
        case .recommande:
            var result: Set<String> = defaults
            for id in ModuleRegistry.recommendedIDs where everything.contains(id) {
                result = ModuleRules.enabling(id, in: result, registry: registry)
            }
            return result
        case .choix:
            return defaults
        case .essentiel:
            var result: Set<String> = defaults.subtracting(Set(offeredModuleIDs)).union(mandatory)
            // Retire en cascade tout module dont une exigence a disparu.
            var changed = true
            while changed {
                changed = false
                for m in registry where !m.isMandatory && result.contains(m.id) {
                    for needed in m.requires where !result.contains(needed) {
                        result.remove(m.id)
                        changed = true
                        break
                    }
                }
            }
            return result
        }
    }

    /// Préréglage qui correspond exactement à la sélection sur les modules proposés, sinon `.choix`.
    static func detectPreset(enabled: Set<String>, registry: [ModuleDefinition] = ModuleRegistry.all) -> OnboardingPreset {
        let offered = Set(offeredModuleIDs)
        let mine = enabled.intersection(offered)
        if mine == presetIDs(.recommande, registry: registry).intersection(offered) { return .recommande }
        if mine == presetIDs(.essentiel, registry: registry).intersection(offered) { return .essentiel }
        if mine == presetIDs(.complet, registry: registry).intersection(offered) { return .complet }
        return .choix
    }

    /// Nombre de fonctions utilisables activées, sans le noyau.
    static func functionCount(enabled: Set<String>, registry: [ModuleDefinition] = ModuleRegistry.all) -> Int {
        return ModuleCatalog.counts(enabled: enabled, registry: registry).active
    }

    // MARK: Récap

    static func warnings(location: LocationAccessLevel, notifications: NotificationAccessLevel) -> [OnboardingWarning] {
        var result: [OnboardingWarning] = []
        switch location {
        case .always:
            break
        case .whenInUse, .notDetermined:
            result.append(.locationNotAlways)
        case .denied, .restricted:
            result.append(.locationDenied)
        }
        if notifications == .denied { result.append(.notificationsDenied) }
        return result
    }

    /// Vrai quand la détection automatique ne marchera pas (c'est ce qui rend le récap "partiel").
    static func isDetectionLimited(location: LocationAccessLevel, isPrecise: Bool = true) -> Bool {
        return location != .always || !isPrecise
    }
}
