import Foundation

/// Ce qui est noté ailleurs que dans le planning, pour qu'une phrase le retrouve.
struct NotedThings: Equatable {
    var todos: [Todo] = []
    var homework: [Homework] = []
    var bigDays: [BigDay] = []
    var lessons: [DrivingLesson] = []
    var debts: DebtsData = DebtsData()
    var subscriptions: SubscriptionsData = SubscriptionsData()
    /// Les cours des deux semaines à venir, sans ceux déjà annulés.
    var classes: [CourseOccurrence] = []
    /// Celles que tu coches toi-même : sport, lire.
    var resolutions: [Resolution] = []
    /// Ta liste de courses.
    var groceries: [GroceryItem] = []
}

/// « J'ai rendu les clés », « le dm de maths c'est fait », « annule la conduite de mardi » : une chose déjà notée est cochée ou enlevée. Pur.
enum NotedChange: Equatable {
    case done(Todo)
    case doneHomework(Homework)
    /// « Le contrôle de maths est reporté à mardi ».
    case moveHomework(Homework, to: Date)
    /// « J'ai acheté le lait », « j'ai fait les courses ».
    case took([GroceryItem])
    case dropTodo(Todo)
    case dropBigDay(BigDay)
    case dropLesson(DrivingLesson)
    /// « Prof d'anglais absent jeudi » : ces cours n'ont pas lieu, la semaine type ne bouge pas.
    case skipClasses([CourseOccurrence])
    /// « Code banane 4011 ».
    case code(TillCode)
    /// « Résolution : 2 dimanches par mois ».
    case resolution(Resolution)
    /// « J'ai fait du sport ».
    case tick(Resolution)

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
        if let moved = postponed(words, in: noted, now: now, calendar: calendar) { return moved }
        if PlanChange.isCancel(line) || text.hasPrefix(" oublie ") { return dropped(words, in: noted, now: now, calendar: calendar) }
        let isTold: Bool = text.hasPrefix(" j ai ") || text.hasPrefix(" je suis alle ")
        let isTicked: Bool = text.contains(" c est fait ") || text.contains(" c est bon ") || text.hasPrefix(" fait ") || text.hasPrefix(" coche ") || text.hasSuffix(" fait ") || text.hasSuffix(" faite ")
        guard isTold || isTicked else { return nil }
        // « J'ai rendu… » : le verbe compte autant que la chose.
        let verb: String? = isTold && !isTicked ? words.dropFirst(2).first { !["bien", "deja", "enfin", "tout"].contains($0) } : nil
        let open: [Todo] = noted.todos.filter { $0.doneAt == nil }
        if let found = best(open, words: words, verb: verb, name: { $0.text }) { return .done(found) }
        if let bought = taken(words, in: noted) { return .took(bought) }
        // « J'ai un dm de maths » n'est pas fini.
        let isFinished: Bool = isTicked || ["fini", "termine", "fait", "rendu", "appris", "revise", "lu"].contains(verb ?? "")
        let left: [Homework] = noted.homework.filter { $0.doneAt == nil }.sorted { $0.due < $1.due }
        if isFinished, let found = best(left, words: words, verb: nil, name: { $0.title }) { return .doneHomework(found) }
        // « J'ai fait du sport hier » n'est pas d'aujourd'hui.
        if words.contains("pas") || words.contains("hier") { return nil }
        return best(noted.resolutions.filter { $0.kind == .own && $0.start <= now }, words: words, verb: nil, name: { $0.name }).map { .tick($0) }
    }

    /// « Reporté », « décalé » : le nouveau jour d'un devoir déjà noté.
    private static func postponed(_ words: [String], in noted: NotedThings, now: Date, calendar: Calendar) -> NotedChange? {
        guard let deed = words.firstIndex(where: { ["reporte", "reportee", "decale", "decalee", "repousse", "repoussee", "deplace", "deplacee", "avance", "avancee"].contains($0) }),
              let next = AskContext.nextDay(Array(words[(deed + 1)...]), now: now, calendar: calendar) else { return nil }
        // « Reporté à mardi », dit un mardi : celui d'après.
        let isNamed: Bool = words[(deed + 1)...].contains { DonneesText.weekdays.contains($0) }
        let day: Date = isNamed && calendar.isDate(next, inSameDayAs: now) ? calendar.date(byAdding: .day, value: 7, to: next) ?? next : next
        let left: [Homework] = noted.homework.filter { $0.doneAt == nil && $0.due >= calendar.startOfDay(for: now) }.sorted { $0.due < $1.due }
        guard let found = best(left, words: Array(words[..<deed]), verb: nil, name: { $0.title }), !calendar.isDate(found.due, inSameDayAs: day) else { return nil }
        return .moveHomework(found, to: calendar.startOfDay(for: day))
    }

    /// « J'ai acheté le lait et du pain » : seulement ce qui est sur ta liste.
    private static func taken(_ words: [String], in noted: NotedThings) -> [GroceryItem]? {
        let left: [GroceryItem] = noted.groceries.filter { !$0.isTaken }
        guard !left.isEmpty, words.prefix(2) == ["j", "ai"], !words.contains("pas") else { return nil }
        if words == ["j", "ai", "fait", "les", "courses"] || words == ["j", "ai", "fait", "mes", "courses"] || words == ["j", "ai", "tout", "achete"] || words == ["j", "ai", "tout", "pris"] { return left }
        guard words.count > 3, ["achete", "pris", "trouve"].contains(words[2]) else { return nil }
        let said: Set<String> = Set(words.dropFirst(3).map { Groceries.key($0) })
        let found: [GroceryItem] = left.filter { (one: GroceryItem) -> Bool in
            let own: [String] = Groceries.key(one.name).split(separator: " ").map { String($0) }.filter { $0.count > 2 }
            return !own.isEmpty && own.allSatisfy { said.contains($0) }
        }
        return found.isEmpty ? nil : found
    }

    /// « Mon prof d'anglais est absent jeudi », « pas de maths demain », « pas cours lundi ». Le jour manque : le prochain cours de cette matière.
    static func skipped(_ line: String, in noted: NotedThings, now: Date, calendar: Calendar) -> NotedChange? {
        if noted.classes.isEmpty || line.contains("?") || line.contains("=") || line.count > 120 { return nil }
        let words: [String] = DonneesText.words(line)
        let text: String = " " + words.joined(separator: " ") + " "
        let isAway: Bool = DonneesText.hasStem(words, ["prof"]) && DonneesText.hasStem(words, ["absent", "malade"])
        let isClosed: Bool = DonneesText.hasStem(words, ["ferme"]) && !Set(words).isDisjoint(with: ["ecole", "lycee", "fac", "bahut", "college", "iut", "bts"])
        let isOff: Bool = isAway || isClosed || PlanChange.isCancel(line) || [" pas cours ", " pas de ", " pas d "].contains { text.contains($0) }
            || DonneesText.matches(" (?:ai|a|as|avons) pas ([a-z]{3,})", in: text).contains { $0.count > 1 && Homeworks.subject($0[1], among: noted.classes.map { $0.subject }) != nil }
        // « Ma prof de maths était absente hier », « si le prof est absent » : rien à enlever.
        guard isOff, Set(words).isDisjoint(with: ["si", "hier", "etait", "devoir", "devoirs", "dm", "controle", "interro", "exo", "rappelle", "taf", "boulot", "travail", "bosse"]) else { return nil }
        let day: Date? = AskContext.nextDay(words, now: now, calendar: calendar)
        let ahead: [CourseOccurrence] = noted.classes.filter { (one: CourseOccurrence) -> Bool in
            !one.isCancelled && one.end > now && (day.map { calendar.isDate(one.start, inSameDayAs: $0) } ?? true)
        }.sorted { $0.start < $1.start }
        let names: [String] = Array(Set(noted.classes.map { $0.subject })).sorted()
        let said: [String] = words.filter { !small.contains($0) && !["prof", "professeur", "professeure", "cours", "matin", "soir", "absent", "absente", "malade"].contains($0) }
        if let subject = said.lazy.compactMap({ Homeworks.subject($0, among: names) }).first {
            let own: [CourseOccurrence] = ahead.filter { $0.subject == subject }
            guard let first = own.first else { return nil }
            return .skipClasses(day == nil ? own.filter { calendar.isDate($0.start, inSameDayAs: first.start) } : own)
        }
        // Tout le jour, seulement si aucune matière n'est dite.
        guard day != nil, isClosed || text.contains(" cours "), isClosed || said.isEmpty, !isAway, !ahead.isEmpty else { return nil }
        return .skipClasses(ahead)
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
        case .moveHomework: return "calendar"
        case .took: return "cart"
        case .dropTodo, .dropBigDay, .dropLesson: return "trash"
        case .skipClasses: return "graduationcap"
        case .code: return "circle.grid.3x3.fill"
        case .resolution(let one): return Resolutions.symbol(one.kind)
        case .tick: return "lightbulb.fill"
        }
    }

    func title(calendar: Calendar) -> String {
        switch self {
        case .done(let todo), .dropTodo(let todo): return todo.text
        case .doneHomework(let homework), .moveHomework(let homework, _): return homework.title
        case .took(let items): return items.count > 3 ? "Courses, \(items.count) articles" : items.map { $0.name }.joined(separator: ", ")
        case .dropBigDay(let day): return day.name
        case .code(let one): return "\(one.name), \(one.code)"
        case .resolution(let one): return Resolutions.title(one)
        case .tick(let one): return one.name
        case .dropLesson(let lesson): return "Conduite, \(DonneesText.day(lesson.start, calendar: calendar))"
        case .skipClasses(let list):
            let names: Set<String> = Set(list.map { $0.subject })
            let day: String = list.first.map { DonneesText.day($0.start, calendar: calendar) } ?? ""
            guard names.count == 1, let name = names.first else { return "Pas cours, \(day)" }
            let isLinked: Bool = DonneesText.fold(name).first.map { "aeiouyh".contains($0) } ?? false
            return "\(isLinked ? "Pas d'" : "Pas de ")\(name), \(day)"
        }
    }

    func detail(calendar: Calendar) -> String {
        switch self {
        case .done, .doneHomework, .tick: return "C'est fait"
        case .moveHomework(let homework, let day): return "Déplacer de \(DonneesText.day(homework.due, calendar: calendar)) à \(DonneesText.day(day, calendar: calendar))"
        case .took: return "Cocher dans tes courses"
        case .dropTodo: return "Enlever de À faire"
        case .code: return "Ajouter à tes codes de caisse"
        case .resolution(let one): return "\(DonneesText.capitalized(Resolutions.rhythm(one.kind))), dès le \(DonneesText.ordinal(Formatting.formatter("d MMMM", calendar: calendar).string(from: one.start)))"
        case .dropBigDay(let day): return "Enlever, \(DonneesText.day(day.date, calendar: calendar))"
        case .dropLesson(let lesson): return "Enlever, \(Driving.lessonText(lesson, calendar: calendar))"
        case .skipClasses(let list):
            if Set(list.map { $0.subject }).count > 1 { return "Annuler \(DonneesText.plural(list.count, "cours", "cours"))" }
            return "Annuler \(list.map { "\(Formatting.clock($0.start, calendar: calendar)) à \(Formatting.clock($0.end, calendar: calendar))" }.joined(separator: ", "))"
        }
    }

    var doneText: String {
        switch self {
        case .done, .doneHomework, .took: return "Coché"
        case .moveHomework: return "Déplacé"
        case .dropTodo, .dropBigDay, .dropLesson: return "Enlevé"
        case .skipClasses(let list): return list.count > 1 ? "Cours annulés" : "Cours annulé"
        case .code: return "Code noté"
        case .resolution: return "Résolution prise"
        case .tick: return "Noté"
        }
    }

    /// Siri relit avant d'enlever. Cocher ne perd rien : c'est fait tout de suite.
    func question(calendar: Calendar) -> String? {
        switch self {
        case .done, .doneHomework, .took, .code, .resolution, .tick: return nil
        case .moveHomework(let homework, let day): return "\(homework.title) : \(DonneesText.day(day, calendar: calendar)). Je le note ?"
        case .dropTodo, .dropBigDay, .dropLesson: return "J'enlève : \(title(calendar: calendar)) ?"
        case .skipClasses: return "\(title(calendar: calendar)). Je le note ?"
        }
    }
}
