import Foundation

/// Écrans qui ne sont pas des fonctions à activer, trouvables par la recherche. Pur.
enum AppPage: String, CaseIterable, Identifiable {
    case settings
    case features
    case setup
    case employment
    case planningImport
    case shareWeek
    case places
    case diagnostic
    case snapshots
    case backup

    var id: String { return rawValue }

    /// La page où travaille une fonction qui n'a pas d'écran à elle.
    static func home(of moduleID: String) -> AppPage? {
        return ["place_calibration", "place_discovery"].contains(moduleID) ? .places : nil
    }

    var title: String {
        switch self {
        case .settings: return "Réglages"
        case .features: return "Fonctions"
        case .setup: return "Assistant de configuration"
        case .employment: return "Emploi"
        case .planningImport: return "Importer un planning"
        case .shareWeek: return "Partager la semaine"
        case .places: return "Lieux"
        case .diagnostic: return "Diagnostic de la détection"
        case .snapshots: return "Instantanés"
        case .backup: return "Sauvegarde et import"
        }
    }

    var symbol: String {
        switch self {
        case .settings: return "slider.horizontal.3"
        case .features: return "square.grid.2x2"
        case .setup: return "wand.and.stars"
        case .employment: return "briefcase"
        case .planningImport: return "calendar.badge.plus"
        case .shareWeek: return "square.and.arrow.up"
        case .places: return "mappin"
        case .diagnostic: return "stethoscope"
        case .snapshots: return "clock.arrow.circlepath"
        case .backup: return "square.and.arrow.down"
        }
    }

    private var keywords: String {
        switch self {
        case .settings: return "parametres notification notifications devise euro theme sombre clair apparence couleur icone langue version supprimer effacer reinitialiser export exporter json son confidentialite"
        case .features: return "fonctionnalites activer desactiver modules options"
        case .setup: return "configurer demarrer autorisation permission onboarding"
        case .employment: return "contrat employeur patron travail job taux salaire smic convention conges fiche"
        case .planningImport: return "photo scan scanner capture excel csv ics pdf fichier coller message horaires calendrier"
        case .shareWeek: return "envoyer planning horaires affiche image famille amis"
        case .places: return "adresse domicile maison travail ecole lycee carte rayon zone ajouter"
        case .diagnostic: return "bug probleme marche pas gps localisation batterie"
        case .snapshots: return "restaurer annuler retour erreur"
        case .backup: return "backup restaurer telephone transfert importer dossier fichiers excel csv"
        }
    }

    /// La semaine à envoyer : celle du prochain créneau, sinon celle d'aujourd'hui.
    static func weekToShare(_ facts: AppFacts, now: Date, calendar: Calendar) -> Date {
        let next: Date? = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.end > now }.map { $0.start }.min()
        return PlanningRules.weekStart(for: next ?? now, calendar: calendar)
    }

    static func search(_ query: String) -> [AppPage] {
        let words: [String] = SearchWords.split(query)
        if words.isEmpty { return [] }
        func hits(_ page: AppPage, inTitle: Bool) -> Bool {
            let known: [String] = SearchWords.split(inTitle ? page.title : "\(page.title) \(page.keywords)")
            return SearchWords.finds(parts: words, in: known)
        }
        let named: [AppPage] = allCases.filter { hits($0, inTitle: true) }
        return named + allCases.filter { !named.contains($0) && hits($0, inTitle: false) }
    }
}
