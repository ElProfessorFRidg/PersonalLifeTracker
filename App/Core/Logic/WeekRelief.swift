import Foundation

/// Les ciels du fond d'écran.
enum WallpaperScene: String, CaseIterable, Identifiable {
    case dawn, day, dusk, night

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .dawn: return "Aube"
        case .day: return "Jour"
        case .dusk: return "Soir"
        case .night: return "Nuit"
        }
    }
}

/// Ta semaine en paysage : une montagne par jour, plus haute quand tu bosses plus. Pur, sans montant ni nom de lieu.
struct WeekRelief: Equatable {
    struct Day: Equatable {
        let name: String
        let number: String
        /// De 0 à 1.
        let work: Double
        let study: Double
        let hours: [String]

        var isFree: Bool { return work == 0 && study == 0 }
    }

    let days: [Day]
    /// Le jour le plus libre : l'astre se lève derrière lui.
    let sunny: Int

    /// Une petite semaine reste petite : le sommet vaut au moins six heures.
    static let topMinutes: Int = 6 * 60

    init(poster: WeekPoster) {
        func minutes(_ day: WeekPosterDay, _ activity: ActivityType) -> Int {
            return day.spans.reduce(0) { $0 + ($1.activity == activity ? $1.end - $1.start : 0) }
        }
        let top: Double = Double(max(WeekRelief.topMinutes, poster.days.map { max(minutes($0, .work), minutes($0, .education)) }.max() ?? 0))
        days = poster.days.map { (day: WeekPosterDay) -> Day in
            let own: [WeekPosterSpan] = day.spans.filter { $0.activity == .work }
            let shown: [WeekPosterSpan] = own.isEmpty ? day.spans.filter { $0.activity == .education } : own
            return Day(name: String(day.name.prefix(1)), number: day.number, work: Double(minutes(day, .work)) / top, study: Double(minutes(day, .education)) / top,
                       hours: WeekRelief.lines(shown, isWork: !own.isEmpty))
        }
        let totals: [Int] = poster.days.map { $0.spans.reduce(0) { $0 + $1.end - $1.start } }
        // À égalité, le week-end d'abord, et le plus tard dans la semaine.
        sunny = totals.indices.min { (a: Int, b: Int) -> Bool in totals[a] == totals[b] ? a > b : totals[a] < totals[b] } ?? 6
    }

    /// Le taf : ses créneaux, deux au plus. Les cours seuls : du premier au dernier.
    private static func lines(_ spans: [WeekPosterSpan], isWork: Bool) -> [String] {
        guard let first = spans.map({ $0.start }).min(), let last = spans.map({ $0.end }).max() else { return [] }
        if isWork && spans.count <= 2 { return spans.map { "\(short($0.start))-\(short($0.end))" } }
        return ["\(short(first))-\(short(last))"]
    }

    /// « 18 », « 8:30 » : sept colonnes, chaque signe compte.
    static func short(_ minutes: Int) -> String {
        let m: Int = ((minutes % 1440) + 1440) % 1440
        return m % 60 == 0 ? "\(m / 60)" : String(format: "%d:%02d", m / 60, m % 60)
    }

    /// Le soir et la nuit le soir venu, l'aube le matin.
    static func scene(hour: Int) -> WallpaperScene {
        switch hour {
        case 5..<10: return .dawn
        case 10..<17: return .day
        case 17..<21: return .dusk
        default: return .night
        }
    }
}
