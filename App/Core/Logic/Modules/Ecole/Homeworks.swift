import Foundation

/// Un devoir : la matière, quoi faire, pour quel jour.
struct Homework: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var subject: String = ""
    var text: String
    /// Le jour où il est à rendre.
    var due: Date
    var minutes: Int = Homeworks.usualMinutes
    var doneAt: Date? = nil

    /// « Maths, ex 12 p 45 ».
    var title: String { return subject.isEmpty ? text : (text.isEmpty ? subject : "\(subject), \(text)") }
}

struct HomeworkData: Codable, Equatable {
    var items: [Homework] = []

    private static let file: JSONFileStore<HomeworkData> = JSONFileStore<HomeworkData>(fileName: "module_homework.json")

    static func load() -> HomeworkData { return file.load(defaultValue: HomeworkData()) }
    func save() { HomeworkData.file.save(self) }
}

/// Lit une ligne tapée, devine la matière et la date avec l'emploi du temps, trouve le bon moment. Pur.
enum Homeworks {
    static let usualMinutes: Int = 30
    static let lengths: [Int] = [15, 30, 45, 60, 90, 120]
    /// Le prochain cours d'une matière se cherche sur trois semaines : la semaine B, puis les vacances.
    static let horizonDays: Int = 21

    // MARK: Une ligne tapée

    struct Reading: Equatable {
        var subject: String? = nil
        var due: Date? = nil
        var text: String = ""
    }

    private static let months: [String] = ["janv", "f[eé]vr", "mars", "avr", "mai", "juin", "juil", "ao[uû]t", "sept", "oct", "nov", "d[eé]c"]
    private static let weekdays: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    /// « maths ex 12 p 45 pour jeudi » : Maths, « ex 12 p 45 », jeudi.
    static func read(_ line: String, subjects: [String], now: Date, calendar: Calendar) -> Reading {
        var result: Reading = Reading()
        var rest: String = line
        if let found = day(in: rest, now: now, calendar: calendar) {
            result.due = found.date
            rest.removeSubrange(found.range)
        }
        let words: [Substring] = rest.split(whereSeparator: { $0 == " " || $0 == ":" || $0 == "," || $0 == "'" || $0 == "\u{2019}" })
        // La matière ouvre la ligne : « révise les maths » garde sa phrase entière.
        if let first = words.first, let subject = subject(String(first), among: subjects) {
            result.subject = subject
            rest = String(rest[first.endIndex...])
        } else if let subject = words.lazy.compactMap({ (word: Substring) -> String? in self.subject(String(word), among: subjects) }).first {
            result.subject = subject
        }
        let spaced: String = rest.split(separator: " ").joined(separator: " ")
        result.text = spaced.trimmingCharacters(in: CharacterSet(charactersIn: " :,.-"))
        return result
    }

    /// « math », « Maths » et « Mathématiques » se rejoignent. Trois lettres au moins.
    static func subject(_ word: String, among subjects: [String]) -> String? {
        let typed: String = ModuleCatalog.normalize(word)
        guard typed.count >= 3 else { return nil }
        return subjects.first { (one: String) -> Bool in
            ModuleCatalog.normalize(one).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { (part: Substring) -> Bool in
                guard part.count >= 3 else { return false }
                let common: Int = zip(part, typed).prefix(while: { $0 == $1 }).count
                return common >= 3 && common >= min(4, min(part.count, typed.count))
            }
        }
    }

    private static func day(in line: String, now: Date, calendar: Calendar) -> (date: Date, range: Range<String.Index>)? {
        let today: Date = calendar.startOfDay(for: now)
        func inDays(_ days: Int) -> Date { return calendar.date(byAdding: .day, value: days, to: today) ?? today }
        func find(_ pattern: String) -> Range<String.Index>? { return line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) }

        let start: String = "(^|\\s)(pour\\s+)?(le\\s+)?"
        let end: String = "(?=$|[\\s,.])"
        let name: String = "(\(weekdays.joined(separator: "|")))\\s+"
        let month: String = "(\\s*/\\s*\\d{1,2}|\\s+(\(months.joined(separator: "|")))[a-zéû]*)"
        // « pour 3 pages » n'est pas une date : il faut un mois, « le » ou un jour.
        let dated: [String] = ["(^|\\s)pour\\s+(le\\s+)?(\(name))?\\d{1,2}(er)?\(month)", "(^|\\s)pour\\s+(le\\s+(\(name))?|\(name))\\d{1,2}(er)?",
                               // « Partiel de droit le 22 janvier 9h 12h » : un mois écrit suffit.
                               "(^|\\s)le\\s+(\(name))?\\d{1,2}(er)?\(month)",
                               // « Exam d'anglais le 25 » : à la fin de la ligne, rien d'autre qu'une date.
                               "(^|\\s)le\\s+(\(name))?\\d{1,2}(er)?(\(month))?\\s*$"]
        if let range = dated.lazy.compactMap({ find($0 + end) }).first {
            let part: String = ModuleCatalog.normalize(String(line[range]))
            let numbers: [Int] = part.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            let named: Int? = months.firstIndex { part.range(of: " " + $0, options: [.regularExpression, .caseInsensitive]) != nil }
            if let number = numbers.first, let date = next(day: number, month: numbers.count > 1 ? numbers[1] : named.map { $0 + 1 }, today: today, calendar: calendar) {
                return (date, range)
            }
        }
        // « Exposé anglais jeudi 14 » : le jour et le numéro vont ensemble, sinon le numéro est autre chose.
        if let range = find("(^|\\s)" + name + "\\d{1,2}(er)?(\(month))?" + end) {
            let part: String = ModuleCatalog.normalize(String(line[range]))
            let numbers: [Int] = part.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            let written: Int? = months.firstIndex { part.range(of: " " + $0, options: [.regularExpression, .caseInsensitive]) != nil }.map { $0 + 1 }
            if let number = numbers.first, let date = next(day: number, month: numbers.count > 1 ? numbers[1] : written, today: today, calendar: calendar),
               part.contains(weekdays[(calendar.component(.weekday, from: date) + 5) % 7]) { return (date, range) }
        }
        // « Oral d'anglais dans 2 semaines ».
        if let range = find("(^|\\s)dans\\s+(\\d{1,2}|une?|deux|trois|quatre)\\s+(jours?|semaines?|mois)" + end) {
            let words: [String] = DonneesText.words(String(line[range]))
            let count: Int = words.count > 2 ? Int(words[1]) ?? ["un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4][words[1]] ?? 0 : 0
            let unit: String = words.last ?? ""
            if count > 0, let date = calendar.date(byAdding: unit == "mois" ? .month : .day, value: unit.hasPrefix("semaine") ? count * 7 : count, to: today) { return (date, range) }
        }
        if let range = find(start + "apr[eè]s[- ]demain" + end) { return (inDays(2), range) }
        if let range = find(start + "demain" + end) { return (inDays(1), range) }
        for (index, name) in weekdays.enumerated() {
            guard let range = find(start + name + "(\\s+prochain)?" + end) else { continue }
            let current: Int = (calendar.component(.weekday, from: today) + 5) % 7
            let ahead: Int = (index - current + 7) % 7
            return (inDays(ahead == 0 ? 7 : ahead), range)
        }
        return nil
    }

    private static func next(day: Int, month: Int?, today: Date, calendar: Calendar) -> Date? {
        return (0...366).lazy.compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.first { (date: Date) -> Bool in
            let parts: DateComponents = calendar.dateComponents([.day, .month], from: date)
            return parts.day == day && (month == nil || parts.month == month)
        }
    }

    // MARK: Ce que l'emploi du temps devine

    /// Les matières connues, les plus présentes d'abord : cours, puis devoirs déjà notés.
    static func subjects(classes: [ClassSlot], items: [Homework]) -> [String] {
        var counts: [String: Int] = [:]
        for name in classes.map({ $0.subject }) + items.map({ $0.subject }) where !name.isEmpty && name != "Cours" { counts[name, default: 0] += 1 }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map { $0.key }
    }

    /// Le cours où tu es, sinon le dernier fini il y a moins de deux heures : c'est là qu'on te donne le devoir.
    static func currentSubject(classes: [ClassSlot], now: Date) -> String? {
        return classes.last { (slot: ClassSlot) -> Bool in slot.start <= now && now.timeIntervalSince(slot.end) < 2 * 3600 && slot.subject != "Cours" }?.subject
    }

    /// Les jours des prochains cours de cette matière, à partir de demain.
    static func nextClasses(_ subject: String, classes: [ClassSlot], now: Date, calendar: Calendar) -> [Date] {
        let today: Date = calendar.startOfDay(for: now)
        var days: [Date] = []
        for slot in classes where slot.subject == subject {
            let day: Date = calendar.startOfDay(for: slot.start)
            if day > today && !days.contains(day) { days.append(day) }
        }
        return Array(days.sorted().prefix(3))
    }

    static func guessedDue(_ subject: String?, classes: [ClassSlot], now: Date, calendar: Calendar) -> Date {
        let today: Date = calendar.startOfDay(for: now)
        return subject.flatMap { nextClasses($0, classes: classes, now: now, calendar: calendar).first } ?? calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }

    /// Une ligne entendue ou tapée devient un devoir complet : ce qu'elle ne dit pas, l'emploi du temps le devine.
    static func make(_ line: String, classes: [ClassSlot], items: [Homework], extra: [String] = [], now: Date, calendar: Calendar) -> Homework? {
        let reading: Reading = read(line, subjects: subjects(classes: classes, items: items) + extra, now: now, calendar: calendar)
        let text: String = reading.text.isEmpty && reading.subject == nil ? line.trimmingCharacters(in: .whitespacesAndNewlines) : reading.text
        let subject: String? = reading.subject ?? currentSubject(classes: classes, now: now)
        if text.isEmpty && subject == nil { return nil }
        return Homework(subject: subject ?? "", text: text,
                        due: calendar.startOfDay(for: reading.due ?? guessedDue(subject, classes: classes, now: now, calendar: calendar)),
                        minutes: guessedMinutes(line))
    }

    // MARK: La pile

    /// À faire, le plus pressé d'abord. Un devoir oublié reste en tête.
    static func open(_ data: HomeworkData) -> [Homework] {
        return data.items.enumerated().filter { $0.element.doneAt == nil }
            .sorted { $0.element.due == $1.element.due ? $0.offset < $1.offset : $0.element.due < $1.element.due }.map { $0.element }
    }

    /// Faits, le dernier d'abord.
    static func done(_ data: HomeworkData) -> [Homework] {
        return data.items.filter { $0.doneAt != nil }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
    }

    /// Un devoir fait depuis un mois ne sert plus.
    static func trimmed(_ data: HomeworkData, now: Date) -> HomeworkData {
        return HomeworkData(items: data.items.filter { (one: Homework) -> Bool in one.doneAt.map { now.timeIntervalSince($0) < 30 * 86_400 } ?? true })
    }

    static func daysLeft(_ item: Homework, now: Date, calendar: Calendar) -> Int {
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: item.due)).day ?? 0
    }

    /// « Demain », « Jeudi 7 janvier », « En retard ».
    static func dueText(_ due: Date, now: Date, calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        if days < 0 { return "En retard" }
        return days == 0 ? "Aujourd'hui" : (days == 1 ? "Demain" : DonneesText.capitalized(DonneesText.day(due, calendar: calendar)))
    }

    // MARK: Le bon moment

    /// Une place pour chacun avant le jour dit, sans deux devoirs à la même heure. Absent : aucun trou assez long.
    static func moments(_ items: [Homework], shifts: [ShiftFact], classes: [ClassSlot], now: Date, calendar: Calendar) -> [String: DateInterval] {
        var busy: [StudyBusy] = shifts.map { StudyBusy(start: $0.start, end: $0.end) } + classes.map { StudyBusy(start: $0.start, end: $0.end) }
        var result: [String: DateInterval] = [:]
        for item in items.prefix(12) {
            let left: Int = daysLeft(item, now: now, calendar: calendar)
            // Le jour même, il reste les trous avant ce soir.
            var config: StudySlotConfig = StudySlotConfig()
            config.minMinutes = item.minutes
            config.maxBlockMinutes = item.minutes
            config.horizonDays = max(1, min(horizonDays, left))
            guard let slot = StudySlotsRules.slots(now: now, busy: busy, exams: [], config: config, calendar: calendar).first else { continue }
            result[item.id] = DateInterval(start: slot.start, end: slot.end)
            // La marge de quinze minutes sert aux trajets : deux devoirs s'enchaînent.
            busy.append(StudyBusy(start: slot.start.addingTimeInterval(900), end: max(slot.start.addingTimeInterval(960), slot.end.addingTimeInterval(-900))))
        }
        return result
    }

    /// « Mercredi, 14:00 à 14:30 ».
    static func momentText(_ moment: DateInterval, now: Date, calendar: Calendar) -> String {
        let hours: String = "\(Formatting.clock(moment.start, calendar: calendar)) à \(Formatting.clock(moment.end, calendar: calendar))"
        let day: String = StudySlotsRules.dayLabel(moment.start, now: now, calendar: calendar)
        return "\(DonneesText.capitalized(day)), \(hours)"
    }

    /// Un contrôle se révise une heure, un DM en prend une aussi, le reste une demi-heure.
    static func guessedMinutes(_ text: String) -> Int {
        let words: [String] = DonneesText.words(text)
        let long: Set<String> = ["controle", "ds", "partiel", "exam", "examen", "oral", "dm", "expose", "redaction", "dissertation", "dissert", "commentaire"]
        return long.isDisjoint(with: words) ? usualMinutes : 60
    }

    // MARK: Ailleurs dans l'app

    /// Depuis un autre écran : coché, ou remis à faire.
    static func mark(_ id: String, done: Date?) {
        var data: HomeworkData = HomeworkData.load()
        guard let index = data.items.firstIndex(where: { $0.id == id }) else { return }
        data.items[index].doneAt = done
        data.save()
    }

    static func count(_ count: Int) -> String { return count == 1 ? "1 devoir" : "\(count) devoirs" }

    /// Ce soir pour demain, ou ce matin pour aujourd'hui.
    static func nudge(data: HomeworkData, now: Date, calendar: Calendar) -> ModuleNudge? {
        let hour: Int = calendar.component(.hour, from: now)
        let waiting: [Homework] = open(data)
        let today: [Homework] = waiting.filter { daysLeft($0, now: now, calendar: calendar) == 0 }
        let next: [Homework] = waiting.filter { daysLeft($0, now: now, calendar: calendar) == 1 }
        let list: [Homework] = hour < 12 && !today.isEmpty ? today : (hour >= 15 ? next : [])
        guard let first = list.first else { return nil }
        let day: String = first.due == today.first?.due ? "aujourd'hui" : "demain"
        return ModuleNudge(id: "homework-\(SchoolCalendarRules.dayText(first.due, calendar: calendar))-\(list.count)", moduleID: "homework", priority: 70,
                           symbol: "pencil.and.list.clipboard", tone: .study, title: "\(count(list.count)) pour \(day)", message: names(list))
    }

    /// « Maths, ex 12 » seul, « Maths, Anglais » à plusieurs.
    static func names(_ list: [Homework]) -> String {
        if list.count == 1 { return list[0].title }
        var seen: [String] = []
        for item in list { let name: String = item.subject.isEmpty ? item.text : item.subject; if !seen.contains(name) { seen.append(name) } }
        return seen.prefix(3).joined(separator: ", ")
    }

    /// « J'ai quoi à rendre demain ? », « mes devoirs de maths ».
    /// « C'est quand mon contrôle de maths ? » : noté avec les devoirs, retrouvé par son nom.
    static func test(_ words: [String], items: [Homework], now: Date, calendar: Calendar) -> AskAnswer? {
        let names: [String] = ["exam", "controle", "partiel", "epreuve", "interro", "oral", "ds", "eval"]
        // « Combien de contrôles cette semaine ? »
        if words.contains("combien"), DonneesText.hasStem(words, names), !DonneesText.hasStem(words, ["note", "moyenne", "coef", "jour", "avant", "temps", "gagn", "dans"]) {
            let named: AskPeriod? = AskContext.nextDay(words, now: now, calendar: calendar).map { AskPeriod(interval: FactPeriods.day($0, calendar: calendar), label: DonneesText.day($0, calendar: calendar)) }
            let period: AskPeriod? = named ?? AskRules.period(words, now: now, calendar: calendar)
            let today: Date = calendar.startOfDay(for: now)
            let found: [Homework] = open(HomeworkData(items: items)).filter { (one: Homework) -> Bool in
                if one.due < today || !DonneesText.hasStem(DonneesText.words(one.text), names) { return false }
                guard let span = period?.interval else { return true }
                return one.due >= span.start && one.due < span.end
            }.sorted { $0.due < $1.due }
            let label: String = period.map { " \($0.label)" } ?? ""
            if found.isEmpty { return AskAnswer(text: "Aucun\(label).", basis: "D'après tes devoirs notés.", understood: true, moduleID: "homework") }
            return AskAnswer(text: (["\(found.count)\(label)."] + found.prefix(5).map { "\(DonneesText.capitalized($0.text)) : \(DonneesText.day($0.due, calendar: calendar))." }).joined(separator: "\n"), basis: nil, understood: true, moduleID: "homework")
        }
        guard words.contains("quand") || words.contains("date") || words.contains("jours"), DonneesText.hasStem(words, names) else { return nil }
        let ahead: [Homework] = open(HomeworkData(items: items)).filter { $0.due >= calendar.startOfDay(for: now) && DonneesText.hasStem(DonneesText.words($0.text), names) }
        let asked: String? = words.lazy.compactMap { (word: String) -> String? in word.count >= 3 && !DonneesText.hasStem([word], names) ? subject(word, among: ahead.map { $0.subject } + QuickWish.usualSubjects) : nil }.first
        guard let found = ahead.filter({ asked == nil || $0.subject == asked }).min(by: { $0.due < $1.due }) else { return nil }
        let left: Int = daysLeft(found, now: now, calendar: calendar)
        return AskAnswer(text: "\(DonneesText.capitalized(found.text)) : \(DonneesText.day(found.due, calendar: calendar))\(left > 1 ? ", dans \(left) jours" : "").", basis: nil, understood: true, moduleID: "homework")
    }

    static func answer(_ question: String, items: [Homework], now: Date, calendar: Calendar) -> AskAnswer {
        let asked: Reading = read(question.replacingOccurrences(of: "?", with: " "), subjects: subjects(classes: [], items: items), now: now, calendar: calendar)
        let isToday: Bool = ModuleCatalog.normalize(question).contains("aujourd")
        let due: Date? = isToday ? calendar.startOfDay(for: now) : asked.due
        let list: [Homework] = items.filter { (one: Homework) -> Bool in
            (due.map { calendar.isDate($0, inSameDayAs: one.due) } ?? true) && (asked.subject.map { $0 == one.subject } ?? true)
        }
        let about: String = asked.subject.map { " en \($0)" } ?? ""
        let day: String = due.map { " pour \(dueText($0, now: now, calendar: calendar).lowercased())" } ?? ""
        if list.isEmpty { return AskAnswer(text: "Rien à rendre\(about)\(day).", basis: nil, understood: true) }
        if due != nil { return AskAnswer(text: "\(count(list.count))\(about)\(day) : \(list.map { $0.title }.joined(separator: " ; ")).", basis: nil, understood: true) }
        let lines: [String] = list.prefix(5).map { "\(dueText($0.due, now: now, calendar: calendar)) : \($0.title)." }
        return AskAnswer(text: ([count(list.count) + about + "."] + lines).joined(separator: " "), basis: nil, understood: true)
    }

    /// La veille, au moment libre trouvé, sinon à 18 h.
    static func reminders(_ data: HomeworkData, shifts: [ShiftFact], classes: [ClassSlot], now: Date, calendar: Calendar) -> [ModuleReminder] {
        let waiting: [Homework] = open(data).filter { daysLeft($0, now: now, calendar: calendar) >= 1 }
        var result: [ModuleReminder] = []
        for due in Array(Set(waiting.map { calendar.startOfDay(for: $0.due) })).sorted().prefix(5) {
            guard let eve = calendar.date(byAdding: .day, value: -1, to: due), let afternoon = StudySlotsRules.wallClock(day: eve, minutes: 16 * 60, calendar: calendar),
                  let evening = StudySlotsRules.wallClock(day: eve, minutes: 18 * 60, calendar: calendar) else { continue }
            let list: [Homework] = waiting.filter { calendar.isDate($0.due, inSameDayAs: due) }
            let free: Date? = moments([list[0]], shifts: shifts, classes: classes, now: max(now, afternoon), calendar: calendar)[list[0].id]?.start
            let fire: Date = free.flatMap { calendar.isDate($0, inSameDayAs: eve) ? $0 : nil } ?? evening
            if fire <= now { continue }
            let total: Int = list.reduce(0) { $0 + $1.minutes }
            result.append(ModuleReminder(key: SchoolCalendarRules.dayText(due, calendar: calendar), date: fire, title: "\(count(list.count)) pour demain",
                                         body: "\(names(list)). \(Formatting.duration(minutes: total)) en tout."))
        }
        return result
    }
}
