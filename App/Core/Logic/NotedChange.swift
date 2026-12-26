import Foundation

/// Ce qui est noté ailleurs que dans le planning, pour qu'une phrase le retrouve.
struct NotedThings: Equatable {
    var todos: [Todo] = []
    var homework: [Homework] = []
    var bigDays: [BigDay] = []
    var lessons: [DrivingLesson] = []
    var debts: DebtsData = DebtsData()
    var subscriptions: SubscriptionsData = SubscriptionsData()
}

/// « J'ai rendu les clés », « le dm de maths c'est fait », « annule la conduite de mardi » : une chose déjà notée est cochée ou enlevée. Pur.
enum NotedChange: Equatable {
    case done(Todo)
    case doneHomework(Homework)
    case dropTodo(Todo)
    case dropBigDay(BigDay)
    case dropLesson(DrivingLesson)

    // MARK: Lire

    private static let small: Set<String> = ["le", "la", "de", "du", "un", "en", "au", "ma", "ta", "sa", "je", "et", "les", "des", "une", "mon", "mes", "ton", "tes", "son", "ses", "pour", "avec", "dans", "que", "qui", "est", "ete", "fait", "faite", "fini", "finie", "termine", "ai", "deja", "aux", "chez", "sur",
                                             "enfin", "bien", "coche", "rappel", "rappelle", "note", "liste", "annule", "annuler", "supprime", "supprimer", "enleve", "enlever", "retire", "retirer", "oublie", "plus", "pas",
                                             "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "demain", "aujourd", "hui", "apres", "prochain", "prochaine"]
    /// Les participes qui ne ressemblent pas à leur verbe.
    private static let odd: [String: String] = ["pris": "prendre", "prise": "prendre", "mis": "mettre", "mise": "mettre", "remis": "remettre", "remise": "remettre", "repris": "reprendre", "appris": "apprendre", "lu": "lire", "relu": "relire",
                                                "inscrit": "inscrire", "vu": "voir", "revu": "revoir", "dit": "dire", "fait": "faire", "refait": "refaire", "rendu": "rendre", "recu": "recevoir", "alle": "aller", "allee": "aller", "ouvert": "ouvrir"]

    static func read(_ line: String, in noted: NotedThings, now: Date, calendar: Calendar) -> NotedChange? {
        if line.contains("?") || line.contains("€") || line.contains("=") || line.count > 120 { return nil }
        let words: [String] = DonneesText.words(line)
        guard words.count >= 2 else { return nil }
        let text: String = " " + words.joined(separator: " ") + " "
        if PlanChange.isCancel(line) || text.hasPrefix(" oublie ") { return dropped(words, in: noted, now: now, calendar: calendar) }
        let isTold: Bool = text.hasPrefix(" j ai ") || text.hasPrefix(" je suis alle ")
        let isTicked: Bool = text.contains(" c est fait ") || text.contains(" c est bon ") || text.hasPrefix(" fait ") || text.hasPrefix(" coche ") || text.hasSuffix(" fait ") || text.hasSuffix(" faite ")
        guard isTold || isTicked else { return nil }
        // « J'ai rendu… » : le verbe compte autant que la chose.
        let verb: String? = isTold && !isTicked ? words.dropFirst(2).first { !["bien", "deja", "enfin", "tout"].contains($0) } : nil
        let open: [Todo] = noted.todos.filter { $0.doneAt == nil }
        if let found = best(open, words: words, verb: verb, name: { $0.text }) { return .done(found) }
        // « J'ai un dm de maths » n'est pas fini.
        let isFinished: Bool = isTicked || ["fini", "termine", "fait", "rendu", "appris", "revise", "lu"].contains(verb ?? "")
        let left: [Homework] = noted.homework.filter { $0.doneAt == nil }.sorted { $0.due < $1.due }
        return isFinished ? best(left, words: words, verb: nil, name: { $0.title }).map { .doneHomework($0) } : nil
    }

    private static func dropped(_ words: [String], in noted: NotedThings, now: Date, calendar: Calendar) -> NotedChange? {
        let day: Date? = AskContext.nextDay(words, now: now, calendar: calendar)
        // « Mardi » dit un mardi : aujourd'hui, ou celui d'après.
        let isToday: Bool = day.map { calendar.isDate($0, inSameDayAs: now) } ?? false
        let after: Date? = isToday && words.contains(where: { DonneesText.weekdays.contains($0) }) ? day.flatMap { calendar.date(byAdding: .day, value: 7, to: $0) } : nil
        func fits(_ date: Date?) -> Bool {
            guard let wanted = day else { return true }
            guard let date = date else { return false }
            return calendar.isDate(date, inSameDayAs: wanted) || (after.map { calendar.isDate(date, inSameDayAs: $0) } ?? false)
        }
        if DonneesText.hasStem(words, ["conduite", "lecon"]) {
            return noted.lessons.filter { $0.end > now && fits($0.start) }.min { $0.start < $1.start }.map { .dropLesson($0) }
        }
        let big: [BigDay] = noted.bigDays.filter { $0.date >= calendar.startOfDay(for: now) && fits($0.date) }.sorted { $0.date < $1.date }
        if let found = best(big, words: words, verb: nil, name: { $0.name }) { return .dropBigDay(found) }
        let open: [Todo] = noted.todos.filter { $0.doneAt == nil && fits($0.day) }
        return best(open, words: words, verb: nil, name: { $0.text }).map { .dropTodo($0) }
    }

    /// Celle dont la phrase dit le plus de mots. Un mot de trop dans la phrase, et elle parle d'autre chose.
    private static func best<Item>(_ list: [Item], words: [String], verb: String?, name: (Item) -> String) -> Item? {
        let said: [String] = words.filter { $0.count >= 2 && !small.contains($0) && $0 != verb && Int($0) == nil }
        var found: (item: Item, score: Int)? = nil
        for item in list {
            let own: [String] = DonneesText.words(name(item)).filter { $0.count >= 2 && !small.contains($0) }
            if let verb = verb, !own.isEmpty, !isSame(verb, own[0]) { continue }
            let hits: Int = said.filter { (word: String) -> Bool in own.contains { isSame(word, $0) } }.count
            guard hits > 0, said.count - hits <= 1, hits > (found?.score ?? 0) else { continue }
            found = (item, hits)
        }
        return found?.item
    }

    /// « rendu » et « rendre », « clé » et « clés », « appelé » et « appeler ».
    private static func isSame(_ said: String, _ own: String) -> Bool {
        if said == own || odd[said] == own { return true }
        let length: Int = min(said.count, own.count)
        return length >= 3 && abs(said.count - own.count) <= 3 && said.prefix(min(5, max(3, length - 1))) == own.prefix(min(5, max(3, length - 1)))
    }

    // MARK: Dire

    var symbol: String {
        switch self {
        case .done, .doneHomework: return "circle"
        case .dropTodo, .dropBigDay, .dropLesson: return "trash"
        }
    }

    func title(calendar: Calendar) -> String {
        switch self {
        case .done(let todo), .dropTodo(let todo): return todo.text
        case .doneHomework(let homework): return homework.title
        case .dropBigDay(let day): return day.name
        case .dropLesson(let lesson): return "Conduite, \(DonneesText.day(lesson.start, calendar: calendar))"
        }
    }

    func detail(calendar: Calendar) -> String {
        switch self {
        case .done, .doneHomework: return "C'est fait"
        case .dropTodo: return "Enlever de À faire"
        case .dropBigDay(let day): return "Enlever, \(DonneesText.day(day.date, calendar: calendar))"
        case .dropLesson(let lesson): return "Enlever, \(Driving.lessonText(lesson, calendar: calendar))"
        }
    }

    var doneText: String {
        switch self {
        case .done, .doneHomework: return "Coché"
        case .dropTodo, .dropBigDay, .dropLesson: return "Enlevé"
        }
    }

    /// Siri relit avant d'enlever. Cocher ne perd rien : c'est fait tout de suite.
    func question(calendar: Calendar) -> String? {
        switch self {
        case .done, .doneHomework: return nil
        case .dropTodo, .dropBigDay, .dropLesson: return "J'enlève : \(title(calendar: calendar)) ?"
        }
    }
}
