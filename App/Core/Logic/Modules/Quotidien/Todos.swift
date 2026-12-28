import Foundation

enum TodoRepeat: String, Codable, CaseIterable, Identifiable {
    case never
    case week
    case month

    var id: String { return rawValue }
    var title: String {
        switch self {
        case .never: return "Jamais"
        case .week: return "Chaque semaine"
        case .month: return "Chaque mois"
        }
    }
}

/// Le moment du taf où y penser.
enum TodoCue: String, Codable, CaseIterable, Identifiable {
    case arriving
    case leaving

    var id: String { return rawValue }
    var title: String { return self == .arriving ? "En arrivant au taf" : "En sortant du taf" }
}

/// « Rendre les clés vendredi ». Gardé dans un petit fichier du téléphone.
struct Todo: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var text: String
    /// Début du jour. Nil : un jour.
    var day: Date? = nil
    /// L'heure demandée, en minutes. Nil : l'app choisit un moment où t'es libre.
    var minutes: Int? = nil
    var cue: TodoCue? = nil
    var repeats: TodoRepeat = .never
    var made: Date
    var doneAt: Date? = nil
}

struct TodosData: Codable, Equatable {
    var items: [Todo] = []
    /// Les moments où quelque chose a été fait : une boule de papier chacun.
    var tosses: [Date] = []

    private static let file: JSONFileStore<TodosData> = JSONFileStore<TodosData>(fileName: "module_todos.json")

    static func load() -> TodosData { return file.load(defaultValue: TodosData()) }
    func save() { TodosData.file.save(self) }
}

/// Module todos : ce qu'il faut penser à faire, et quand le rappeler. Pur.
enum Todos {
    static let moduleID: String = "todos"
    static let category: String = "plt.todo"
    static let doneActionID: String = "plt.todo.done"
    static let hourActionID: String = "plt.todo.hour"
    static let laterActionID: String = "plt.todo.later"

    // MARK: Lire une phrase

    private static let opening: String = "^\\s*(?:(?:note|ajoute)\\s*:?\\s+)?(?:rappelle[- ]moi|rappelle|(?:n')?oublie(?:r)? pas|ne pas oublier|pense[rz]?|(?:il )?faut que je|(?:il )?faut|je dois|faut pas que j'oublie|à faire|a faire|todo)\\s*:?\\s+(?:de\\s+(?=\\S)|d'|à\\s+|a\\s+|que je dois\\s+|qu'il faut\\s+)?"
    /// Un ordre simple avec un jour suffit : « payer le loyer le 5 ».
    private static let verbs: Set<String> = ["lire", "relire", "apprendre", "terminer", "rediger", "payer", "appeler", "rappeler", "rendre", "envoyer", "recuperer", "reserver", "repondre", "imprimer", "signer", "laver", "ranger", "renouveler", "declarer", "deposer", "poster",
                                             "demander", "prendre", "ramener", "rapporter", "apporter", "amener", "faire", "acheter", "chercher", "sortir", "nettoyer", "remplir", "annuler", "resilier", "regler", "virer", "rembourser", "prevenir",
                                             "ecrire", "finir", "preparer", "charger", "changer", "vider", "arroser", "commander", "retirer", "donner", "passer", "aller", "inscrire", "telecharger", "scanner", "commander"]
    /// Le taf et les cours ont leur planning.
    private static let elsewhere: [String] = ["boss", "travaill", "taffer", "revis", "dormir", "lever", "coucher", "gagn"]

    static func isOrder(_ word: String) -> Bool { return verbs.contains(word) }

    /// « Faut que j'appelle la CAF » se note « Appeler la CAF ».
    private static let spoken: [String: String] = [
        "appelle": "appeler", "rappelle": "rappeler", "aille": "aller", "fasse": "faire", "prenne": "prendre", "rende": "rendre", "paye": "payer", "paie": "payer", "envoie": "envoyer", "achete": "acheter", "finisse": "finir",
        "demande": "demander", "reponde": "répondre", "ecrive": "écrire", "mette": "mettre", "sorte": "sortir", "passe": "passer", "range": "ranger", "lave": "laver", "imprime": "imprimer", "signe": "signer", "reserve": "réserver",
        "recupere": "récupérer", "renouvelle": "renouveler", "commande": "commander", "cherche": "chercher", "change": "changer", "rembourse": "rembourser", "previenne": "prévenir", "remplisse": "remplir", "inscrive": "inscrire",
        "resilie": "résilier", "annule": "annuler", "charge": "charger", "prepare": "préparer", "ramene": "ramener", "rapporte": "rapporter", "apporte": "apporter", "nettoie": "nettoyer", "vide": "vider", "voie": "voir", "parle": "parler"]

    private static func plain(_ said: String) -> String {
        let line: String = noted(said) ?? said
        let text: String = line.replacingOccurrences(of: "\u{2019}", with: "'")
        // « N'oublie pas mes chaussures » : les prendre.
        if let found = DonneesText.matches("(?i)^\\s*(?:n')?(?:oublie[rz]?|oublier) pas ((?:mon|ma|mes) .+)$", in: text).first ?? DonneesText.matches("(?i)^\\s*ne pas oublier ((?:mon|ma|mes) .+)$", in: text).first { return "rappelle-moi de prendre " + found[1] }
        guard let found = text.range(of: "^\\s*(?:il )?faut (?:absolument )?que (?:je |j')[^\\s]+", options: [.regularExpression, .caseInsensitive]),
              let verb = DonneesText.words(String(text[found])).last, let infinitive = spoken[verb] else { return line }
        return text.replacingCharacters(in: found, with: "faut \(infinitive)")
    }

    /// « Note : demander mes dispos », « note de rappeler Karim » : la même chose que « rappelle-moi de ». Nil : une vraie note.
    static func noted(_ line: String) -> String? {
        let text: String = line.replacingOccurrences(of: "\u{2019}", with: "'")
        guard let found = DonneesText.matches("(?i)^\\s*note\\s*:?\\s+(?:de |d')?((\\p{L}+)\\s.+)$", in: text).first, found.count > 2, isOrder(ModuleCatalog.normalize(found[2])) else { return nil }
        return "rappelle-moi de " + found[1]
    }

    /// La phrase demande un rappel, ou donne un ordre avec un jour.
    static func isAsked(_ line: String, hasMoment: Bool) -> Bool {
        if line.range(of: opening, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let first: String = DonneesText.words(line).first ?? ""
        return hasMoment && verbs.contains(first)
    }

    /// Dans la recherche ou avec Siri, il faut un « rappelle-moi » ou un ordre daté. Sur l'écran, tout est une chose à faire.
    static func typed(_ said: String, now: Date, calendar: Calendar) -> Todo? {
        let line: String = plain(said)
        if line.contains("?") || line.contains("=") || line.contains("\n") || line.count > 140 { return nil }
        guard let item = read(line, now: now, calendar: calendar) else { return nil }
        let words: [String] = DonneesText.words(item.text)
        if words.count < 2 || DonneesText.hasStem(Array(words.prefix(2)), elsewhere) { return nil }
        // « Faut finir à quelle heure » : une question sans point d'interrogation.
        if words.contains(where: { ["quoi", "combien", "quand", "quel", "quelle", "comment", "si"].contains($0) }) { return nil }
        // « Je dois laver ma tenue moi-même », « je dois déclarer mon job aux impôts » : tu demandes si t'es obligé.
        let folded: String = " " + DonneesText.words(line).joined(separator: " ") + " "
        if item.day == nil, item.minutes == nil, folded.hasPrefix(" je dois "), [" moi meme ", " aux impots ", " c est normal ", " c est legal ", " ou pas "].contains(where: { folded.contains($0) }) { return nil }
        // « Je dois 20 € à Paul » n'est pas un ordre.
        guard let first = words.first, verbs.contains(first) || (first.count > 3 && ["er", "ir", "re"].contains { first.hasSuffix($0) }) || line.lowercased().contains("rappelle") || line.lowercased().contains("que je ") else { return nil }
        if isAsked(line, hasMoment: item.day != nil || item.minutes != nil || item.cue != nil) { return item }
        // « Demain appeler la banque » : le jour d'abord. « Samedi finir à 18h » parle du taf.
        let opens: String = DonneesText.words(line).first ?? ""
        let isDayFirst: Bool = item.day != nil && (DonneesText.weekdays.contains(opens) || ["demain", "apres", "ce", "le"].contains(opens))
        let isWork: Bool = first == "finir" || DonneesText.hasStem(words, ["conge", "repos", "fermetur", "ouvertur", "creneau", "shift", "service", "inventaire", "horaire"])
        let hours: Int = DonneesText.matches("\\d{1,2} ?(?:h|-|:)", in: line.lowercased()).count
        return isDayFirst && verbs.contains(first) && !isWork && hours < 2 ? item : nil
    }

    static func read(_ line: String, now: Date, calendar: Calendar) -> Todo? {
        var text: String = " " + plain(line).replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: opening, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: CharacterSet(charactersIn: " .!,;")) + " "
        /// Enlève le morceau trouvé et rend ses groupes, sans accents.
        func take(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: "(?<=\\s)" + pattern + "(?=[\\s,])", options: [.caseInsensitive]),
                  let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let whole = Range(found.range, in: text) else { return nil }
            let groups: [String] = (0..<found.numberOfRanges).map { (index: Int) -> String in Range(found.range(at: index), in: text).map { ModuleCatalog.normalize(String(text[$0])) } ?? "" }
            text.replaceSubrange(whole, with: "")
            text = " " + text.trimmingCharacters(in: CharacterSet(charactersIn: " ,")) + " "
            return groups
        }
        let today: Date = calendar.startOfDay(for: now)
        let week: String = "(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)"
        let months: String = "(janvier|f[eé]vrier|mars|avril|mai|juin|juillet|ao[uû]t|septembre|octobre|novembre|d[eé]cembre)"
        let link: String = "(?:(?:pour|avant|d'ici|dès|des) )?"
        var item: Todo = Todo(text: "", made: now)

        // Le moment du taf.
        if take("(?:en arrivant|quand j'arrive|d[eè]s que j'arrive|en d[eé]but de service)(?: (?:au|[aà] mon) (?:taf|taff|boulot|travail|job))?") != nil { item.cue = .arriving }
        else if take("(?:apr[eè]s (?:le|mon) (?:taf|taff|boulot|travail|service)|(?:en sortant|quand je sors|en partant)(?: du (?:taf|taff|boulot|travail|job))?|(?:quand|d[eè]s que) j'ai fini(?: le (?:taf|boulot|travail))?|[aà] la d[eé]bauche)") != nil { item.cue = .leaving }
        else if take("(?:au|quand je suis au) (?:taf|taff|boulot)") != nil { item.cue = .arriving }

        // Ce qui revient.
        if let found = take("(?:tous les \(week)s|chaque \(week)|(?:toutes les|chaque) semaines?(?: le \(week))?)") {
            item.repeats = .week
            let name: String = found.dropFirst().first { !$0.isEmpty } ?? ""
            item.day = DonneesText.weekdays.firstIndex(of: name).flatMap { next(weekday: $0 + 1, from: today, calendar: calendar) }
        } else if let found = take("(?:le (\\d{1,2})(?:er)? (?:de chaque|du) mois|tous les (\\d{1,2})(?:er)?(?: du mois)?|(?:tous les|chaque) mois(?: le (\\d{1,2})(?:er)?)?)") {
            item.repeats = .month
            item.day = found.dropFirst().compactMap { Int($0) }.first.flatMap { next(day: $0, month: nil, from: today, calendar: calendar) }
        }

        // Dans 20 min, dans 3 jours.
        if let found = take("dans (\\d{1,3}|une|un|deux|trois) ?(minutes?|min|mn|heures?|h|jours?|semaines?|mois)") {
            let count: Int = Int(found[1]) ?? ["une": 1, "un": 1, "deux": 2, "trois": 3][found[1]] ?? 1
            let unit: Calendar.Component = found[2].hasPrefix("mi") || found[2] == "mn" ? .minute : (found[2].hasPrefix("h") ? .hour : (found[2].hasPrefix("j") ? .day : (found[2].hasPrefix("s") ? .weekOfYear : .month)))
            let date: Date = calendar.date(byAdding: unit, value: count, to: now) ?? now
            item.day = calendar.startOfDay(for: date)
            if unit == .minute || unit == .hour { item.minutes = clock(date, calendar: calendar) }
        }

        // L'heure.
        if item.minutes == nil, let found = take("(?:[aà] |vers |d[eè]s |avant )?(\\d{1,2}) ?(?:h|heures?|:)(?: ?([0-5]\\d))?"), let hour = Int(found[1]), hour < 24 {
            item.minutes = hour * 60 + (Int(found[2]) ?? 0)
        }
        if take("(?:[aà] |vers )midi") != nil { item.minutes = item.minutes ?? 12 * 60 }

        // Le jour.
        if item.day == nil {
            if take("\(link)apr[eè]s[- ]demain") != nil { item.day = calendar.date(byAdding: .day, value: 2, to: today) }
            else if take("\(link)demain") != nil { item.day = calendar.date(byAdding: .day, value: 1, to: today) }
            else if take("\(link)aujourd'?hui") != nil { item.day = today }
            else if let found = take("\(link)(?:le )?(?:\(week) )?(\\d{1,2})(?:er)? \(months)"), let day = Int(found[2]) {
                item.day = next(day: day, month: DonneesText.months.map { DonneesText.fold($0) }.firstIndex(of: found[3]).map { $0 + 1 }, from: today, calendar: calendar)
            } else if let found = take("\(link)(?:le )?(\\d{1,2})/(\\d{1,2})"), let day = Int(found[1]), let month = Int(found[2]), (1...12).contains(month) {
                item.day = next(day: day, month: month, from: today, calendar: calendar)
            } else if let found = take("\(link)(?:ce |le |au )?\(week)(?: (?:prochain|qui vient))?(?: (\\d{1,2}))?"), let index = DonneesText.weekdays.firstIndex(of: found[1]) {
                item.day = Int(found[2]).flatMap { next(day: $0, month: nil, from: today, calendar: calendar) } ?? next(weekday: index + 1, from: calendar.date(byAdding: .day, value: 1, to: today) ?? today, calendar: calendar)
            } else if let found = take("\(link)le (\\d{1,2})(?:er)?"), let day = Int(found[1]) {
                item.day = next(day: day, month: nil, from: today, calendar: calendar)
            } else if take("\(link)la semaine prochaine") != nil {
                item.day = calendar.date(byAdding: .day, value: 7, to: PlanningRules.weekStart(for: now, calendar: calendar))
            } else if take("\(link)(?:ce|le) week[- ]?end") != nil {
                item.day = next(weekday: 7, from: today, calendar: calendar)
            }
        }

        // Le bout de journée.
        if let found = take("(?:ce |cet |cette |le |en fin d')?(matin|matinee|midi|aprem|apr[eè]s[- ]midi|soir|soiree)") {
            let guess: Int = found[1].hasPrefix("matin") ? 9 : (found[1] == "midi" ? 12 : (found[1].hasPrefix("ap") ? 15 : 19))
            // « Demain matin à 8h » garde 8 h.
            if item.minutes == nil { item.minutes = guess * 60 }
        }
        // Une heure sans jour : la prochaine fois qu'elle sonne.
        if let minutes = item.minutes, item.day == nil, item.cue == nil {
            item.day = minutes > clock(now, calendar: calendar) ? today : calendar.date(byAdding: .day, value: 1, to: today)
        }
        if item.repeats != .never, item.day == nil { item.day = calendar.date(byAdding: .day, value: 1, to: today) }

        var name: [String] = text.split(separator: " ").map { String($0) }
        let loose: Set<String> = ["le", "la", "à", "a", "pour", "avant", "de", "du", "et", "vers", "au", "dès"]
        // « Rappelle-moi demain d'appeler la banque » : le lien reste tout seul devant.
        if name.count > 1, name[0].lowercased() == "de" { name.removeFirst() }
        if let first = name.first, first.lowercased().hasPrefix("d'"), first.count > 4 { name[0] = String(first.dropFirst(2)) }
        while name.count > 1, let last = name.last, loose.contains(last.lowercased()) { name.removeLast() }
        item.text = DonneesText.capitalized(name.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.")))
        return item.text.isEmpty ? nil : item
    }

    private static func clock(_ date: Date, calendar: Calendar) -> Int { return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }

    private static func next(weekday: Int, from: Date, calendar: Calendar) -> Date? {
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: from) }.first { calendar.component(.weekday, from: $0) == weekday }
    }

    /// Le 31 saute les mois trop courts.
    private static func next(day: Int, month: Int?, from today: Date, calendar: Calendar) -> Date? {
        guard (1...31).contains(day) else { return nil }
        let first: DateComponents = calendar.dateComponents([.year, .month], from: today)
        for offset in 0..<24 {
            guard let start = calendar.date(from: first), let one = calendar.date(byAdding: .month, value: offset, to: start), let date = calendar.date(byAdding: .day, value: day - 1, to: one) else { continue }
            if calendar.component(.day, from: date) != day || date < today { continue }
            if let month = month, calendar.component(.month, from: date) != month { continue }
            return date
        }
        return nil
    }

    // MARK: Quand sonner

    /// L'heure demandée, l'arrivée ou la sortie du taf, sinon un moment libre de la journée.
    static func ring(_ item: Todo, facts: AppFacts, now: Date, calendar: Calendar) -> Date? {
        if item.doneAt != nil { return nil }
        if let cue = item.cue {
            let shifts: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work && (cue == .arriving ? $0.start : $0.end) > now }.sorted { $0.start < $1.start }
            let day: Date = item.day ?? calendar.startOfDay(for: now)
            return shifts.first { $0.start >= day }.map { cue == .arriving ? $0.start : $0.end }
        }
        guard let day = item.day else { return nil }
        if let minutes = item.minutes { return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) }
        return free(on: day, made: item.made, facts: facts, calendar: calendar)
    }

    /// 10 h, sauf si tu bosses ou si t'as cours : alors juste après, ou juste avant quand ça finit trop tard.
    private static func free(on day: Date, made: Date, facts: AppFacts, calendar: Calendar) -> Date? {
        guard let ten = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day), let late = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day),
              let early = calendar.date(bySettingHour: 7, minute: 30, second: 0, of: day) else { return nil }
        let quarter: TimeInterval = 15 * 60
        // Noté le jour même : une heure pour souffler.
        let first: Date = calendar.isDate(made, inSameDayAs: day) ? max(ten, Date(timeIntervalSinceReferenceDate: ((made.timeIntervalSinceReferenceDate + 3600) / quarter).rounded(.up) * quarter)) : ten
        let busy: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { calendar.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
        var time: Date = first
        for one in busy where one.start.addingTimeInterval(-quarter) <= time && one.end > time { time = one.end.addingTimeInterval(10 * 60) }
        if time <= late { return time }
        guard let start = busy.first?.start else { return time }
        // Une journée pleine : avant de partir. À 23 h, le rappel tomberait dans les heures calmes et ne sonnerait jamais.
        let before: Date = max(early, start.addingTimeInterval(-3600))
        return before < start && before > made ? before : time
    }

    /// Début de clé d'un rappel à l'heure que tu as choisie : les heures calmes ne le retirent pas.
    static let askedKey: String = "asked-"

    /// Ce que la notification ajoute à la chose à faire.
    static func reminders(_ data: TodosData, facts: AppFacts, now: Date, calendar: Calendar) -> [ModuleReminder] {
        let rung: [(item: Todo, date: Date)] = open(data).compactMap { (item: Todo) in ring(item, facts: facts, now: now, calendar: calendar).map { (item, $0) } }
        return rung.filter { $0.date > now }.sorted { $0.date < $1.date }.prefix(12).map { (one: (item: Todo, date: Date)) -> ModuleReminder in
            let body: String = one.item.cue == .arriving ? "Tu commences." : (one.item.cue == .leaving ? "T'as fini, pense-y." : (one.item.minutes == nil ? "T'es libre là." : "C'est l'heure."))
            // L'heure demandée passe même tard, la sortie du taf aussi : à 23 h, c'est toi qui l'as choisie.
            let key: String = (one.item.minutes == nil && one.item.cue == nil ? "" : askedKey) + one.item.id
            return ModuleReminder(key: key, date: one.date, title: one.item.text, body: body, category: category, info: ["todoID": one.item.id])
        }
    }

    // MARK: La liste

    static func open(_ data: TodosData) -> [Todo] { return data.items.filter { $0.doneAt == nil } }

    static func done(_ data: TodosData) -> [Todo] { return data.items.filter { $0.doneAt != nil }.sorted { ($0.doneAt ?? $0.made) > ($1.doneAt ?? $1.made) } }

    /// Fait. Ce qui revient repart pour la fois d'après, le reste passe en bas.
    static func finish(_ id: String, in data: TodosData, now: Date, calendar: Calendar) -> TodosData {
        guard let index = data.items.firstIndex(where: { $0.id == id && $0.doneAt == nil }) else { return data }
        var result: TodosData = data
        result.tosses = data.tosses.filter { now.timeIntervalSince($0) < 60 * 86_400 } + [now]
        guard data.items[index].repeats != .never else {
            result.items[index].doneAt = now
            return trimmed(result, now: now)
        }
        let isWeekly: Bool = data.items[index].repeats == .week
        let today: Date = calendar.startOfDay(for: now)
        let from: Date = data.items[index].day ?? today
        for step in 1...120 {
            guard let day = calendar.date(byAdding: isWeekly ? .weekOfYear : .month, value: step, to: from), day > today else { continue }
            result.items[index].day = calendar.startOfDay(for: day)
            break
        }
        return result
    }

    /// Une chose faite reste un mois, trente au plus.
    static func trimmed(_ data: TodosData, now: Date) -> TodosData {
        var result: TodosData = data
        let kept: Set<String> = Set(done(data).filter { now.timeIntervalSince($0.doneAt ?? now) < 30 * 86_400 }.prefix(30).map { $0.id })
        result.items = data.items.filter { $0.doneAt == nil || kept.contains($0.id) }
        return result
    }

    static func tossed(_ data: TodosData, now: Date, calendar: Calendar) -> Int {
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        return data.tosses.filter { $0 >= week.start && $0 < week.end }.count
    }

    /// Le bouton touché sous la notification.
    static func answered(_ actionID: String, id: String, in data: TodosData, now: Date, calendar: Calendar) -> TodosData {
        guard let index = data.items.firstIndex(where: { $0.id == id && $0.doneAt == nil }) else { return data }
        var result: TodosData = data
        switch actionID {
        case doneActionID: return finish(id, in: data, now: now, calendar: calendar)
        case hourActionID:
            let date: Date = now.addingTimeInterval(3600)
            result.items[index].cue = nil
            result.items[index].day = calendar.startOfDay(for: date)
            result.items[index].minutes = clock(date, calendar: calendar)
        case laterActionID:
            result.items[index] = postponed(data.items[index], now: now, calendar: calendar)
        default: break
        }
        return result
    }

    /// Demain, l'heure reste la même. Pour le taf, le prochain créneau.
    static func postponed(_ item: Todo, now: Date, calendar: Calendar) -> Todo {
        var next: Todo = item
        next.day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        return next
    }

    struct Group: Equatable, Identifiable {
        let title: String
        let items: [Todo]
        var id: String { return title }
    }

    /// En retard, aujourd'hui, demain, le jour, au taf, un jour.
    static func groups(_ data: TodosData, now: Date, calendar: Calendar) -> [Group] {
        let today: Date = calendar.startOfDay(for: now)
        let list: [Todo] = open(data)
        let dated: [Todo] = list.filter { $0.day != nil }.sorted { ($0.day ?? today, $0.minutes ?? 0, $0.made) < ($1.day ?? today, $1.minutes ?? 0, $1.made) }
        var result: [Group] = []
        let late: [Todo] = dated.filter { ($0.day ?? today) < today }
        if !late.isEmpty { result.append(Group(title: "En retard", items: late)) }
        for one in dated where (one.day ?? today) >= today {
            let title: String = dayText(one.day ?? today, now: now, calendar: calendar)
            if let index = result.firstIndex(where: { $0.title == title }) { result[index] = Group(title: title, items: result[index].items + [one]) } else { result.append(Group(title: title, items: [one])) }
        }
        let cued: [Todo] = list.filter { $0.day == nil && $0.cue != nil }
        if !cued.isEmpty { result.append(Group(title: "Au prochain taf", items: cued)) }
        let someday: [Todo] = list.filter { $0.day == nil && $0.cue == nil }
        if !someday.isEmpty { result.append(Group(title: result.isEmpty ? "À faire" : "Un jour", items: someday)) }
        return result
    }

    static func dayText(_ day: Date, now: Date, calendar: Calendar) -> String {
        let left: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: day).day ?? 0
        return left == 0 ? "Aujourd'hui" : (left == 1 ? "Demain" : DonneesText.capitalized(DonneesText.day(day, calendar: calendar)))
    }

    /// Sous la chose à faire : « Sonne à 17:10, après ton taf ».
    static func detail(_ item: Todo, facts: AppFacts, now: Date, calendar: Calendar) -> String? {
        var parts: [String] = []
        if let cue = item.cue {
            parts.append(cue.title)
            if let ring = ring(item, facts: facts, now: now, calendar: calendar) { parts.append("\(dayText(calendar.startOfDay(for: ring), now: now, calendar: calendar).lowercased()) à \(Formatting.clock(ring, calendar: calendar))") }
        } else if let ring = ring(item, facts: facts, now: now, calendar: calendar) {
            if let day = item.day, day < calendar.startOfDay(for: now) { parts.append("Prévu \(DonneesText.day(day, calendar: calendar))") } else { parts.append("Rappel à \(Formatting.clock(ring, calendar: calendar))") }
        }
        if item.repeats != .never { parts.append(item.repeats.title.lowercased()) }
        return parts.isEmpty ? nil : DonneesText.capitalized(parts.joined(separator: ", "))
    }

    /// « Vendredi 15 janvier, rappel à 17:10 » : relu avant de noter.
    static func summary(_ item: Todo, facts: AppFacts, now: Date, calendar: Calendar) -> String {
        guard item.day != nil || item.cue != nil else { return "Sans date" }
        // En retard, le détail dit déjà le jour prévu.
        let day: String? = item.day.flatMap { $0 < calendar.startOfDay(for: now) ? nil : $0 }.map { dayText($0, now: now, calendar: calendar) }
        return [day, detail(item, facts: facts, now: now, calendar: calendar).map { day == nil ? $0 : $0.lowercased() }].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Accueil, Demande-moi

    static func count(_ number: Int) -> String { return DonneesText.plural(number, "chose à faire", "choses à faire") }

    static func nudge(_ data: TodosData, now: Date, calendar: Calendar) -> ModuleNudge? {
        let today: Date = calendar.startOfDay(for: now)
        let due: [Todo] = open(data).filter { ($0.day ?? .distantFuture) <= today }.sorted { ($0.day ?? today, $0.minutes ?? 0) < ($1.day ?? today, $1.minutes ?? 0) }
        guard let first = due.first, let day = first.day else { return nil }
        let when: String = day < today ? "Prévu \(DonneesText.day(day, calendar: calendar))" : (first.minutes.map { "Aujourd'hui à " + String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "Aujourd'hui")
        return ModuleNudge(id: "todos-\(first.id)-\(due.count)", moduleID: moduleID, priority: 71, symbol: "checklist", tone: day < today ? .danger : .accent,
                           title: due.count == 1 ? first.text : count(due.count), message: due.count == 1 ? when : due.prefix(3).map { $0.text }.joined(separator: ", "))
    }

    /// « J'ai quoi à faire ? »
    static func answer(_ data: TodosData, now: Date, calendar: Calendar) -> String {
        let list: [Group] = groups(data, now: now, calendar: calendar)
        if list.isEmpty { return "Rien à faire. Écris « rappelle-moi de rendre les clés vendredi » et j'y pense pour toi." }
        return list.prefix(5).map { "\($0.title) : \($0.items.map { $0.text }.joined(separator: ", "))" }.joined(separator: "\n")
    }
}
