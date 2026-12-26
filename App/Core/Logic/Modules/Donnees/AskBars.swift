import Foundation

/// Une barre sous une réponse en chiffres.
struct AskBar: Equatable {
    /// Sous la barre : « lun. », « 12 », « Août ».
    let label: String
    /// Lu par VoiceOver : « lundi 4 janvier ».
    let spoken: String
    let value: Double
    let text: String
    var isMain: Bool = false
}

/// Les heures d'une période, découpées à la bonne taille : une semaine en jours, un mois en semaines, une année en mois. Pur.
enum AskBars {
    static func hours(_ p: DateInterval, kind: ActivityType, facts: AppFacts, now: Date, calendar: Calendar) -> [AskBar] {
        let days: Int = Int((p.duration / 86_400).rounded())
        guard days > 1, days <= 366 else { return [] }
        var bars: [AskBar] = []
        var cursor: Date = p.start
        while cursor < p.end, bars.count < 16 {
            let slot: DateInterval = days <= 8 ? FactPeriods.day(cursor, calendar: calendar) : (days <= 62 ? FactPeriods.week(cursor, calendar: calendar) : FactPeriods.month(cursor, calendar: calendar))
            guard slot.end > cursor else { return [] }
            let part: DateInterval = DateInterval(start: max(slot.start, p.start), end: min(slot.end, p.end))
            let minutes: Int = part.start > now ? 0 : facts.minutes(in: part, activity: kind, now: now, calendar: calendar)
            bars.append(bar(minutes, from: part.start, days: days, calendar: calendar))
            cursor = slot.end
        }
        // Une seule barre pleine ne compare rien.
        return bars.filter { $0.value > 0 }.count < 2 ? [] : marked(bars)
    }

    /// Les huit dernières semaines finies, pour une moyenne.
    static func weeks(kind: ActivityType, facts: AppFacts, now: Date, calendar: Calendar) -> [AskBar] {
        let all: [AskBar] = (1...8).reversed().map { (offset: Int) -> AskBar in
            let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: -offset)
            return bar(facts.minutes(in: week, activity: kind, now: now, calendar: calendar), from: week.start, days: 31, calendar: calendar)
        }
        let noted: [AskBar] = Array(all.drop(while: { $0.value == 0 }))
        return noted.filter { $0.value > 0 }.count < 2 ? [] : marked(noted)
    }

    /// Le plus haut ressort.
    static func marked(_ bars: [AskBar]) -> [AskBar] {
        guard let top = bars.indices.max(by: { bars[$0].value < bars[$1].value }) else { return bars }
        var list: [AskBar] = bars
        list[top].isMain = true
        return list
    }

    private static func bar(_ minutes: Int, from start: Date, days: Int, calendar: Calendar) -> AskBar {
        let day: Int = calendar.component(.day, from: start)
        let month: String = DonneesText.months[calendar.component(.month, from: start) - 1]
        let weekday: String = DonneesText.weekdays[calendar.component(.weekday, from: start) - 1]
        let text: String = minutes == 0 ? "" : Formatting.duration(minutes: minutes)
        if days <= 8 { return AskBar(label: DonneesText.capitalized(String(weekday.prefix(3))), spoken: "\(weekday) \(day) \(month)", value: Double(minutes), text: text) }
        if days <= 62 { return AskBar(label: "\(day)/\(calendar.component(.month, from: start))", spoken: "semaine du \(day) \(month)", value: Double(minutes), text: text) }
        return AskBar(label: String(month.prefix(1)).uppercased(), spoken: month, value: Double(minutes), text: text)
    }
}
