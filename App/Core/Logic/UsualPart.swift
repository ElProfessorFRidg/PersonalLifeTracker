import Foundation

/// « Nuit lundi », « je suis du matin mardi et jeudi », « de nuit la semaine prochaine » : sans heure dite, ton horaire d'habitude pour ce moment-là. Pur.
enum UsualPart: String, CaseIterable {
    case morning = "matin"
    case noon = "midi"
    case afternoon = "aprem"
    case evening = "soir"
    case night = "nuit"

    /// « Du soir » : le créneau qui finit tard. Une nuit compte au moins trois heures entre minuit et 6 h.
    static func of(_ slot: DateInterval, calendar: Calendar) -> UsualPart {
        if AskNights.isNight(ShiftFact(start: slot.start, end: slot.end, activity: .work), calendar: calendar) { return .night }
        let start: Int = calendar.component(.hour, from: slot.start)
        if start < 10 { return .morning }
        let end: Int = calendar.component(.hour, from: slot.end)
        if start < 13, calendar.isDate(slot.start, inSameDayAs: slot.end), end <= 16 { return .noon }
        return start < 16 ? .afternoon : .evening
    }

    private static let link: Set<String> = ["je", "bosse", "suis", "taffe", "travaille", "fais", "taf", "service", "garde", "de", "du", "d", "la", "le", "l", "et", "que", "jours"]

    static func read(_ typed: String, facts: AppFacts, now: Date, calendar: Calendar) -> [DateInterval]? {
        guard !typed.contains("?") else { return nil }
        let text: String = " " + DonneesText.words(PlanningMessageParser.oneNight(typed)).joined(separator: " ").replacingOccurrences(of: "apres midi", with: "aprem").replacingOccurrences(of: "nuits", with: "nuit") + " "
        let words: [String] = text.split(separator: " ").map { String($0) }
        let parts: [UsualPart] = allCases.filter { words.contains($0.rawValue) }
        // « Lundi matin » peut être une question : il faut « du matin », « nuit » ou deux moments.
        let isSaid: Bool = parts.count > 1 || parts == [.night] || parts.contains { text.contains(" du \($0.rawValue) ") || text.contains(" d \($0.rawValue) ") }
        guard let first = parts.first, isSaid, words.count <= 14 else { return nil }
        let names: [String] = DonneesText.weekdays.filter { words.contains($0) }
        let isWeek: Bool = text.contains(" semaine prochaine ") || text.contains(" semaine pro ")
        let date: [String] = words.filter { $0.allSatisfy { $0.isNumber } || DonneesText.months.map { DonneesText.fold($0) }.contains($0) }
        let known: Set<String> = link.union(parts.map { $0.rawValue }).union(names).union(date).union(["demain", "semaine", "prochaine", "pro"])
        guard words.allSatisfy({ known.contains($0) }) else { return nil }
        let habits: [DateInterval] = LivedShifts.intervals(facts, now: now, calendar: calendar)
        var days: [Date] = names.compactMap { DonneesText.weekdayDate([$0], now: now, calendar: calendar, future: true) }
        if days.isEmpty, !isWeek, let day = QuickTyping.day(words, now: now, calendar: calendar) { days = [day] }
        if isWeek {
            guard days.isEmpty, let monday = calendar.date(byAdding: .day, value: 7, to: PlanningRules.weekStart(for: now, calendar: calendar)) else { return nil }
            // Les jours où tu fais ce moment-là d'habitude.
            let seen: [Int] = habits.filter { of($0, calendar: calendar) == first }.map { ScheduleTextParser.weekdayIndex($0.start, calendar) }
            days = (0..<7).filter { (day: Int) in seen.filter { $0 == day }.count >= 2 }.compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
        }
        guard !days.isEmpty else { return nil }
        var slots: [DateInterval] = []
        for day in days.sorted() {
            // Ce jour a déjà du taf : la phrase le demande plus qu'elle ne le note.
            if facts.shifts.contains(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }) { return nil }
            for part in parts {
                guard let slot = usual(part, on: day, habits: habits, calendar: calendar), slot.start > now else { return nil }
                slots.append(slot)
            }
        }
        return slots
    }

    /// L'horaire le plus fréquent de ce moment, ce jour de la semaine d'abord. Deux fois au moins, sinon c'est un hasard.
    private static func usual(_ part: UsualPart, on day: Date, habits: [DateInterval], calendar: Calendar) -> DateInterval? {
        let same: [DateInterval] = habits.filter { of($0, calendar: calendar) == part }
        let weekday: Int = ScheduleTextParser.weekdayIndex(day, calendar)
        func best(_ list: [DateInterval]) -> DateInterval? {
            func key(_ slot: DateInterval) -> [Int] {
                let clock: DateComponents = calendar.dateComponents([.hour, .minute], from: slot.start)
                return [(clock.hour ?? 0) * 60 + (clock.minute ?? 0), Int(slot.duration / 60)]
            }
            let groups: [[Int]: [DateInterval]] = Dictionary(grouping: list, by: key)
            guard let top = groups.filter({ $0.value.count >= 2 }).max(by: { ($0.value.count, $1.key[0]) < ($1.value.count, $0.key[0]) }) else { return nil }
            let start: Date = ScheduleTextParser.date(day: day, minutes: top.key[0], calendar: calendar)
            return DateInterval(start: start, end: start.addingTimeInterval(TimeInterval(top.key[1] * 60)))
        }
        return best(same.filter { ScheduleTextParser.weekdayIndex($0.start, calendar) == weekday }) ?? best(same)
    }
}
