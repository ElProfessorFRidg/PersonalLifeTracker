import Foundation

/// Rappels qui disent ce qui vient, pas « viens voir » : la fin de semaine, la semaine suivante, un jour férié. Pur.
enum WeekAheadRules {
    /// La veille du premier jour choisi. Au milieu de la fin de semaine, c'est la suivante qui compte.
    static func weekend(facts: AppFacts, selected: Set<Int>, hour: Int, now: Date, calendar: Calendar) -> ModuleReminder? {
        if selected.isEmpty || selected.count == 7 { return nil }
        var from: Date = calendar.startOfDay(for: now)
        for _ in 0..<3 {
            var day: Date = from
            // Les jours restants d'une fin de semaine commencée sont déjà connus.
            while selected.contains(BilansStats.weekdayIndex(day, calendar: calendar)) { day = next(day, calendar) }
            let block: [Date] = BilansStats.nextBlock(selected: selected, from: day, calendar: calendar)
            guard let first = block.first, let last = block.last, let eve = calendar.date(byAdding: .day, value: -1, to: first),
                  let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: eve) else { return nil }
            if date > now { return ModuleReminder(key: "eve", date: date, title: "Ta fin de semaine", body: days(block, facts: facts, calendar: calendar)) }
            from = next(last, calendar)
        }
        return nil
    }

    /// Le dimanche, la semaine qui commence le lendemain. nil sans rien de prévu.
    static func week(facts: AppFacts, hour: Int, now: Date, calendar: Calendar) -> ModuleReminder? {
        for offset in 1...2 {
            let coming: DateInterval = FactPeriods.week(now, calendar: calendar, offset: offset)
            guard let sunday = calendar.date(byAdding: .day, value: -1, to: coming.start),
                  let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: sunday) else { return nil }
            if date <= now { continue }
            guard let body = summary(coming, facts: facts, calendar: calendar) else { return nil }
            return ModuleReminder(key: "week", date: date, title: "Ta semaine", body: body)
        }
        return nil
    }

    /// « 12 h 00 de taf sur 3 jours, 20 h 00 de cours. Ça commence lundi, Cours à 08:00. »
    static func summary(_ week: DateInterval, facts: AppFacts, calendar: Calendar) -> String? {
        let list: [ShiftFact] = facts.shifts.filter { $0.start >= week.start && $0.start < week.end && ($0.activity == .work || $0.activity == .education) }
            .sorted { $0.start < $1.start }
        guard let first = list.first else { return nil }
        var parts: [String] = []
        for (kind, name) in [(ActivityType.work, "taf"), (ActivityType.education, "cours")] {
            let mine: [ShiftFact] = list.filter { $0.activity == kind }
            if mine.isEmpty { continue }
            let count: Int = Set(mine.map { calendar.startOfDay(for: $0.start) }).count
            parts.append("\(Formatting.duration(minutes: mine.reduce(0) { $0 + $1.minutes })) de \(name)" + (kind == .work ? " sur \(DonneesText.plural(count, "jour", "jours"))" : ""))
        }
        return "\(parts.joined(separator: ", ")). Ça commence \(weekday(first.start, calendar)), \(first.activity.title) à \(Formatting.clock(first.start, calendar: calendar))."
    }

    /// Trois jours avant un férié : est-ce que tu bosses ce jour-là ?
    static func holiday(_ day: Date, facts: AppFacts, calendar: Calendar) -> String {
        let text: String = days([day], facts: facts, calendar: calendar)
        return facts.shifts.contains { $0.start >= day } ? text : "\(DonneesText.capitalized(DonneesText.day(day, calendar: calendar))). Pas encore de planning."
    }

    /// « Samedi : Taf 10:00 à 18:00. Dimanche : rien de prévu. »
    static func days(_ block: [Date], facts: AppFacts, calendar: Calendar) -> String {
        return block.map { (day: Date) -> String in
            let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
            let list: [String] = facts.shifts.filter { $0.start >= interval.start && $0.start < interval.end }.sorted { $0.start < $1.start }
                .map { "\($0.activity.title) \(Formatting.clock($0.start, calendar: calendar)) à \(Formatting.clock($0.end, calendar: calendar))" }
            return "\(DonneesText.capitalized(weekday(day, calendar))) : \(list.isEmpty ? "rien de prévu" : list.joined(separator: ", "))."
        }.joined(separator: " ")
    }

    private static func weekday(_ day: Date, _ calendar: Calendar) -> String {
        return DonneesText.weekdays[calendar.component(.weekday, from: day) - 1]
    }

    private static func next(_ day: Date, _ calendar: Calendar) -> Date {
        return calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
    }
}
