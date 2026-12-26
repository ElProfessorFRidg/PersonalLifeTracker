import Foundation

/// Les absences payées que la loi donne en plus des congés, sans ancienneté. Pur.
/// Code du travail L3142-1 et L3142-4 (jours ouvrables), L3142-97 (journée de mobilisation). Relu le 26 décembre 2026.
enum FamilyEvent: String, CaseIterable, Identifiable {
    case death
    case grandparent
    case birth
    case wedding
    case pacs
    case childWedding
    case childDeath
    case childIllness
    case mobilisation

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .death: return "Décès d'un proche"
        case .grandparent: return "Décès d'un grand-parent"
        case .birth: return "Naissance"
        case .wedding: return "Mariage"
        case .pacs: return "PACS"
        case .childWedding: return "Mariage de ton enfant"
        case .childDeath: return "Décès de ton enfant"
        case .childIllness: return "Maladie grave de ton enfant"
        case .mobilisation: return "Journée de mobilisation, ex JDC"
        }
    }

    /// Le minimum de la loi. Zéro : seule ta convention peut en donner.
    var days: Int {
        switch self {
        case .death, .birth: return 3
        case .grandparent: return 0
        case .wedding, .pacs: return 4
        case .childWedding, .mobilisation: return 1
        case .childDeath: return 12
        case .childIllness: return 10
        }
    }

    /// Qui, ou quand c'est plus. Vide : rien à préciser.
    var detail: String {
        switch self {
        case .death: return "Parent, beau-parent, frère, sœur, conjoint."
        case .grandparent: return "La loi ne donne aucun jour. Ta convention en donne souvent un."
        case .childDeath: return "14 jours s'il avait moins de 25 ans, et 8 jours de deuil en plus."
        case .mobilisation: return "De 16 à 25 ans. Montre ta convocation."
        case .birth, .wedding, .pacs, .childWedding, .childIllness: return ""
        }
    }

    var source: ContratSource {
        switch self {
        case .death, .grandparent, .childDeath:
            return ContratSource(title: "Congé pour décès (service-public F2278)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F2278")
        case .mobilisation:
            return ContratSource(title: "Salarié convoqué (service-public F871)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F871")
        case .birth, .wedding, .pacs, .childWedding, .childIllness:
            return ContratSource(title: "Événements familiaux (Code du travail numérique)", url: "https://code.travail.gouv.fr/contribution/les-conges-pour-evenements-familiaux")
        }
    }

    /// L'événement écrit dans la note d'un congé déjà posé.
    static func noted(_ note: String) -> FamilyEvent? { return allCases.first { $0.title == note } }

    /// Dernier jour, en jours ouvrables : dimanches et fériés ne comptent pas.
    func lastDay(from start: Date, calendar: Calendar) -> Date {
        var day: Date = calendar.startOfDay(for: start)
        var left: Int = max(1, days)
        for _ in 0..<60 {
            if LeaveRules.isCounted(day, unit: .ouvrable, calendar: calendar) && !SchoolCalendarRules.isPublicHoliday(day, calendar: calendar) { left -= 1 }
            if left == 0 { break }
            day = ArgentPeriod.addDays(1, to: day, calendar: calendar)
        }
        return day
    }

    /// Le message pour le taf : court, sans détail en trop.
    func message(from start: Date, to end: Date, formal: Bool, name: String, calendar: Calendar) -> String {
        let first: String = DonneesText.day(start, calendar: calendar)
        let when: String = calendar.isDate(start, inSameDayAs: end) ? "le \(first)" : "du \(first) au \(DonneesText.day(end, calendar: calendar))"
        let proof: String = self == .mobilisation ? "ma convocation" : "le justificatif"
        let sign: String = formal && !name.isEmpty ? "\n\(name)" : ""
        return formal ? "Bonjour,\n\n\(reason) Je serai en absence autorisée \(when). Je vous transmets \(proof).\n\nBonne journée,\(sign)"
            : "Salut,\n\(reason) Je serai pas là \(when). Je t'envoie \(proof)."
    }

    private var reason: String {
        switch self {
        case .death, .childDeath: return "J'ai perdu un proche."
        case .grandparent: return "J'ai perdu un grand-parent."
        case .birth: return "Mon enfant est né."
        case .wedding: return "Je me marie."
        case .pacs: return "Je me pacse."
        case .childWedding: return "Mon enfant se marie."
        case .childIllness: return "Mon enfant est gravement malade."
        case .mobilisation: return "J'ai ma convocation à la journée de mobilisation, l'ancienne JDC."
        }
    }
}
