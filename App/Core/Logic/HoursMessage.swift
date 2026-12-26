import Foundation

/// Le message « voici mes heures » d'une semaine ou d'un mois, prêt pour le taf. Pur : jamais d'argent, jamais de session en cours.
struct HoursMessage: Equatable {
    let text: String
    let minutes: Int
    let days: Int
    let waiting: Int
    var isEmpty: Bool { return days == 0 }

    static func make(_ interval: DateInterval, isMonth: Bool, facts: AppFacts, withStudy: Bool, withClock: Bool, now: Date, calendar: Calendar) -> HoursMessage {
        let kept: [SessionFact] = facts.sessions.filter { (s: SessionFact) -> Bool in
            s.end != nil && s.start >= interval.start && s.start < interval.end && (s.activity == .work || (withStudy && s.activity == .education))
        }.sorted { $0.start < $1.start }
        let days: [Date] = Set(kept.map { calendar.startOfDay(for: $0.start) }).sorted()
        func seconds(_ list: [SessionFact]) -> Int { return list.reduce(0) { $0 + $1.countedSeconds(base: facts.base, now: now, calendar: calendar) } }
        func hours(_ list: [SessionFact]) -> String { return Formatting.duration(seconds: seconds(list)) }
        func total(_ list: [SessionFact]) -> String {
            if !withStudy { return hours(list) }
            return [ActivityType.work, .education].compactMap { (kind: ActivityType) -> String? in
                let own: [SessionFact] = list.filter { $0.activity == kind }
                return own.isEmpty ? nil : "\(kind == .work ? "taf" : "cours") \(hours(own))"
            }.joined(separator: ", ")
        }
        var lines: [String] = ["Bonjour, voici mes heures \(name(interval, isMonth: isMonth, calendar: calendar)) :"]
        for day in days {
            let own: [SessionFact] = kept.filter { calendar.isDate($0.start, inSameDayAs: day) }
            let clocks: String = own.map { "\(Formatting.clock($0.start, calendar: calendar)) à \(Formatting.clock($0.end ?? $0.start, calendar: calendar))" }.joined(separator: " et ")
            let label: String = DonneesText.capitalized(DonneesText.ordinal(HoursSummaryText.dayLabel(day, calendar: calendar)))
            let mark: String = own.contains(where: { !$0.isConfirmed }) ? " (à confirmer)" : ""
            lines.append("\(label) : \(withClock ? clocks + ", " : "")\(total(own))\(mark)")
        }
        if days.count > 1 { lines.append("Total : \(total(kept)) en \(days.count) jours.") }
        return HoursMessage(text: lines.joined(separator: "\n"), minutes: seconds(kept) / 60, days: days.count, waiting: kept.filter { !$0.isConfirmed }.count)
    }

    /// « du 21 au 27 décembre », « du 28 décembre au 3 janvier », « d'octobre ».
    static func name(_ interval: DateInterval, isMonth: Bool, calendar: Calendar) -> String {
        func month(_ date: Date) -> String { return DonneesText.months[max(0, min(11, calendar.component(.month, from: date) - 1))] }
        func number(_ date: Date) -> String {
            let day: Int = calendar.component(.day, from: date)
            return day == 1 ? "1er" : "\(day)"
        }
        if isMonth {
            let name: String = month(interval.start)
            return (name.first.map { "aeiou".contains($0) } ?? false ? "d'" : "de ") + name
        }
        let last: Date = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        let isSame: Bool = month(interval.start) == month(last)
        return "du \(number(interval.start))\(isSame ? "" : " " + month(interval.start)) au \(number(last)) \(month(last))"
    }

    /// Ce qu'on envoie le plus souvent en ouvrant l'écran : le mois quand il se termine, sinon la semaine. Le début d'une période montre celle d'avant.
    static func suggested(now: Date, sendsMonthly: Bool, calendar: Calendar) -> (isMonth: Bool, offset: Int) {
        let day: Int = calendar.component(.day, from: now)
        let isLast: Bool = FactPeriods.day(now, calendar: calendar).end >= FactPeriods.month(now, calendar: calendar).end
        if sendsMonthly || isLast || day <= 2 { return (true, day <= 5 ? -1 : 0) }
        let weekday: Int = calendar.component(.weekday, from: now)
        return (false, weekday == 2 || weekday == 3 ? -1 : 0)
    }
}
