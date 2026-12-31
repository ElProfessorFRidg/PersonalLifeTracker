import Foundation

/// Une proposition de « Pour toi », telle que le widget la montre.
struct WidgetPick: Codable, Equatable, Identifiable {
    var moduleID: String
    var title: String
    /// Vide : la raison contient un montant, qui n'a rien à faire sur l'écran d'accueil.
    var reason: String
    var symbol: String
    var toneName: String

    var id: String { return moduleID }

    var tone: PLTTone {
        switch toneName {
        case "work": return .work
        case "study": return .study
        case "errand": return .errand
        case "danger": return .danger
        default: return .neutral
        }
    }

    static func name(of tone: PLTTone) -> String {
        switch tone {
        case .work: return "work"
        case .study: return "study"
        case .errand: return "errand"
        case .danger: return "danger"
        case .accent, .neutral: return ""
        }
    }
}

/// Les propositions valables à partir d'une heure, jusqu'aux suivantes.
struct WidgetPickMoment: Codable, Equatable {
    var from: Date
    var picks: [WidgetPick]

    /// Après le dernier moment préparé, elles ne valent plus que douze heures : l'app ne s'est pas ouverte depuis des jours.
    static let lasts: TimeInterval = 12 * 3600

    static func current(_ list: [WidgetPickMoment], at now: Date) -> [WidgetPick] {
        guard let found = list.filter({ $0.from <= now }).max(by: { $0.from < $1.from }) else { return [] }
        return now.timeIntervalSince(found.from) < lasts ? found.picks : []
    }

    /// Le moment en cours, puis la nuit, le matin, le midi et le soir de chaque jour préparé.
    /// Le premier part de son heure ronde : fermer l'app deux fois de suite n'écrit rien de neuf.
    static func moments(now: Date, days: Int, calendar: Calendar) -> [Date] {
        let today: Date = calendar.startOfDay(for: now)
        let all: [Date] = (0..<days).flatMap { (day: Int) -> [Date] in
            guard let start = calendar.date(byAdding: .day, value: day, to: today) else { return [] }
            return [0, 7, 12, 18].compactMap { calendar.date(bySettingHour: $0, minute: 0, second: 0, of: start) }
        }
        let current: Date = all.last(where: { $0 <= now }) ?? today
        return [current] + all.filter { $0 > now }
    }
}

/// L'adresse qu'un widget donne à l'app pour ouvrir une fonction. Elle n'est déclarée nulle part : aucune autre app ne peut s'en servir.
enum WidgetLink {
    static let scheme: String = "plt-fonction"

    static func url(for moduleID: String) -> URL? { return URL(string: "\(scheme):///\(moduleID)") }

    static func moduleID(_ url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        let id: String = url.lastPathComponent
        return id.isEmpty || id == "/" ? nil : id
    }
}
