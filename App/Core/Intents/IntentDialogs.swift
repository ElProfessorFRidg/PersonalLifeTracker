import Foundation

/// Textes parlés ou affichés par les raccourcis Siri et Raccourcis. Foundation seulement, testé.
/// Tutoiement, pas de tiret cadratin, pas d'emoji.
enum IntentDialogs {
    static let storeUnavailable: String = "Je n'arrive pas à ouvrir tes données. Ouvre l'app puis réessaie."
    static let failure: String = "Ça n'a pas marché. Ouvre l'app puis réessaie."
    static let noGroceries: String = "Je n'ai rien compris. Dis par exemple : du lait, deux baguettes et des pâtes."

    static func groceriesAdded(_ items: [GroceryItem], left: Int) -> String {
        return "\(Groceries.summary(items)), c'est dans ta liste. \(Groceries.count(left)) à prendre."
    }

    static let noHomework: String = "Je n'ai rien compris. Dis par exemple : maths, exercice 12, pour jeudi."

    /// « C'est noté : Maths, ex 12. Pour jeudi 19 novembre. »
    static func homeworkAdded(_ item: Homework, now: Date, calendar: Calendar) -> String {
        return "C'est noté : \(item.title). \(Homeworks.dueText(item.due, now: now, calendar: calendar))."
    }

    static let nothingToNote: String = "Je n'ai pas compris. Dis par exemple : samedi de 14 heures à 18 heures, ou malade demain."
    static let alreadyKnown: String = "C'est déjà noté."
    static let noted: String = "C'est noté."

    /// « Samedi 21 novembre, 14:00 à 18:00. Je l'ajoute ? », avec le créneau déjà posé à ce moment-là.
    static func askShifts(_ slots: [DateInterval], clash: ShiftFact?, calendar: Calendar) -> String {
        let warning: String = clash.map { " Tu as déjà \($0.activity == .work ? "du taf" : ($0.activity == .education ? "cours" : "quelque chose")) à \(Formatting.clock($0.start, calendar: calendar))." } ?? ""
        return "\(QuickWish.title(slots, calendar: calendar)).\(warning) \(slots.count == 1 ? "Je l'ajoute" : "Je les ajoute") ?"
    }

    static func shiftsAdded(_ count: Int) -> String { return count == 1 ? "C'est au planning." : "\(count) créneaux au planning." }

    static let nothingRunning: String = "Aucune session en cours, rien à arrêter."

    /// "C'est parti, Taf démarré à Supérette du Canal." ou "C'est parti, Taf démarré."
    static func started(activity: ActivityType, placeName: String?) -> String {
        if let name = placeName, !name.isEmpty {
            return "C'est parti, \(activity.title) démarré à \(name)."
        }
        return "C'est parti, \(activity.title) démarré."
    }

    /// "Une session tourne déjà : Taf depuis 17:56. Arrête-la d'abord."
    static func alreadyRunning(activity: ActivityType, since: Date, calendar: Calendar) -> String {
        return "Une session tourne déjà : \(activity.title) depuis \(Formatting.clock(since, calendar: calendar)). Arrête-la d'abord."
    }

    /// Signal d'arrivée reçu alors qu'une session tourne déjà : rien ne change, ce n'est pas une erreur.
    static func arrivalIgnored(activity: ActivityType, since: Date, calendar: Calendar) -> String {
        return "Déjà noté : \(activity.title) depuis \(Formatting.clock(since, calendar: calendar))."
    }

    static let departureTooEarly: String = "Tu viens d'arriver, j'attends 5 minutes avant de noter un départ."

    /// "Session arrêtée : Taf, 3 h 04."
    static func stopped(activity: ActivityType, seconds: Int) -> String {
        return "Session arrêtée : \(activity.title), \(Formatting.duration(seconds: seconds))."
    }

    /// "Aujourd'hui : Taf 3 h 04, Cours 3 h 57." ou "Rien de noté aujourd'hui." Ajoute une phrase si une session tourne
    /// ou attend une réponse : elle ne compte pas encore.
    static func today(workSeconds: Int, studySeconds: Int, isRunning: Bool, waiting: Int = 0) -> String {
        var parts: [String] = []
        if workSeconds > 0 { parts.append("Taf \(Formatting.duration(seconds: workSeconds))") }
        if studySeconds > 0 { parts.append("Cours \(Formatting.duration(seconds: studySeconds))") }
        var text: String
        if parts.isEmpty {
            text = isRunning || waiting > 0 ? "Pas encore d'heure comptée aujourd'hui." : "Rien de noté aujourd'hui."
        } else {
            text = "Aujourd'hui : " + parts.joined(separator: ", ") + "."
        }
        if isRunning { text += " Une session tourne encore." }
        if waiting > 0 { text += waiting == 1 ? " Une session à confirmer." : " \(waiting) sessions à confirmer." }
        return text
    }
}
