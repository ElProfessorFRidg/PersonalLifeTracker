import Foundation

/// Ce que le centre de fiabilité (section 154) sait au moment de l'affichage.
struct CenterInput: Equatable {
    var hasAlwaysLocation: Bool = true
    var hasPreciseLocation: Bool = true
    var notificationsAllowed: Bool = true
    var placeCount: Int = 1
    var toReview: Int = 0
    var weekScore: Int? = nil
    /// Jours depuis la dernière sauvegarde dans un dossier, nil si aucune.
    var backupAgeDays: Int? = nil
    var backupActive: Bool = true
    var sessionCount: Int = 0
}

enum CenterTarget: Equatable {
    case settings
    case diagnostic
    case places
    case review
    case backup
}

struct CenterAction: Equatable, Identifiable {
    let target: CenterTarget
    let title: String
    let detail: String
    let isBlocking: Bool

    var id: String { return title }
}

enum CenterStatus: Equatable {
    case good
    case watch
    case fix

    var title: String {
        switch self {
        case .good: return "Très bonne"
        case .watch: return "À surveiller"
        case .fix: return "À régler"
        }
    }

    var level: ReliabilityLevel {
        switch self {
        case .good: return .high
        case .watch: return .mid
        case .fix: return .low
        }
    }
}

enum ReliabilityCenterRules {
    static let maxActions: Int = 3
    static let oldBackupDays: Int = 7
    static let rule: String = "À régler : la détection ne peut pas marcher (localisation ou lieu manquant). À surveiller : il reste au moins un point dans la liste. Très bonne : rien à faire."

    static func allActions(_ i: CenterInput) -> [CenterAction] {
        var list: [CenterAction] = []
        if !i.hasAlwaysLocation {
            list.append(CenterAction(target: .settings, title: "Autorise la localisation « Toujours »", detail: "Sans ça, je ne vois pas tes arrivées quand l'app est fermée.", isBlocking: true))
        }
        if i.placeCount == 0 {
            list.append(CenterAction(target: .places, title: "Ajoute un lieu", detail: "Je ne peux rien détecter sans savoir où tu bosses.", isBlocking: true))
        }
        if !i.hasPreciseLocation {
            list.append(CenterAction(target: .settings, title: "Active la position exacte", detail: "En position approximative, je confonds les lieux proches.", isBlocking: false))
        }
        if i.toReview > 0 {
            list.append(CenterAction(target: .review, title: DonneesText.plural(i.toReview, "session à vérifier", "sessions à vérifier"), detail: "Confirme-les pour que tes totaux soient justes.", isBlocking: false))
        }
        if i.backupActive && i.sessionCount > 0 && (i.backupAgeDays ?? Int.max) > oldBackupDays {
            let detail: String = i.backupAgeDays.map { "La dernière date d'il y a \($0) jours." } ?? "Si tu perds ton téléphone, tu perds tes heures."
            list.append(CenterAction(target: .backup, title: "Mets tes données à l'abri", detail: detail, isBlocking: false))
        }
        if !i.notificationsAllowed {
            list.append(CenterAction(target: .settings, title: "Autorise les notifications", detail: "Pour confirmer une arrivée sans ouvrir l'app.", isBlocking: false))
        }
        return list
    }

    static func actions(_ i: CenterInput) -> [CenterAction] {
        return Array(allActions(i).prefix(maxActions))
    }

    static func status(_ i: CenterInput) -> CenterStatus {
        let all: [CenterAction] = allActions(i)
        if all.contains(where: { $0.isBlocking }) { return .fix }
        let shaky: Bool = (i.weekScore ?? 100) < DataTrustRules.highFrom
        return all.isEmpty && !shaky ? .good : .watch
    }
}
