import Foundation

// Valeurs légales utilisées par contract_check, rest_alert et age_rules (France hors Mayotte).
// Relevées le 22 décembre 2026 dans des extraits de recherche des pages officielles ci-dessous (pages non ouvertes en entier).
// L'app informe : une convention collective ou un contrat peut prévoir autre chose. À vérifier avec ton contrat.

struct ContratSource: Equatable {
    let title: String
    let url: String
}

enum ContratLaw {
    static let checkedOn: String = "22 décembre 2026"

    static let smicHourlyGross: Double = 12.51
    static let smicSince: String = "1er décembre 2026"
    static let smicSource: ContratSource = ContratSource(title: "Décret 2026-1082 (Légifrance)", url: "https://www.legifrance.gouv.fr/jorf/id/JORFTEXT000055143987")

    static let adultSource: ContratSource = ContratSource(title: "Durée du travail, 18 ans et plus (service-public F1911)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F1911")
    static let minorSource: ContratSource = ContratSource(title: "Durée du travail, moins de 18 ans (service-public F2216)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F2216")
    static let weeklyRestSource: ContratSource = ContratSource(title: "Six jours par semaine au plus (article L3132-1)", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000006902580")
    static let pauseSource: ContratSource = ContratSource(title: "Temps de pause (service-public F18205)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F18205")
    static let trialSource: ContratSource = ContratSource(title: "Période d'essai (service-public F1643)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F1643")
    static let cddEndSource: ContratSource = ContratSource(title: "Prime de précarité (service-public F803)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F803")

    static let adultWeeklyMaxHours: Int = 48
    static let adultWeeklyAverageMaxHours: Int = 44
    static let maxWorkDaysPerCalendarWeek: Int = 6
    static let cddEndPercent: Int = 10
}

enum ContratAgeBand: Equatable {
    case under16
    case from16to17
    case adult

    static func band(age: Int) -> ContratAgeBand {
        if age < 16 { return .under16 }
        if age < 18 { return .from16to17 }
        return .adult
    }

    var title: String {
        switch self {
        case .under16: return "Moins de 16 ans"
        case .from16to17: return "16 ou 17 ans"
        case .adult: return "18 ans et plus"
        }
    }

    var dailyMaxMinutes: Int {
        switch self {
        case .under16: return 7 * 60
        case .from16to17: return 8 * 60
        case .adult: return 10 * 60
        }
    }

    var weeklyMaxMinutes: Int {
        switch self {
        case .under16, .from16to17: return 35 * 60
        case .adult: return 48 * 60
        }
    }

    var dailyRestMinutes: Int {
        switch self {
        case .under16: return 14 * 60
        case .from16to17: return 12 * 60
        case .adult: return 11 * 60
        }
    }

    /// Durée continue à partir de laquelle une pause est due.
    var pauseAfterMinutes: Int {
        switch self {
        case .under16, .from16to17: return 270
        case .adult: return 360
        }
    }

    var pauseMinutes: Int {
        switch self {
        case .under16, .from16to17: return 30
        case .adult: return 20
        }
    }

    /// Plage de nuit interdite aux mineurs (heure de début, heure de fin), nil pour les adultes.
    var forbiddenNight: (from: Int, to: Int)? {
        switch self {
        case .under16: return (20, 6)
        case .from16to17: return (22, 6)
        case .adult: return nil
        }
    }

    var rules: [String] {
        var list: [String] = [
            "Journée : \(dailyMaxMinutes / 60) h au plus.",
            "Semaine : \(weeklyMaxMinutes / 60) h au plus.",
            "Repos entre deux journées : \(dailyRestMinutes / 60) h d'affilée.",
            "Pause : \(pauseMinutes) min à partir de \(Formatting.duration(minutes: pauseAfterMinutes)) de travail d'affilée."
        ]
        if let night = forbiddenNight {
            list.append("Pas de travail entre \(night.from) h et \(night.to) h (dérogations possibles).")
            list.append("Repos hebdomadaire : 2 jours consécutifs (dérogations possibles).")
        } else {
            list.append("Moyenne sur 12 semaines : \(ContratLaw.adultWeeklyAverageMaxHours) h au plus.")
            list.append("Pas plus de \(ContratLaw.maxWorkDaysPerCalendarWeek) jours travaillés par semaine civile.")
        }
        return list
    }

    var source: ContratSource {
        switch self {
        case .under16, .from16to17: return ContratLaw.minorSource
        case .adult: return ContratLaw.adultSource
        }
    }
}

enum ContratAge {
    static func age(birth: Date, on day: Date, calendar: Calendar) -> Int {
        let from: Date = calendar.startOfDay(for: birth)
        let to: Date = calendar.startOfDay(for: day)
        return calendar.dateComponents([.year], from: from, to: to).year ?? 0
    }

    /// Prochain anniversaire qui change les règles (16 ou 18 ans), nil après 18 ans.
    static func nextChange(birth: Date, after day: Date, calendar: Calendar) -> (age: Int, date: Date)? {
        let today: Date = calendar.startOfDay(for: day)
        for age in [16, 18] {
            if let date = calendar.date(byAdding: .year, value: age, to: calendar.startOfDay(for: birth)), date > today {
                return (age, date)
            }
        }
        return nil
    }
}
