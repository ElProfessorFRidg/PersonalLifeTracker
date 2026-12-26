import Foundation

/// Les affiches d'une semaine, au choix. Le même contenu, trois dessins.
enum WeekPosterStyle: String, CaseIterable, Identifiable {
    case station, fridge, grid

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .station: return "Gare"
        case .fridge: return "Frigo"
        case .grid: return "Grille"
        }
    }
}

struct WeekPosterSpan: Equatable {
    let activity: ActivityType
    /// Minutes depuis le début du jour. La fin passe 1440 quand le créneau finit le lendemain.
    let start: Int
    let end: Int
}

struct WeekPosterDay: Equatable, Identifiable {
    let day: Date
    /// « Lun », puis « 28 ».
    let name: String
    let number: String
    let spans: [WeekPosterSpan]

    var id: Date { return day }
}

/// Ta semaine prête à dessiner. Jamais de montant, de note ni de nom de lieu. Pur.
struct WeekPoster: Equatable {
    let title: String
    let days: [WeekPosterDay]
    let workMinutes: Int

    init(shifts: [ShiftFact], weekStart: Date, calendar: Calendar) {
        title = DonneesText.weekTitle(weekStart, calendar: calendar)
        workMinutes = WeekShareRules.workMinutes(shifts)
        days = (0..<7).compactMap { (offset: Int) -> WeekPosterDay? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: weekStart),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let spans: [WeekPosterSpan] = shifts.filter { $0.start >= day && $0.start < next && $0.end > $0.start }
                .sorted { $0.start < $1.start }
                .map { (s: ShiftFact) -> WeekPosterSpan in
                    let clock: DateComponents = calendar.dateComponents([.hour, .minute], from: s.start)
                    let start: Int = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
                    return WeekPosterSpan(activity: s.activity, start: start, end: start + s.minutes)
                }
            let c: DateComponents = calendar.dateComponents([.weekday, .day], from: day)
            let name: String = DonneesText.weekdays[max(0, min(6, (c.weekday ?? 1) - 1))]
            return WeekPosterDay(day: day, name: String(name.prefix(3)).capitalized, number: "\(c.day ?? 1)", spans: spans)
        }
    }

    /// « 11 h de taf ». Nil sans taf.
    var total: String? { return workMinutes == 0 ? nil : Formatting.duration(minutes: workMinutes) + " de taf" }

    /// Heures montrées par la grille : de quoi tout voir, et jamais moins de dix heures de haut.
    var hours: ClosedRange<Int> {
        let spans: [WeekPosterSpan] = days.flatMap { $0.spans }
        guard let first = spans.map({ $0.start }).min(), let last = spans.map({ $0.end }).max() else { return 8...20 }
        let low: Int = first / 60
        let high: Int = min(24, (last + 59) / 60)
        if high - low >= 10 { return low...high }
        let start: Int = max(0, min(low, 24 - 10))
        return start...(start + 10)
    }

    /// Lignes du tableau de gare : une par créneau, une par jour de repos.
    var lines: Int { return days.reduce(0) { $0 + max(1, $1.spans.count) } }

    /// « 18:00 », sur 24 h même quand ça finit le lendemain.
    static func clock(_ minutes: Int) -> String {
        let m: Int = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// « 18h », « 8h30 » : comme on l'écrit à la main.
    static func short(_ minutes: Int) -> String {
        let m: Int = ((minutes % 1440) + 1440) % 1440
        return m % 60 == 0 ? "\(m / 60)h" : String(format: "%dh%02d", m / 60, m % 60)
    }

    /// Toute l'affiche en phrases, pour VoiceOver.
    var spoken: String {
        let lines: [String] = days.map { (d: WeekPosterDay) -> String in
            let what: String = d.spans.isEmpty ? "repos" : d.spans.map {
                "\($0.activity.title) de \(WeekPoster.clock($0.start)) à \(WeekPoster.clock($0.end))"
            }.joined(separator: ", ")
            return "\(d.name) \(d.number), \(what)"
        }
        return ([title] + lines).joined(separator: ". ")
    }

    // MARK: Affichettes

    private static let wheel: [Character] = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:")

    /// La lettre montrée pendant que l'affichette tourne : elle passe par celles d'avant et s'arrête sur la bonne.
    static func flap(_ target: Character, stepsLeft: Int) -> Character {
        guard stepsLeft > 0, let index = wheel.firstIndex(of: target) else { return target }
        return wheel[((index - stepsLeft) % wheel.count + wheel.count) % wheel.count]
    }
}
