import Foundation

/// Une fiche : la question, la réponse, et la pile où elle dort.
struct Flashcard: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var subject: String = ""
    var front: String
    var back: String
    /// 0 : à apprendre. La dernière pile : sue.
    var box: Int = 0
    /// Le jour où elle revient.
    var due: Date
}

struct FlashcardData: Codable, Equatable {
    var cards: [Flashcard] = []

    private static let file: JSONFileStore<FlashcardData> = JSONFileStore<FlashcardData>(fileName: "module_flashcards.json")

    static func load() -> FlashcardData { return file.load(defaultValue: FlashcardData()) }
    func save() { FlashcardData.file.save(self) }
}

/// Répétition espacée en cinq piles : sue, la fiche monte et revient plus tard ; ratée, elle redescend. Pur.
enum Flashcards {
    /// Jours avant de revoir une fiche, pile par pile.
    static let waits: [Int] = [0, 1, 3, 7, 16]
    static var top: Int { return waits.count - 1 }
    static let titles: [String] = ["Neuves", "1 jour", "3 jours", "1 semaine", "Sues"]
    /// Les mêmes, pour une seule fiche.
    static let cardTitles: [String] = ["Neuve", "1 jour", "3 jours", "1 semaine", "Sue"]
    /// Dans la séance, une fiche ratée revient après trois autres.
    static let retryAfter: Int = 3
    private static let secondsPerCard: Int = 10

    // MARK: Lire des lignes

    struct Reading: Equatable {
        var pairs: [Pair] = []
        /// Lignes sans réponse : elles restent dans le champ.
        var left: [String] = []
    }

    struct Pair: Equatable {
        let front: String
        let back: String
    }

    /// Une fiche par ligne : « mitose = division d'une cellule », « dog : chien », « 1789 ? la Révolution », ou deux colonnes collées d'un tableur.
    static func read(_ text: String) -> Reading {
        var result: Reading = Reading()
        for raw in text.split(whereSeparator: { $0.isNewline }) {
            let line: String = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if let pair = pair(line) { result.pairs.append(pair) } else { result.left.append(line) }
        }
        return result
    }

    /// Le séparateur le plus net d'abord : « f(x) = 2x : pente 2 » se coupe au « = ».
    private static let separators: [String] = ["\t", " => ", " -> ", " → ", "→", " = ", "=", " : ", ": ", " – ", " - ", ":"]

    private static func pair(_ line: String) -> Pair? {
        for separator in separators {
            guard let range = line.range(of: separator) else { continue }
            // « 14:30 » n'est pas une fiche.
            if separator == ":", let before = line[..<range.lowerBound].last, before.isNumber { continue }
            if let pair = clean(line[..<range.lowerBound], line[range.upperBound...]) { return pair }
        }
        // « Capitale du Pérou ? Lima »
        if let mark = line.firstIndex(of: "?") { return clean(line[...mark], line[line.index(after: mark)...]) }
        return nil
    }

    private static func clean(_ front: Substring, _ back: Substring) -> Pair? {
        let question: String = front.trimmingCharacters(in: .whitespaces)
        let answer: String = back.trimmingCharacters(in: .whitespaces)
        return question.isEmpty || answer.isEmpty ? nil : Pair(front: question, back: answer)
    }

    /// Les nouvelles fiches, sans celles déjà notées dans la matière.
    static func added(_ pairs: [Pair], subject: String, to cards: [Flashcard], now: Date, calendar: Calendar) -> [Flashcard] {
        var known: Set<String> = Set(cards.filter { $0.subject == subject }.map { ModuleCatalog.normalize($0.front) })
        let today: Date = calendar.startOfDay(for: now)
        return pairs.compactMap { (pair: Pair) -> Flashcard? in
            guard known.insert(ModuleCatalog.normalize(pair.front)).inserted else { return nil }
            return Flashcard(subject: subject, front: pair.front, back: pair.back, due: today)
        }
    }

    // MARK: Réviser

    /// À voir aujourd'hui : les plus en retard, puis les moins sues.
    static func waiting(_ cards: [Flashcard], subject: String? = nil, now: Date, calendar: Calendar) -> [Flashcard] {
        let today: Date = calendar.startOfDay(for: now)
        return sorted(cards.filter { ($0.due <= today) && (subject == nil || $0.subject == subject) })
    }

    /// Toutes, sans attendre leur jour : la veille d'un contrôle.
    static func all(_ cards: [Flashcard], subject: String?) -> [Flashcard] {
        return cards.filter { subject == nil || $0.subject == subject }.enumerated()
            .sorted { $0.element.box != $1.element.box ? $0.element.box < $1.element.box : $0.offset < $1.offset }.map { $0.element }
    }

    private static func sorted(_ cards: [Flashcard]) -> [Flashcard] {
        return cards.enumerated().sorted { (a, b) -> Bool in
            if a.element.due != b.element.due { return a.element.due < b.element.due }
            return a.element.box != b.element.box ? a.element.box < b.element.box : a.offset < b.offset
        }.map { $0.element }
    }

    /// `exam` : la prochaine épreuve. Une fiche ne revient jamais après, au plus tard la veille.
    static func answered(_ card: Flashcard, knew: Bool, exam: Date?, now: Date, calendar: Calendar) -> Flashcard {
        var next: Flashcard = card
        next.box = knew ? min(top, card.box + 1) : max(0, card.box - 2)
        let today: Date = calendar.startOfDay(for: now)
        let day: Date = calendar.date(byAdding: .day, value: knew ? waits[next.box] : 0, to: today) ?? today
        next.due = day
        if let exam = exam, let eve = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: exam)), eve > today { next.due = min(day, eve) }
        return next
    }

    /// La suite de la séance : sue, elle sort ; ratée, elle repasse un peu plus loin.
    static func queue(_ ids: [String], after id: String, knew: Bool) -> [String] {
        var rest: [String] = ids.filter { $0 != id }
        if !knew { rest.insert(id, at: min(retryAfter, rest.count)) }
        return rest
    }

    // MARK: Où t'en es

    static func piles(_ cards: [Flashcard]) -> [Int] {
        return (0...top).map { (box: Int) -> Int in cards.filter { min(top, max(0, $0.box)) == box }.count }
    }

    /// Les matières, la plus fournie d'abord. Sans matière : rien à filtrer.
    static func subjects(_ cards: [Flashcard]) -> [String] {
        var count: [String: Int] = [:]
        for card in cards where !card.subject.isEmpty { count[card.subject, default: 0] += 1 }
        return count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { $0.key }
    }

    static func minutes(_ count: Int) -> Int { return count == 0 ? 0 : max(1, Int((Double(count * secondsPerCard) / 60).rounded(.up))) }

    static func nextDay(_ cards: [Flashcard]) -> Date? { return cards.map { $0.due }.min() }

    static func count(_ count: Int) -> String { return count == 1 ? "1 fiche" : "\(count) fiches" }

    /// La matière du cours de demain ou de l'épreuve d'abord, sinon un bon paquet en attente. `tomorrow` : les matières de demain.
    static func nudge(cards: [Flashcard], tomorrow: [String], exam: Date?, now: Date, calendar: Calendar) -> ModuleNudge? {
        let hour: Int = calendar.component(.hour, from: now)
        guard (7..<23).contains(hour) else { return nil }
        let list: [Flashcard] = waiting(cards, now: now, calendar: calendar)
        if list.isEmpty { return nil }
        // La semaine, pas le jour : « Masquer » tient jusqu'à lundi.
        let week: String = SchoolCalendarRules.dayText(FactPeriods.week(now, calendar: calendar).start, calendar: calendar)
        if hour >= 16, let subject = subjects(list).first(where: { tomorrow.contains($0) }) {
            let size: Int = list.filter { $0.subject == subject }.count
            return ModuleNudge(id: "flashcards-\(subject)-\(week)", moduleID: "flashcards", priority: 70, symbol: "rectangle.on.rectangle.angled", tone: .study,
                               title: "\(subject) demain", message: "\(count(size)) à revoir, \(minutes(size)) min")
        }
        let isNear: Bool = exam.map { $0.timeIntervalSince(now) < 21 * 86_400 && $0 > now } ?? false
        guard isNear || list.count >= 5 else { return nil }
        return ModuleNudge(id: "flashcards-\(week)", moduleID: "flashcards", priority: isNear ? 65 : 45, symbol: "rectangle.on.rectangle.angled", tone: .study,
                           title: "\(count(list.count)) à revoir", message: "\(minutes(list.count)) min")
    }
}
