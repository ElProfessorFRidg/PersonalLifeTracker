import Foundation

/// « 2h de sport jeudi », « trouve 1h30 pour réviser ce week-end » : une durée sans heure, l'app cherche le trou. Pur.
struct TimeWish: Equatable {
    let name: String
    let minutes: Int
    /// Les jours possibles, dans l'ordre.
    let days: [Date]
    /// « Matin », « soir » : les heures où chercher.
    var hours: ClosedRange<Int> = TimeWish.wholeDay

    static let wholeDay: ClosedRange<Int> = 8...22
    private static let parts: [(words: Set<String>, hours: ClosedRange<Int>)] = [(["matin", "matinee"], 8...13), (["midi"], 11...15), (["aprem", "apresmidi"], 13...19), (["soir", "soiree"], 18...23)]
    private static let verbs: Set<String> = ["trouve", "trouver", "trouves", "cale", "caler", "case", "caser", "place", "placer", "mets", "mettre", "bloque", "bloquer", "prevois", "prevoir", "ajoute", "ajouter", "garde", "garder", "reserve", "reserver"]
    private static let small: Set<String> = ["moi", "me", "m", "un", "une", "creneau", "trou", "de", "d", "du", "des", "pour", "faire", "le", "la", "l", "ce", "cette", "cet", "en", "a", "au", "dans", "mon", "ma", "mes", "je", "veux", "voudrais", "dois", "j", "ai", "besoin"]
    /// Déjà fait, ou pas à toi : l'heure travaillée se note ailleurs.
    private static let excluded: [String] = ["taf", "boss", "travail", "boulot", "fini", "commenc", "arriv", "debut", "ouvr", "ferm", "pause", "retard", "sup", "session", "shift", "creneaux", "planning", "sommeil", "dorm", "route", "trajet", "fait", "eu", "moins", "plus", "manqu", "par", "avant", "apres", "chaque", "tous", "conduite", "hier", "dernier", "derniere"]

    static func read(_ line: String, jobs: [String] = [], now: Date, calendar: Calendar) -> TimeWish? {
        let folded: String = ModuleCatalog.normalize(line)
        // « Quand est-ce que je peux caler 2h de sport ? »
        let asksWhen: Bool = folded.contains("quand") && (folded.contains("je peux") || folded.contains("je pourrais") || folded.contains("caler") || folded.contains("caser"))
        if line.contains("?") && !asksWhen || line.contains("€") || line.contains("=") || line.contains("\n") || line.count > 80 || (folded.contains("combien") && !asksWhen) { return nil }
        let text: String = (" " + folded.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "?", with: " ") + " ")
            .replacingOccurrences(of: "\\bapres[ -]midi\\b", with: "apresmidi", options: .regularExpression)
            .replacingOccurrences(of: " deux heures", with: " 2 heures").replacingOccurrences(of: " trois heures", with: " 3 heures").replacingOccurrences(of: " une demi-heure", with: " 30 min").replacingOccurrences(of: " une demi heure", with: " 30 min")
        // Une durée tout de suite suivie de « de », ou annoncée par un verbe.
        guard let found = DonneesText.matches("\\s(?:(\\d{1,2})\\s?(?:h|heures?)\\s?([0-5]\\d)?|(\\d{1,3})\\s?(?:min|mn|minutes?)|(une)\\s(?:petite\\s)?heure(?:\\s(et demie))?)(?=\\s)", in: text).first,
              let place = text.range(of: found[0]) else { return nil }
        func part(_ index: Int) -> String { return index < found.count ? found[index] : "" }
        let minutes: Int = !part(3).isEmpty ? Int(part(3)) ?? 0 : (!part(4).isEmpty ? (part(5).isEmpty ? 60 : 90) : (Int(part(1)) ?? 0) * 60 + (Int(part(2)) ?? 0))
        guard (15...480).contains(minutes) else { return nil }
        let before: [String] = split(String(text[..<place.lowerBound]))
        let after: [String] = split(String(text[place.upperBound...]))
        let asks: Bool = before.contains { verbs.contains($0) } || before.contains("veux") || before.contains("voudrais") || before.contains("besoin") || asksWhen
        // « Sport 2h jeudi » : deux heures du matin n'existe pas pour le sport.
        let isNamedFirst: Bool = !asks && !before.isEmpty && !part(1).isEmpty && minutes <= 300 && !after.isEmpty
        guard isNamedFirst || asks || before.isEmpty, isNamedFirst || before.allSatisfy({ verbs.contains($0) || small.contains($0) || asksWhen && ["quand", "est", "ce", "que", "peux", "pourrais", "avoir"].contains($0) }), let first = after.first, isNamedFirst || ["de", "d", "du", "pour", "avec"].contains(first) else { return nil }

        let today: Date = calendar.startOfDay(for: now)
        func shifted(_ count: Int) -> Date { return calendar.date(byAdding: .day, value: count, to: today) ?? today }
        let weekday: Int = (calendar.component(.weekday, from: now) + 5) % 7
        let rest: String = " " + after.joined(separator: " ") + " "
        var days: [Date] = []
        var said: Set<String> = []
        if rest.contains(" semaine prochaine ") {
            days = (0..<7).map { shifted(7 - weekday + $0) }
            said = ["semaine", "prochaine"]
        } else if rest.contains(" week end ") || after.contains("weekend") {
            days = [5, 6].filter { $0 >= weekday }.map { shifted($0 - weekday) }
            said = ["week", "end", "weekend"]
        } else if rest.contains(" cette semaine ") {
            days = (weekday..<7).map { shifted($0 - weekday) }
            said = ["semaine"]
        } else if rest.contains(" apres demain ") {
            days = [shifted(2)]
            said = ["apres", "demain"]
        } else if after.contains("demain") {
            days = [shifted(1)]
            said = ["demain"]
        } else if let name = after.first(where: { DonneesText.weekdays.contains($0) }), let day = DonneesText.weekdayDate([name], now: now, calendar: calendar, future: true) {
            days = [calendar.startOfDay(for: day)]
            said = [name]
        } else if after.contains("aujourd") || after.contains("ce") || after.contains("cet") || after.contains("cette") {
            guard after.contains("aujourd") || parts.contains(where: { !$0.words.isDisjoint(with: after) }) else { return nil }
            days = [today]
            said = ["aujourd", "hui"]
        } else if asks {
            days = (0..<7).map { shifted($0) }
        }
        if days.isEmpty { return nil }

        let time: (words: Set<String>, hours: ClosedRange<Int>)? = parts.first { !$0.words.isDisjoint(with: after) }
        let rested: [String] = after.filter { !said.contains($0) && time?.words.contains($0) != true }
        if isNamedFirst && !rested.allSatisfy({ small.contains($0) }) { return nil }
        let words: [String] = isNamedFirst ? before : rested
        // Un autre nombre : une heure ou une date, la phrase dit autre chose.
        if words.contains(where: { $0.contains(where: { $0.isNumber }) }) || words.contains(where: { word in word == "cours" || excluded.contains { $0.count <= 3 ? word == $0 : word.hasPrefix($0) } }) { return nil }
        let kept: [String] = words.filter { !small.contains($0) }
        let own: [String] = jobs.map { ModuleCatalog.normalize($0) }
        guard !kept.isEmpty, words.count <= 7, !own.contains(where: { (job: String) in kept.contains { $0.count >= 4 && job.contains($0) } }) else { return nil }
        let name: String = typed(words, in: line)
        return name.count < 3 ? nil : TimeWish(name: name, minutes: minutes, days: days, hours: time?.hours ?? wholeDay)
    }

    private static func split(_ text: String) -> [String] { return text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) } }

    /// Le nom comme écrit, avec ses accents, sans les petits mots du bord.
    private static func typed(_ words: [String], in line: String) -> String {
        var left: ArraySlice<String> = words[...]
        // « Avec Léa » se garde en entier.
        while let first = left.first, small.contains(first) { left = left.dropFirst() }
        while let last = left.last, small.contains(last) { left = left.dropLast() }
        var names: [String] = []
        for piece in line.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map({ String($0) }) where left.first == ModuleCatalog.normalize(piece) {
            names.append(piece)
            left = left.dropFirst()
        }
        return DonneesText.capitalized(names.joined(separator: " "))
    }

    // MARK: Le trou

    private static let step: Int = 30
    /// Entre deux choses : le temps d'y aller.
    private static let margin: Int = 30

    /// L'heure où ça se fait d'habitude, en minutes : le sport le soir, le reste l'après-midi.
    private var usual: Int { return min(max(["figure.run", "party.popper.fill", "popcorn.fill"].contains(PersonalMoment.symbol(name)) ? 18 : 14, hours.lowerBound + (hours == TimeWish.wholeDay ? 0 : 1)), hours.upperBound) * 60 }

    /// Les départs possibles, quatre au plus : un par jour d'abord, sinon espacés dans la journée. Le meilleur en premier.
    func options(facts: AppFacts, now: Date, calendar: Calendar) -> [Date] {
        var list: [(start: Date, cost: Int, day: Int)] = []
        for (index, day) in days.enumerated() {
            for start in starts(on: day, facts: facts, now: now, calendar: calendar) {
                let minute: Int = calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)
                list.append((start, abs(minute - usual), index))
            }
        }
        var result: [Date] = []
        if days.count > 1 {
            // Le meilleur de chaque jour, les jours vides de taf d'abord.
            let best: [(start: Date, cost: Int, day: Int)] = Dictionary(grouping: list, by: { $0.day }).compactMap { $0.value.min { ($0.cost, $0.start) < ($1.cost, $1.start) } }
            func load(_ day: Int) -> Int { return Int(TimeWish.busy(facts, on: days[day], calendar: calendar).reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 60) }
            result = best.sorted { (load($0.day) / 120, $0.day) < (load($1.day) / 120, $1.day) }.prefix(4).map { $0.start }
        }
        let gap: Double = Double(max(90, min(minutes, 180)) * 60)
        for one in list.sorted(by: { ($0.cost, $0.start) < ($1.cost, $1.start) }) where result.count < 4 && !result.contains(where: { abs($0.timeIntervalSince(one.start)) < gap }) { result.append(one.start) }
        return result
    }


    private func starts(on day: Date, facts: AppFacts, now: Date, calendar: Calendar) -> [Date] {
        guard let from = calendar.date(bySettingHour: hours.lowerBound, minute: 0, second: 0, of: day), let to = calendar.date(bySettingHour: hours.upperBound, minute: 0, second: 0, of: day) else { return [] }
        let busy: [StudyBusy] = TimeWish.busy(facts, on: day, calendar: calendar)
        let gaps: [StudyBusy] = StudySlotsRules.freeIntervals(from: from, to: to, busy: busy, marginMinutes: TimeWish.margin)
        let length: Double = Double(minutes) * 60
        return stride(from: 0, to: (hours.upperBound - hours.lowerBound) * 60, by: TimeWish.step).compactMap { (minute: Int) -> Date? in
            let start: Date = from.addingTimeInterval(Double(minute) * 60)
            let end: Date = start.addingTimeInterval(length)
            return start >= now.addingTimeInterval(1_800) && gaps.contains { $0.start <= start && end <= $0.end } ? start : nil
        }
    }

    /// Ce qui est déjà pris ce jour-là.
    static func busy(_ facts: AppFacts, on day: Date, calendar: Calendar) -> [StudyBusy] {
        let next: Date = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let list: [StudyBusy] = facts.withoutLeaveShifts(calendar: calendar).shifts.map { StudyBusy(start: $0.start, end: $0.end) } + facts.sessions.map { StudyBusy(start: $0.start, end: $0.end ?? $0.start) }
        return StudySlotsRules.merged(list.filter { $0.end > day && $0.start < next })
    }

    func moment(at start: Date) -> PersonalMoment { return PersonalMoment(name: name, start: start, end: start.addingTimeInterval(Double(minutes) * 60)) }
}
