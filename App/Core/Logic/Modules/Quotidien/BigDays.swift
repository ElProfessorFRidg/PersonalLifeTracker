import Foundation

/// Ce que tu attends : un concert, le permis, un départ. Gardé dans un petit fichier du téléphone.
struct BigDay: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var date: Date
    /// Nil : choisi d'après le nom.
    var symbol: String? = nil
    /// Jours restants à la dernière visite : les pages passées depuis se détachent.
    var seenDays: Int? = nil
}

struct BigDaysData: Codable, Equatable {
    var days: [BigDay] = []

    private static let file: JSONFileStore<BigDaysData> = JSONFileStore<BigDaysData>(fileName: "module_big_day.json")

    static func load() -> BigDaysData { return file.load(defaultValue: BigDaysData()) }
    func save() { BigDaysData.file.save(self) }
}

/// Compte les jours, et ce que le planning met avant. Pur.
enum BigDays {
    /// Au-delà, les pages ne se détachent pas une par une : on attendrait pour rien.
    static let mostPages: Int = 5

    static let symbols: [String] = ["star.fill", "music.note", "airplane", "gift.fill", "car.fill", "heart.fill", "sportscourt.fill", "graduationcap.fill", "gamecontroller.fill", "tent.fill"]

    private static let words: [(symbol: String, words: [String])] = [
        ("music.note", ["concert", "festival", "soiree", "boite", "dj"]),
        ("airplane", ["vol", "avion", "voyage", "vacances", "depart", "week-end", "weekend"]),
        ("gift.fill", ["anniversaire", "anniv", "noel", "cadeau", "naissance"]),
        ("car.fill", ["permis", "conduite", "code", "voiture", "scooter"]),
        ("heart.fill", ["mariage", "rdv", "rencard", "couple", "saint-valentin"]),
        ("sportscourt.fill", ["match", "tournoi", "competition", "course", "finale", "ski"]),
        ("graduationcap.fill", ["bac", "examen", "examens", "partiel", "partiels", "diplome", "resultats", "oral", "rentree"]),
        ("gamecontroller.fill", ["jeu", "gta", "console", "sortie", "drop"]),
        ("tent.fill", ["camping", "rando", "scout", "colo"])
    ]

    static func symbol(_ day: BigDay) -> String { return day.symbol ?? guess(day.name) }

    static func guess(_ name: String) -> String {
        let typed: [String] = ModuleCatalog.normalize(name).split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map { String($0) }
        return words.first(where: { (group: (symbol: String, words: [String])) in !Set(group.words).isDisjoint(with: typed) })?.symbol ?? "star.fill"
    }

    private static let monthNames: String = "janvier|f[eé]vrier|mars|avril|mai|juin|juillet|ao[uû]t|septembre|octobre|novembre|d[eé]cembre"
    private static let monthKeys: [String] = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]

    /// « concert de Zoé le 12 mars », « permis 14/01 ». Seulement ce qui s'attend, avec un jour et un mois : le reste peut parler du planning.
    static func read(_ said: String, now: Date, calendar: Calendar) -> (name: String, date: Date)? {
        // « Bac blanc du 1er au 5 février » : le jour où ça commence.
        let line: String = said.replacingOccurrences(of: "\\bdu\\s+(\\d{1,2})(?:er)?\\s+au\\s+\\d{1,2}(?:er)?(\\s+(?:\(monthNames))|\\s*/\\s*\\d{1,2})", with: "le $1$2", options: [.regularExpression, .caseInsensitive])
        let pattern: String = "(^|\\s)(le\\s+)?((lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\\s+)?\\d{1,2}(er)?(\\s+(\(monthNames))|\\s*/\\s*\\d{1,2})(?=$|[\\s,.])"
        guard let range = line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return later(line, now: now, calendar: calendar) }
        let part: String = ModuleCatalog.normalize(String(line[range]))
        let numbers: [Int] = part.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let named: Int? = monthKeys.firstIndex { part.hasSuffix($0) }.map { $0 + 1 }
        guard let day = numbers.first, let month = named ?? numbers.dropFirst().first else { return nil }
        var name: String = line
        name.removeSubrange(range)
        name = name.split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " :,.-"))
        // Un chiffre de plus : une heure ou un montant, ce n'est plus un jour J.
        guard name.count >= 3, name.count <= 40, name.rangeOfCharacter(from: .decimalDigits) == nil, guess(name) != "star.fill" else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let year: Int = calendar.component(.year, from: today)
        for next in year...(year + 1) {
            guard let date = calendar.date(from: DateComponents(year: next, month: month, day: day)), calendar.component(.day, from: date) == day,
                  calendar.component(.month, from: date) == month, date >= today else { continue }
            return (title(name), date)
        }
        return nil
    }

    /// « J'ai un examen » : le jour s'appelle « Examen ».
    static func title(_ name: String) -> String {
        if name.range(of: "(?i)^(?:je (?:suis|serai|pars) en vacances|(?:les |mes )?vacances (?:commencent|d[ée]butent))$", options: .regularExpression) != nil { return "Vacances" }
        let short: String = name.replacingOccurrences(of: "(?i)^(?:(?:j['’]ai|y a|il y a|on a|je passe)\\s+)(?:(?:une?|mon|ma|mes|le|la|des)\\s+)?|\\s+(?:c['’]est|est|tombe)$", with: "", options: .regularExpression)
        return DonneesText.capitalized(short.count >= 3 ? short : name)
    }

    /// « permis dans 3 semaines ».
    private static func later(_ line: String, now: Date, calendar: Calendar) -> (name: String, date: Date)? {
        // « Anniversaire de Tom le 12 » : le prochain 12.
        if let found = DonneesText.matches("(?i)^\\s*((?:l['’])?anniv(?:ersaire)?\\b.{2,30}?)\\s+(?:c['’]est\\s+)?le\\s+(\\d{1,2})(?:er)?[\\s.!]*$", in: line).first, found.count > 2, let day = Int(found[2]), (1...31).contains(day),
           found[1].rangeOfCharacter(from: .decimalDigits) == nil {
            let today: Date = calendar.startOfDay(for: now)
            if calendar.component(.day, from: today) == day { return (title(found[1]), today) }
            return calendar.nextDate(after: today, matching: DateComponents(day: day), matchingPolicy: .strict).map { (title(found[1]), calendar.startOfDay(for: $0)) }
        }
        guard let found = DonneesText.matches("(?i)^\\s*(\\S.*?)\\s+dans\\s+(\\d{1,3})\\s+(jours?|semaines?|mois)\\s*$", in: line).first, let count = Int(found[2]), count > 0 else { return nil }
        let name: String = found[1]
        let unit: String = found[3].lowercased()
        guard name.count >= 3, name.count <= 40, name.rangeOfCharacter(from: .decimalDigits) == nil, guess(name) != "star.fill",
              let date = calendar.date(byAdding: unit == "mois" ? .month : .day, value: unit.hasPrefix("semaine") ? count * 7 : count, to: calendar.startOfDay(for: now)) else { return nil }
        return (title(name), date)
    }

    /// « anniv de Léa samedi », « concert demain soir » : le prochain, sans chiffre.
    static func near(_ line: String, now: Date, calendar: Calendar) -> (name: String, date: Date)? {
        if line.contains("?") { return nil }
        let days: String = DonneesText.weekdays.joined(separator: "|")
        guard let found = DonneesText.matches("(?i)^\\s*(\\S.*?)\\s+(?:c'est\\s+|ce\\s+)?(\(days)|demain|apr[eè]s[- ]demain)(?:\\s+(?:prochain|soir|midi|matin|apr[eè]s[- ]midi))?[\\s.!]*$", in: line).first else { return nil }
        let name: String = found[1]
        guard name.count >= 3, name.count <= 40, name.rangeOfCharacter(from: .decimalDigits) == nil, guess(name) != "star.fill" else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let word: String = ModuleCatalog.normalize(found[2])
        var ahead: Int = word == "demain" ? 1 : 2
        if let index = DonneesText.weekdays.firstIndex(of: word) { ahead = (index + 1 - calendar.component(.weekday, from: today) + 7) % 7 }
        // « Samedi » dit un samedi : le suivant.
        if ahead == 0 { ahead = 7 }
        return calendar.date(byAdding: .day, value: ahead, to: today).map { (title(name), $0) }
    }

    static func daysLeft(_ day: BigDay, now: Date, calendar: Calendar) -> Int {
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day.date)).day ?? 0
    }

    /// Ceux qui arrivent, le plus proche d'abord. Puis les passés, le dernier d'abord.
    static func ordered(_ data: BigDaysData, now: Date, calendar: Calendar) -> [BigDay] {
        let today: Date = calendar.startOfDay(for: now)
        return data.days.filter { $0.date >= today }.sorted { $0.date < $1.date } + data.days.filter { $0.date < today }.sorted { $0.date > $1.date }
    }

    static func next(_ data: BigDaysData, now: Date, calendar: Calendar) -> BigDay? {
        return ordered(data, now: now, calendar: calendar).first(where: { daysLeft($0, now: now, calendar: calendar) >= 0 })
    }

    /// « Demain », « Dans 12 jours », « Il y a 3 jours ».
    static func when(_ days: Int) -> String {
        switch days {
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        case -1: return "Hier"
        default: return days > 0 ? "Dans \(days) jours" : "Il y a \(-days) jours"
        }
    }

    /// Les pages à détacher en ouvrant, de la plus vieille à celle d'aujourd'hui. Une seule la première fois.
    static func pages(seen: Int?, left: Int) -> [Int] {
        let from: Int = min(left + mostPages, max(left, seen ?? left + 1))
        return Array(stride(from: from, through: left, by: -1))
    }

    /// Ce qu'il y a d'ici là.
    struct Before: Equatable {
        var shifts: Int = 0
        var minutes: Int = 0
        /// Jours sans taf, demain compris, le jour J exclu.
        var freeDays: Int = 0
        /// Tu bosses ou t'as cours le jour même.
        var clash: ShiftFact? = nil
    }

    static func before(_ day: BigDay, facts: AppFacts, now: Date, calendar: Calendar) -> Before {
        let end: Date = calendar.startOfDay(for: day.date)
        let known: [ShiftFact] = facts.shifts.filter { !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
        let work: [ShiftFact] = known.filter { $0.activity == .work && $0.start > now && $0.start < end }
        var result: Before = Before(shifts: work.count, minutes: work.reduce(0) { $0 + $1.minutes })
        let busy: Set<Date> = Set(known.filter { $0.activity == .work }.map { calendar.startOfDay(for: $0.start) })
        var date: Date = calendar.startOfDay(for: now)
        while let following = calendar.date(byAdding: .day, value: 1, to: date), following < end {
            if !busy.contains(following) { result.freeDays += 1 }
            date = following
        }
        if end >= calendar.startOfDay(for: now) {
            result.clash = known.filter { ($0.activity == .work || $0.activity == .education) && calendar.isDate($0.start, inSameDayAs: end) && $0.end > now }.min { $0.start < $1.start }
        }
        return result
    }

    /// Une case par jour, du lundi de cette semaine au dimanche du jour J. Vide au-delà de six semaines : trop petit pour se lire.
    static func grid(_ day: BigDay, now: Date, calendar: Calendar) -> [Date] {
        let left: Int = daysLeft(day, now: now, calendar: calendar)
        guard left > 0 else { return [] }
        let first: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let last: Date = PlanningRules.weekStart(for: day.date, calendar: calendar)
        let weeks: Int = Int((last.timeIntervalSince(first) / (7 * 86_400)).rounded()) + 1
        if weeks > 6 { return [] }
        return (0..<weeks * 7).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }

    static func clashText(_ shift: ShiftFact) -> String {
        return shift.activity == .work ? "Tu bosses ce jour-là" : "T'as cours ce jour-là"
    }

    static func hours(_ shift: ShiftFact, calendar: Calendar) -> String {
        return "\(Formatting.clock(shift.start, calendar: calendar)) à \(Formatting.clock(shift.end, calendar: calendar))"
    }

    // MARK: Rappels et propositions

    /// La veille à 18 h.
    static func reminders(_ data: BigDaysData, facts: AppFacts, now: Date, calendar: Calendar) -> [ModuleReminder] {
        let list: [ModuleReminder] = ordered(data, now: now, calendar: calendar).compactMap { (one: BigDay) -> ModuleReminder? in
            guard let eve = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: one.date)),
                  let date = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: eve), date > now else { return nil }
            let body: String = before(one, facts: facts, now: now, calendar: calendar).clash.map { "\(clashText($0)) de \(hours($0, calendar: calendar))" } ?? "Rien d'autre au planning."
            return ModuleReminder(key: one.id, date: date, title: "Demain : \(one.name)", body: body)
        }
        return Array(list.prefix(6))
    }

    /// Du taf ce jour-là se dit tôt, tant que tu peux encore échanger. Sinon, les trois derniers jours.
    static func nudge(_ data: BigDaysData, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        for one in ordered(data, now: now, calendar: calendar) {
            let left: Int = daysLeft(one, now: now, calendar: calendar)
            if left < 0 || left > 21 { continue }
            if let clash = before(one, facts: facts, now: now, calendar: calendar).clash {
                return ModuleNudge(id: "big_day-clash-\(one.id)-\(Int(clash.start.timeIntervalSince1970))", moduleID: "big_day", priority: 72, symbol: symbol(one), tone: .danger,
                                   title: one.name, message: "\(clashText(clash)), \(hours(clash, calendar: calendar))")
            }
            if left <= 3 {
                return ModuleNudge(id: "big_day-\(one.id)\(left == 0 ? "-jour" : "")", moduleID: "big_day", priority: left == 0 ? 78 : 50, symbol: symbol(one), tone: .accent,
                                   title: one.name, message: when(left))
            }
        }
        return nil
    }
}
