import Foundation

extension AppFacts {
    /// Tes employeurs et tes lieux de taf : leur nom devant une heure parle d'un créneau.
    var jobNames: [String] { return employers.map { $0.name } + places.filter { $0.type == .taf }.map { $0.name } }
}

/// « dentiste jeudi 15h », « foot mardi 18h 20h », « resto avec Léa samedi 20h » : un moment à toi, posé au planning sans compter d'heures de taf. Pur.
struct PersonalMoment: Equatable {
    let name: String
    let start: Date
    let end: Date
    /// La fin n'est pas écrite : durée habituelle de ce genre de moment.
    var isGuessedEnd: Bool = false
    /// « Tous les mardis » : le début des fois suivantes, celle de `start` non comprise.
    var later: [Date] = []
    /// Chaque semaine, et pas seulement deux jours cités.
    var isWeekly: Bool = false
    /// Une semaine sur deux.
    var isAlternate: Bool = false
    /// Aucune date de fin écrite : quatre semaines.
    var isOpenEnded: Bool = false

    /// Chaque fois, dans l'ordre. L'heure reste la même au changement d'heure.
    var all: [DateInterval] {
        let length: TimeInterval = end.timeIntervalSince(start)
        return ([start] + later).map { DateInterval(start: $0, duration: length) }
    }

    /// « Foot, mardi 19 janvier », « Foot, tous les mardis ».
    func title(calendar: Calendar) -> String {
        if later.isEmpty { return "\(name), \(DonneesText.day(start, calendar: calendar))" }
        if !isWeekly { return "\(name), \(DonneesText.joined(all.map { DonneesText.day($0.start, calendar: calendar) }))" }
        // Du lundi au dimanche.
        let indexes: Set<Int> = Set(all.map { (calendar.component(.weekday, from: $0.start) + 5) % 7 })
        let days: [String] = indexes.sorted().map { DonneesText.weekdays[($0 + 1) % 7] + "s" }
        if isAlternate, let day = indexes.min(), indexes.count == 1 { return "\(name), un \(DonneesText.weekdays[(day + 1) % 7]) sur deux" }
        return "\(name), tous les \(DonneesText.joined(days))"
    }

    /// « 4 fois, jusqu'au mardi 9 février ». Nil : une seule fois.
    func repeatText(calendar: Calendar) -> String? {
        guard isWeekly, let last = later.last else { return nil }
        return "\(later.count + 1) fois, jusqu'au \(DonneesText.day(last, calendar: calendar))"
    }

    /// Ce qui n'est jamais du taf, avec sa durée habituelle en minutes et son dessin.
    private static let kinds: [(stems: [String], minutes: Int, symbol: String)] = [
        (["dentist", "orthodon", "medecin", "docteur", "doctor", "ophtalmo", "dermato", "kine", "osteo", "psy", "psycho", "vaccin", "infirm", "hopital", "ordonnance"], 60, "cross.case.fill"),
        (["coiffeu", "barbier", "ongle", "tatou"], 60, "scissors"),
        (["foot", "basket", "tennis", "rugby", "hand", "volley", "padel", "match", "entrainement", "sport", "muscu", "salle", "fitness", "piscine", "natation", "danse", "judo", "boxe", "escalade", "yoga",
           "equitation", "cheval", "poney", "footing", "running", "velo", "horse"], 90, "figure.run"),
        (["resto", "restaurant", "repas", "diner", "dejeuner", "brunch", "mcdo", "pizza", "raclette", "barbecue"], 120, "fork.knife"),
        (["cine", "cinema", "film", "theatre", "repetition", "spectacle", "musee", "expo"], 150, "popcorn.fill"),
        (["soiree", "anniv", "anniversaire", "fete", "boite", "apero", "mariage", "concert", "festival", "bar"], 180, "party.popper.fill"),
        (["revision", "reviser", "revise", "bosser mes cours"], 120, "book.fill"),
        (["train", "avion", "bus", "covoit", "blablacar", "vol"], 60, "tram.fill"),
        (["fac", "lycee", "amphi", "td", "tp"], 120, "graduationcap.fill"),
        (["piano", "guitare", "batterie", "chorale", "solfege", "repete"], 60, "music.note"),
        (["famille", "demenag", "messe", "jeux", "balade", "rando", "shopping"], 120, "star.fill"),
        (["rdv", "rendez", "banque", "visite", "reunion", "entretien"], 60, "calendar")
    ]
    /// Un moment daté sans heure, « dentiste mardi » : la même phrase avec une heure, à corriger. Nil : autre chose.
    static func missingHour(_ query: String, now: Date, calendar: Calendar) -> String? {
        let words: [String] = DonneesText.words(query)
        guard words.count <= 8, !query.contains("?"), !words.contains(where: { asking.contains($0) && $0 != "j" }), !DonneesText.hasStem(words, excluded) else { return nil }
        guard words.contains(where: { (word: String) -> Bool in kinds.contains { $0.stems.contains { word.hasPrefix($0) } } }), QuickTyping.day(words, now: now, calendar: calendar) != nil else { return nil }
        if !DonneesText.matches("\\d{1,2} ?(?:h|:)", in: query.lowercased()).isEmpty { return nil }
        let kept: String = query.trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
            .replacingOccurrences(of: "^(?:j['\u{2019}]ai|il y a|y a) (?:une? |le |la |l['\u{2019}])?", with: "", options: [.regularExpression, .caseInsensitive])
        return kept + " 14h"
    }

    /// La phrase parle du taf, ou demande quelque chose.
    private static let excluded: [String] = ["boss", "travail", "taf", "boulot", "shift", "service", "creneau", "planning", "horaire", "fini", "commenc", "embauch", "debauch", "pointe", "badge", "session",
                                             "conge", "malade", "repos", "absen", "retard", "ouvertur", "fermetur", "caisse", "inventaire", "rayon", "reveil", "pause", "heure", "corrige", "supprime", "change",
                                             "decale", "annule", "avance", "deplace", "arriv", "pars", "sorti", "venu"]
    private static let asking: Set<String> = ["je", "tu", "on", "suis", "est", "quoi", "quand", "combien", "quel", "quelle", "quels", "comment", "pourquoi", "qui", "ou", "faut", "peux", "dois", "que", "euro", "euros"]
    private static let opening: Set<String> = ["note", "noter", "notes", "ajoute", "ajouter", "rappelle", "rappelle-moi", "moi", "mets", "j'ai", "jai", "ai", "un", "une", "mon", "ma", "le", "la", "l'", "a", "pour", "avoir", "prevu"]
    private static let closing: Set<String> = ["le", "la", "a", "de", "du", "pour", "ce", "cet", "cette", "vers", "des", "et"]
    private static let dayWords: Set<String> = ["demain", "apres-demain", "aujourd'hui", "aujourdhui", "prochain", "prochaine", "matin", "aprem", "soir", "midi", "apres-midi", "janvier", "fevrier", "mars", "avril", "mai",
                                                "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]

    private static let usualTimes: [String: Int] = ["matin": 600, "midi": 750, "aprem": 900, "apres-midi": 900, "soir": 1200]

    static func symbol(_ name: String) -> String { return kind(name)?.symbol ?? "star.fill" }

    private static func kind(_ name: String) -> (stems: [String], minutes: Int, symbol: String)? {
        let words: [String] = name.split(whereSeparator: { !$0.isLetter }).map { ModuleCatalog.normalize(String($0)) }
        return kinds.first { (one: (stems: [String], minutes: Int, symbol: String)) -> Bool in words.contains { word in one.stems.contains { $0.count <= 4 ? word == $0 : word.hasPrefix($0) } } }
    }

    /// `jobs` : tes employeurs et tes lieux de taf. Leur nom devant une heure, c'est un créneau.
    static func read(_ query: String, jobs: [String] = [], subjects: [String] = [], now: Date, calendar: Calendar) -> PersonalMoment? {
        if query.contains("?") { return nil }
        let every: PlanningEvery? = PlanningEvery.find(query, now: now, calendar: calendar)
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        var spoken: String = query
        if let every = every {
            // Le nom garde ses accents : seuls les mots de la répétition s'enlèvent.
            let ending: String = query.range(of: "\\s+jusqu.*$", options: options).map { String(query[$0]) } ?? ""
            // Une fin écrite que l'app n'a pas su lire, ou des heures après elle : rien plutôt qu'à côté.
            if every.until == nil && !ending.isEmpty || !DonneesText.matches("\\d\\s?h", in: ending).isEmpty { return nil }
            spoken = query.replacingOccurrences(of: "\\b(?:tous les|chaque)\\s+", with: "", options: options)
                .replacingOccurrences(of: "\\b(?:un|1)\\s+([a-z]+di|dimanche)s?\\s+sur\\s+(?:deux|2)\\b", with: "$1", options: options)
                .replacingOccurrences(of: "\\b(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)s\\b", with: "$1", options: options)
                .replacingOccurrences(of: "\\s+jusqu.*$", with: "", options: options)
        }
        spoken = spoken.replacingOccurrences(of: "(\\d{1,2} ?h ?\\d{0,2}) ?jusqu['\u{2019}][àa] ", with: "$1 à ", options: options)
        // « Cours jusqu'à 17h demain » : une fin sans début.
        if spoken.range(of: "\\bjusqu", options: options) != nil, DonneesText.matches("\\d{1,2} ?(?:h|:)", in: spoken.lowercased()).count < 2 { return nil }
        // « Muscu lundi et jeudi 18h » : la même heure, plusieurs jours.
        let words: [String] = DonneesText.words(spoken)
        let named: [String] = DonneesText.weekdays.filter { words.contains($0) }
        var found: [PersonalMoment] = []
        for name in named.count > 1 ? named : [""] {
            var line: String = spoken
            for other in named where !name.isEmpty && other != name {
                line = line.replacingOccurrences(of: "(?:,|\\bet\\b)?\\s*\\b\(other)\\b", with: " ", options: options)
            }
            guard let one = once(line, jobs: jobs, subjects: subjects, now: now, calendar: calendar) else { return nil }
            found.append(one)
        }
        guard var first = found.min(by: { $0.start < $1.start }) else { return nil }
        let starts: [Date] = found.flatMap { (one: PersonalMoment) -> [Date] in
            guard let every = every else { return [one.start] }
            let time: DateComponents = calendar.dateComponents([.hour, .minute], from: one.start)
            return every.dates(from: one.start, now: now, calendar: calendar).compactMap { calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: $0) }
        }
        first.later = starts.filter { $0 > first.start }.sorted()
        first.isWeekly = every != nil
        first.isAlternate = every?.step == 2
        first.isOpenEnded = every != nil && every?.until == nil
        return first
    }

    private static func once(_ query: String, jobs: [String], subjects: [String], now: Date, calendar: Calendar) -> PersonalMoment? {
        if query.contains("?") || query.contains("€") || query.contains("=") || query.contains("\n") || query.count > 90 { return nil }
        // « J'ai le temps d'aller à la salle ce soir » est une question, même sans son point.
        if (" " + DonneesText.words(query).joined(separator: " ") + " ").contains(" j ai le temps ") { return nil }
        let text: String = query.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\\bapr[eè]s[ -]demain\\b", with: "après-demain", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\bapr[eè]s[ -]midi\\b", with: "après-midi", options: [.regularExpression, .caseInsensitive])
            // « À midi » est une heure. « Jeudi midi » reste le repas.
            .replacingOccurrences(of: "(?<![\\p{L}\\d])(?:à|a) midi\\b", with: "à 12h", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "(\\d{1,2}) (?:h|heures?)\\b", with: "$1h", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\b(\\d{1,2}h) ([0-5]\\d)\\b(?!\\s*h|h|:|/)", with: "$1$2", options: .regularExpression)
            .replacingOccurrences(of: "([\\dh])\\s*[-–]\\s*(\\d)", with: "$1 $2", options: .regularExpression)
        var names: [String] = []
        var days: [String] = []
        var times: [Int] = []
        for piece in text.split(whereSeparator: { $0 == " " || $0 == "," }).map({ String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".!;")) }) where !piece.isEmpty {
            let word: String = ModuleCatalog.normalize(piece)
            if let time = minutes(word) { times.append(time); continue }
            let isDay: Bool = DonneesText.weekdays.contains(word) || dayWords.contains(word) || word.range(of: "^\\d{1,2}(er)?(/\\d{1,2}(/\\d{2,4})?)?$", options: .regularExpression) != nil
            if isDay {
                while let last = names.last, closing.contains(ModuleCatalog.normalize(last)) { names.removeLast() }
                days.append(word)
            } else {
                names.append(piece)
            }
        }
        // « Resto vendredi soir » : une heure habituelle, à changer ensuite.
        let isLoose: Bool = times.isEmpty
        if isLoose, let part = days.compactMap({ usualTimes[$0] }).first, names.contains(where: { kind($0) != nil }) { times = [part] }
        // « Ciné 20h », sans jour : ce soir, si l'heure n'est pas passée.
        if days.isEmpty, let hour = times.first, isSure(names.joined(separator: " ")), calendar.startOfDay(for: now).addingTimeInterval(Double(hour) * 60) > now { days = ["aujourd'hui"] }
        guard !days.isEmpty, times.count == 1 || times.count == 2 else { return nil }
        // « 10h de sommeil », « 3h avec Léa » : une durée, pas une heure.
        if !isLoose, times.count == 1, times[0] < 360 || text.range(of: "\\d(?:h|h\\d{2}) d(?:e |')", options: [.regularExpression, .caseInsensitive]) != nil { return nil }
        while let first = names.first, opening.contains(ModuleCatalog.normalize(first)) { names.removeFirst() }
        while let last = names.last, closing.contains(ModuleCatalog.normalize(last)) { names.removeLast() }
        if let first = names.first, let range = first.range(of: "^(?:l'|d'|j')", options: [.regularExpression, .caseInsensitive]) { names[0] = String(first[range.upperBound...]) }
        let folded: [String] = names.flatMap { ModuleCatalog.normalize($0).split(whereSeparator: { !$0.isLetter }).map { String($0) } }
        let name: String = names.joined(separator: " ")
        guard !names.isEmpty, names.count <= 7, name.count >= 3, name.count <= 48, name.rangeOfCharacter(from: .decimalDigits) == nil,
              !folded.contains(where: { asking.contains($0) || isWork($0) }) else { return nil }
        let own: [String] = jobs.map { ModuleCatalog.normalize($0) }.filter { $0.count >= 3 }
        let line: String = ModuleCatalog.normalize(name)
        if own.contains(where: { line.contains($0) || $0.split(separator: " ").contains { $0.count >= 4 && folded.contains(String($0)) } }) { return nil }
        // « Maths lundi » seul parle d'un devoir ou d'un cours déjà posé ; avec ses deux heures, c'est un cours.
        // « Sport ce soir 19h » : le soir, ou sans EPS à l'emploi du temps, c'est ta séance.
        let isTraining: Bool = folded == ["sport"] && (times[0] >= 18 * 60 || !subjects.contains { ["sport", "eps"].contains(ModuleCatalog.normalize($0)) })
        if folded.count == 1, times.count == 1, !isTraining, (subjects + QuickWish.usualSubjects).contains(where: { ModuleCatalog.normalize($0) == folded[0] }) { return nil }
        guard let day = day(days, now: now, calendar: calendar), var start = calendar.date(bySettingHour: times[0] / 60, minute: times[0] % 60, second: 0, of: day) else { return nil }
        // « Réunion mardi 9h », dit un mardi à midi : la semaine d'après.
        if start <= now, days.contains(where: { DonneesText.weekdays.contains($0) }) { start = calendar.date(byAdding: .day, value: 7, to: start) ?? start }
        if start <= now { return nil }
        let known: (stems: [String], minutes: Int, symbol: String)? = kind(name)
        var end: Date = start.addingTimeInterval(Double((known?.minutes ?? 60) * 60))
        if times.count == 2 {
            let length: Int = (times[1] - times[0] + 1440) % 1440
            if length < 10 || length > 14 * 60 { return nil }
            // Deux heures sans mot reconnu : peut-être un créneau, l'appelant tranche.
            end = start.addingTimeInterval(Double(length) * 60)
        }
        return PersonalMoment(name: DonneesText.capitalized(name), start: start, end: end, isGuessedEnd: times.count == 1)
    }

    /// « Il manque l'heure » : ce que la phrase ne dit pas encore.
    static func missing(_ line: String) -> String? {
        let text: String = ModuleCatalog.normalize(line)
        var hasTime: Bool = text.range(of: "\\b\\d{1,2} ?(?:h|:\\d)", options: .regularExpression) != nil
        let words: [String] = text.split(whereSeparator: { $0 == " " }).map { String($0) }
        let hasDay: Bool = words.contains { DonneesText.weekdays.contains($0) || dayWords.contains($0) } || text.range(of: "\\d/\\d|\\ble \\d", options: .regularExpression) != nil
        if !hasTime, words.contains(where: { usualTimes[$0] != nil }), kind(line) != nil { hasTime = true }
        if hasDay && hasTime { return nil }
        return hasDay ? "Il manque l'heure" : (hasTime ? "Il manque le jour" : "Il manque le jour et l'heure")
    }

    /// Un mot de la liste : jamais un créneau de taf, même avec deux heures.
    static func isSure(_ name: String) -> Bool {
        let folded: String = ModuleCatalog.normalize(name)
        if QuickWish.usualSubjects.contains(where: { ModuleCatalog.normalize($0) == folded }) { return true }
        return kind(name) != nil || (" " + name.lowercased()).contains(" avec ")
    }

    private static func isWork(_ word: String) -> Bool { return ["parti", "partie", "partis", "partir"].contains(word) || excluded.contains { word.hasPrefix($0) } }

    /// « 15h », « 9h30 », « 18:45 ».
    private static func minutes(_ word: String) -> Int? {
        if word == "minuit" { return 0 }
        guard word.range(of: "^\\d{1,2}(?:h(?:\\d{2})?|:\\d{2})$", options: .regularExpression) != nil else { return nil }
        let parts: [Int] = word.split(whereSeparator: { $0 == "h" || $0 == ":" }).compactMap { Int($0) }
        guard let hour = parts.first, hour < 24 else { return nil }
        let minute: Int = parts.count > 1 ? parts[1] : 0
        return minute < 60 ? hour * 60 + minute : nil
    }

    /// Le jour écrit, lu comme dans un planning. « Ce soir » : aujourd'hui.
    private static func day(_ words: [String], now: Date, calendar: Calendar) -> Date? {
        let moments: Set<String> = ["matin", "aprem", "soir", "midi", "apres-midi"]
        let named: [String] = words.filter { !moments.contains($0) }
        let today: Date = calendar.startOfDay(for: now)
        if named.isEmpty || named == ["aujourd'hui"] || named == ["aujourdhui"] { return today }
        if named == ["demain"] { return calendar.date(byAdding: .day, value: 1, to: today) }
        if named == ["apres-demain"] { return calendar.date(byAdding: .day, value: 2, to: today) }
        // « 14 » se lit « le 14 », « 20/03 » « le 20 mars ».
        let parts: [String] = named.flatMap { (word: String) -> [String] in
            let numbers: [Int] = word.split(separator: "/").compactMap { Int($0) }
            if numbers.count >= 2, (1...12).contains(numbers[1]) { return ["le", "\(numbers[0])", DonneesText.fold(DonneesText.months[numbers[1] - 1])] }
            return numbers.count == 1 || word.hasSuffix("er") && word.first?.isNumber == true ? ["le", word] : [word]
        }
        if let date = AskContext.namedDay(parts, now: now, calendar: calendar, future: true) { return calendar.startOfDay(for: date) }
        guard let date = DonneesText.weekdayDate(parts, now: now, calendar: calendar, future: true) else { return nil }
        // « Samedi prochain » dit un mardi reste ce samedi-là.
        return calendar.startOfDay(for: date)
    }
}
