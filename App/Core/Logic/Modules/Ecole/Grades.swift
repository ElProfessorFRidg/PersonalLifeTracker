import Foundation

/// Une note écrite en centièmes : 13,5 sur 20 vaut 1350 sur 2000.
struct Grade: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var subject: String
    var value: Int
    var outOf: Int = Grades.full
    /// Coefficient en centièmes : 0,5 compte la moitié.
    var weight: Int = 100
    var date: Date
    /// Le trimestre ou le semestre, à partir de 1.
    var term: Int = 1

    /// Ramenée sur 20.
    var on20: Double { return outOf <= 0 ? 0 : Double(value) * 20 / Double(outOf) }
}

struct GradesData: Codable, Equatable {
    var items: [Grade] = []
    var term: Int = 1
    var isSemester: Bool = false
    /// Le coefficient d'une matière dans la moyenne générale. Absent : 1.
    var weights: [String: Int] = [:]
    /// La moyenne visée par matière, en centièmes.
    var targets: [String: Int] = [:]

    private static let file: JSONFileStore<GradesData> = JSONFileStore<GradesData>(fileName: "module_grades.json")

    static func load() -> GradesData { return file.load(defaultValue: GradesData()) }
    func save() { GradesData.file.save(self) }

    var termName: String { return isSemester ? "Semestre" : "Trimestre" }
}

/// Module grades : « 14 en maths », la moyenne et ce qu'il faut au prochain contrôle. Pur.
enum Grades {
    static let moduleID: String = "grades"
    static let full: Int = 2000

    // MARK: Lire

    struct Reading: Equatable {
        var value: Int
        var outOf: Int
        var weight: Int
        var subject: String?
        /// Dite sans ambiguïté : « /20 », « j'ai eu », « en maths ».
        var isSure: Bool
    }

    private static let small: Set<String> = ["j", "ai", "eu", "un", "une", "au", "a", "l", "la", "le", "les", "en", "de", "d", "du", "des", "controle", "ds", "dm", "interro", "eval", "evaluation", "oral", "devoir", "note", "moi", "nouvelle", "mon", "ma",
                                             "ajoute", "sur", "recu", "obtenu", "dernier", "derniere", "test", "tp", "exam", "examen", "partiel", "points", "pts",
                                             "bac", "blanc", "brevet", "pris", "chope", "tape", "rendu", "copie", "copies", "prof", "matiere", "cette", "fois"]

    /// Avec un de ces mots, le nombre est bien une note.
    private static let proof: Set<String> = ["note", "controle", "ds", "dm", "interro", "eval", "evaluation", "oral", "partiel", "examen", "exam", "bac", "brevet", "copie", "copies", "test"]

    static func read(_ line: String, subjects: [String]) -> Reading? {
        if line.contains("?") || line.contains("€") || line.contains("=") || line.contains("\n") || line.count > 80 { return nil }
        var text: String = " " + ModuleCatalog.normalize(line).replacingOccurrences(of: "\u{2019}", with: "'") + " "
        func take(_ pattern: String) -> [String]? {
            guard let found = DonneesText.matches(pattern, in: text).first else { return nil }
            text = text.replacingOccurrences(of: found[0], with: " ")
            return found
        }
        // « 2I2D » : les chiffres de la matière ne sont pas la note.
        var subject: String? = nil
        for name in subjects where name.rangeOfCharacter(from: .decimalDigits) != nil {
            let folded: String = " " + ModuleCatalog.normalize(name) + " "
            if subject == nil && text.contains(folded) {
                subject = name
                text = text.replacingOccurrences(of: folded, with: " ")
            }
        }
        text = text.replacingOccurrences(of: " zero ", with: " 0 ")
        let hasWeight: Bool = text.contains(" coef")
        let weight: Int = take("\\s\\(?coef(?:f|ficient)?\\.?\\s*(\\d{1,2}(?:[.,]\\d{1,2})?)\\)?(?=\\s)").flatMap { cents($0[1]) } ?? 100
        var value: Int? = nil
        var outOf: Int = full
        var isSure: Bool = false
        if let found = take("\\s(\\d{1,3}(?:[.,]\\d{1,2})?)\\s*(?:/|sur)\\s*(\\d{1,3})(?=[\\s,.])") {
            value = cents(found[1])
            outOf = cents(found[2]) ?? 0
            isSure = true
        } else if let found = take("\\s(\\d{1,2}(?:[.,]\\d{1,2})?)(?=\\s)") {
            value = cents(found[1])
        }
        // Un autre nombre : un exercice, une heure, une date.
        guard let value = value, weight > 0, outOf >= 500, value <= outOf, text.rangeOfCharacter(from: .decimalDigits) == nil else { return nil }
        let words: [String] = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
        var isKnown: Bool = subject != nil
        var left: [String] = []
        for word in words where !small.contains(word) {
            if let known = Homeworks.subject(word, among: subjects), subject == nil || subject == known {
                subject = known
                isKnown = true
            } else { left.append(word) }
        }
        if subject == nil {
            if !left.isEmpty { subject = DonneesText.capitalized(typedName(left, in: line)) }
        } else if !left.isEmpty {
            return nil
        }
        let folded: String = " " + words.joined(separator: " ") + " "
        return Reading(value: value, outOf: outOf, weight: weight, subject: subject, isSure: isKnown && (isSure || hasWeight || folded.contains(" j ai eu ") || folded.contains(" en ") || !words.allSatisfy { !proof.contains($0) }))
    }

    /// Dans la recherche ou avec Siri : seulement une matière connue, et une phrase qui parle bien d'une note.
    static func typed(_ line: String, subjects: [String], now: Date) -> Grade? {
        guard let reading = read(line, subjects: subjects), reading.isSure, let subject = reading.subject else { return nil }
        return Grade(subject: subject, value: reading.value, outOf: reading.outOf, weight: reading.weight, date: now)
    }

    /// « Maths 14, anglais 12 et philo 8/10 », ou une liste collée. Nil si une seule note, ou si un morceau ne se lit pas.
    static func readMany(_ line: String, subjects: [String]) -> [Reading]? {
        if line.contains("?") || line.count > 600 { return nil }
        // Une liste collée dans un champ d'une ligne perd ses retours : « maths 14,5 SVT 9 ».
        let source: String = split(line) ?? line
        let text: String = source.replacingOccurrences(of: "(?:,\\s+|;|\\n|\\s+et\\s+|\\s+puis\\s+)", with: "\n", options: [.regularExpression, .caseInsensitive])
        let parts: [String] = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard (2...20).contains(parts.count) else { return nil }
        let list: [Reading] = parts.compactMap { read($0, subjects: subjects) }.filter { $0.subject != nil }
        return list.count == parts.count ? list : nil
    }

    /// Une ligne par « matière note », mot par mot. Nil si ça ne tombe pas juste.
    private static func split(_ line: String) -> String? {
        var parts: [String] = []
        var words: [String] = []
        for word in line.split(whereSeparator: { $0 == " " }).map({ String($0) }) {
            if word.contains("\n") || word.hasSuffix(",") || word.hasSuffix(";") { return nil }
            words.append(word)
            guard word.first?.isNumber == true, word.last?.isNumber == true else { continue }
            if words.count < 2 { return nil }
            parts.append(words.joined(separator: " "))
            words = []
        }
        return words.isEmpty && parts.count >= 2 ? parts.joined(separator: "\n") : nil
    }

    /// Dans la recherche ou avec Siri, une ou plusieurs. À plusieurs, toutes les matières sont connues : « lait 2, pain 1 » reste des courses.
    static func typedList(_ line: String, subjects: [String], now: Date) -> [Grade]? {
        if let one = typed(line, subjects: subjects, now: now) { return [one] }
        guard let many = readMany(line, subjects: subjects) else { return nil }
        let known: [Grade] = many.compactMap { (reading: Reading) -> Grade? in
            guard let subject = reading.subject, subjects.contains(subject) else { return nil }
            return Grade(subject: subject, value: reading.value, outOf: reading.outOf, weight: reading.weight, date: now)
        }
        return known.count == many.count ? known : nil
    }

    /// « 14 en Maths, 12 en Anglais ».
    static func title(_ grades: [Grade]) -> String {
        let shown: [String] = grades.prefix(3).map { "\(text($0)) en \($0.subject)" }
        return shown.joined(separator: ", ") + (grades.count > 3 ? " et \(grades.count - 3) de plus" : "")
    }

    /// Avec ses accents, comme écrite.
    private static func typedName(_ folded: [String], in line: String) -> String {
        let typed: [String] = line.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map { String($0) }.filter { folded.contains(ModuleCatalog.normalize($0)) }
        return typed.isEmpty ? folded.joined(separator: " ") : typed.joined(separator: " ")
    }

    private static func cents(_ text: String) -> Int? {
        return Double(text.replacingOccurrences(of: ",", with: ".")).map { Int(($0 * 100).rounded()) }
    }

    // MARK: Compter

    static func current(_ data: GradesData) -> [Grade] { return items(data, term: data.term) }

    static func items(_ data: GradesData, term: Int) -> [Grade] {
        return data.items.filter { $0.term == term }.enumerated().sorted { $0.element.date == $1.element.date ? $0.offset < $1.offset : $0.element.date < $1.element.date }.map { $0.element }
    }

    static func average(_ items: [Grade]) -> Double? {
        let weight: Double = items.reduce(0) { $0 + Double($1.weight) }
        return weight <= 0 ? nil : items.reduce(0) { $0 + $1.on20 * Double($1.weight) } / weight
    }

    struct Subject: Identifiable, Equatable {
        let name: String
        let items: [Grade]
        let average: Double
        var id: String { return name }
    }

    /// Les matières notées, la dernière note d'abord.
    static func subjects(_ items: [Grade]) -> [Subject] {
        var names: [String] = []
        for item in items.reversed() where !names.contains(item.subject) { names.append(item.subject) }
        return names.compactMap { (name: String) -> Subject? in
            let own: [Grade] = items.filter { $0.subject == name }
            return average(own).map { Subject(name: name, items: own, average: $0) }
        }
    }

    /// La moyenne des matières, comme sur un bulletin : dix notes en maths ne pèsent pas dix fois.
    static func overall(_ items: [Grade], weights: [String: Int]) -> Double? {
        let list: [Subject] = subjects(items)
        let total: Double = list.reduce(0) { $0 + Double(weights[$1.name] ?? 1) }
        return total <= 0 ? nil : list.reduce(0) { $0 + $1.average * Double(weights[$1.name] ?? 1) } / total
    }

    /// Ce que la dernière note a changé.
    static func change(_ items: [Grade], weights: [String: Int]) -> Double? {
        guard let now = overall(items, weights: weights), let before = overall(Array(items.dropLast()), weights: weights) else { return nil }
        return now - before
    }

    /// La moyenne après chaque note : le tracé de la matière.
    static func path(_ items: [Grade]) -> [Double] {
        return items.indices.compactMap { average(Array(items[0...$0])) }
    }

    /// La moyenne générale après chaque note, trente points au plus.
    static func overallPath(_ items: [Grade], weights: [String: Int]) -> [Double] {
        return items.indices.suffix(30).compactMap { overall(Array(items[0...$0]), weights: weights) }
    }

    // MARK: Viser

    /// Le point au-dessus, jamais plus de 20.
    static func usualTarget(_ average: Double) -> Int { return min(full, (Int(average + 0.0001) + 1) * 100) }

    enum Need: Equatable {
        case reached
        /// La note à avoir, au dixième supérieur.
        case one(Double)
        /// Une note ne suffit pas : combien à cette note-là, coefficient égal.
        case several(count: Int, at: Double)
        case never
    }

    /// Même 0 ne descend pas sous la cible : c'est acquis.
    static func need(_ items: [Grade], target: Int, weight: Int = 100) -> Need {
        let goal: Double = Double(target) / 100
        let known: Double = items.reduce(0) { $0 + Double($1.weight) }
        let points: Double = items.reduce(0) { $0 + $1.on20 * Double($1.weight) }
        func at(_ count: Int) -> Double {
            let added: Double = Double(weight * count)
            return (((goal * (known + added) - points) / added - 0.000_001) * 10).rounded(.up) / 10
        }
        if at(1) <= 0 { return .reached }
        if at(1) <= 20 { return .one(at(1)) }
        return (2...6).first { at($0) <= 20 }.map { .several(count: $0, at: at($0)) } ?? .never
    }

    /// `isShort` : dans la liste, une seule ligne. `when` : le jour du prochain contrôle, « jeudi ».
    static func needText(_ need: Need, target: Int, isShort: Bool = false, when: String? = nil) -> String {
        let goal: String = text(Double(target) / 100)
        switch need {
        case .reached: return isShort ? "\(goal) assuré" : "\(goal) assuré, même avec un 0"
        case .one(let note): return isShort ? "Un \(text(note))\(when.map { " " + $0 } ?? "") pour avoir \(goal)" : "\(text(note)) au prochain pour avoir \(goal)"
        case .several(let count, let note): return "\(count) fois \(text(note)) pour avoir \(goal)"
        case .never: return isShort ? "\(goal), trop loin" : "\(goal), c'est trop loin pour l'instant"
        }
    }

    // MARK: Demander

    private static let tests: Set<String> = ["controle", "ds", "interro", "eval", "evaluation", "exam", "examen", "partiel", "oral", "test"]

    /// Un contrôle passé depuis trois jours à trois semaines, sans note de cette matière depuis : « T'as eu combien ? ».
    static func nudge(homework: [Homework], data: GradesData, now: Date, calendar: Calendar) -> ModuleNudge? {
        let today: Date = calendar.startOfDay(for: now)
        func age(_ date: Date) -> Int { return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0 }
        let past: [Homework] = homework.filter { (one: Homework) -> Bool in
            return !one.subject.isEmpty && (3...21).contains(age(one.due)) && isTest(one)
                && !data.items.contains { $0.subject == one.subject && $0.date >= one.due }
        }
        guard let one = past.max(by: { $0.due < $1.due }) else { return nil }
        return ModuleNudge(id: "grades-\(one.id)", moduleID: moduleID, priority: 45, symbol: "chart.xyaxis.line", tone: .study, title: "T'as eu combien en \(one.subject) ?", message: "\(DonneesText.capitalized(one.text)), \(DonneesText.day(one.due, calendar: calendar))")
    }

    static func isTest(_ item: Homework) -> Bool { return !tests.isDisjoint(with: DonneesText.words(item.text)) }

    /// Le prochain contrôle de la matière noté dans Devoirs.
    static func nextTest(_ subject: String, homework: [Homework], now: Date, calendar: Calendar) -> Homework? {
        let today: Date = calendar.startOfDay(for: now)
        return homework.filter { $0.subject == subject && $0.due >= today && isTest($0) }.min { $0.due < $1.due }
    }

    /// « Jeudi », dans la semaine qui vient. Au-delà, le jour ne dit plus lequel.
    static func shortDay(_ date: Date, now: Date, calendar: Calendar) -> String? {
        let left: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if left < 0 || left > 6 { return nil }
        return left == 0 ? "aujourd'hui" : (left == 1 ? "demain" : DonneesText.weekdays[calendar.component(.weekday, from: date) - 1])
    }

    /// Dans Devoirs, sous un contrôle : la note à viser. Nil sans note de la matière.
    static func goalText(_ item: Homework, data: GradesData) -> String? {
        let own: [Grade] = current(data).filter { $0.subject == item.subject }
        guard isTest(item), let average = average(own) else { return nil }
        let target: Int = data.targets[item.subject] ?? usualTarget(average)
        return needText(need(own, target: target), target: target, isShort: true)
    }

    // MARK: Dire

    /// « 13,45 », « 14 ». Au centième le plus proche, comme les bulletins.
    static func text(_ value: Double) -> String {
        let cents: Int = Int((value * 100).rounded())
        if cents % 100 == 0 { return "\(cents / 100)" }
        let part: Int = abs(cents) % 100
        return "\(cents / 100)," + (part % 10 == 0 ? "\(part / 10)" : (part < 10 ? "0\(part)" : "\(part)"))
    }

    /// Comme écrite : « 14 », « 7,5/10 ».
    static func text(_ grade: Grade) -> String {
        let value: String = text(Double(grade.value) / 100)
        return grade.outOf == full ? value : "\(value)/\(text(Double(grade.outOf) / 100))"
    }

    static func changeText(_ change: Double) -> String {
        let cents: Int = Int((abs(change) * 100).rounded())
        return cents == 0 ? "Moyenne stable" : "\(change > 0 ? "+" : "-")\(text(Double(cents) / 100)) avec la dernière"
    }

    private static let comments: [(from: Double, texts: [String])] = [
        (19.5, ["Parfait !", "Rien à redire", "Bravo !"]), (16, ["Excellent travail", "Très bien !", "Continue comme ça"]), (14, ["Bon travail", "C'est bien", "Belle copie"]),
        (12, ["Assez bien", "Bon ensemble", "Ça vient bien"]), (10, ["Correct", "Tu peux viser plus", "Pas mal"]), (7, ["C'est pas loin", "À revoir ensemble", "Courage"]), (0, ["Ça arrive", "On remonte ça", "La prochaine sera mieux"])
    ]

    /// L'appréciation en rouge. Un toucher passe à la suivante.
    static func comment(_ grade: Grade, turn: Int = 0) -> String {
        let texts: [String] = comments.first { grade.on20 >= $0.from }?.texts ?? ["Courage"]
        let start: Int = grade.id.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 97 }
        return texts[(start + max(0, turn)) % texts.count]
    }

    // MARK: Répondre

    /// « Ma moyenne en maths ? », « il me faut combien en anglais pour avoir 14 ? ». Nil : la question parle d'autre chose.
    static func answer(_ words: [String], data: GradesData) -> String? {
        let items: [Grade] = current(data)
        if items.isEmpty || words.contains("bac") || DonneesText.hasStem(words, ["heure", "gagn", "boss", "travail", "taf", "dors", "sommeil", "semaine", "mois", "jour", "paie", "euro", "cours", "devoir", "coute"]) { return nil }
        let list: [Subject] = subjects(items)
        let subject: Subject? = words.lazy.compactMap { Homeworks.subject($0, among: list.map { $0.name }) }.first.flatMap { (name: String) in list.first { $0.name == name } }
        let asksNeed: Bool = words.contains("faut")
        let numbers: [Int] = words.compactMap { Int($0) }.filter { (0...20).contains($0) }
        // « Si j'ai 15 en maths ça fait combien ? » : la matière et la moyenne générale, avant et après.
        if let subject = subject, let first = numbers.first, words.contains("si") {
            let more: [Grade] = items + [Grade(subject: subject.name, value: first * 100, date: .distantFuture, term: data.term)]
            guard let own = average(more.filter { $0.subject == subject.name }), let all = overall(more, weights: data.weights) else { return nil }
            return "\(text(own)) en \(subject.name) au lieu de \(text(subject.average)), et \(text(all)) de moyenne générale."
        }
        let ranked: [Subject] = list.sorted { $0.average > $1.average }
        if words.contains("matiere") || words.contains("matieres") || words.contains("nul") || words.contains("nulle") {
            let isLow: Bool = DonneesText.hasStem(words, ["nul", "pire", "mauvais", "faibl", "bass"])
            guard isLow || DonneesText.hasStem(words, ["meilleur", "fort", "bon"]) else { return nil }
            guard let one = isLow ? ranked.last : ranked.first else { return nil }
            if !isLow { return "\(one.name), \(text(one.average)) de moyenne." }
            let target: Int = data.targets[one.name] ?? usualTarget(one.average)
            return "\(one.name), \(text(one.average)). \(DonneesText.capitalized(needText(need(one.items, target: target), target: target)))."
        }
        if DonneesText.hasStem(words, ["derni"]), DonneesText.hasStem(words, ["note"]), let last = items.last(where: { subject == nil || $0.subject == subject?.name }) {
            return "\(text(last)) en \(last.subject). \(change(items, weights: data.weights).map { changeText($0) + "." } ?? "")".trimmingCharacters(in: .whitespaces)
        }
        if DonneesText.hasStem(words, ["baiss", "mont", "augment", "remont", "chut"]), DonneesText.hasStem(words, ["moyenne", "note"]) {
            let steps: [Double] = path(subject?.items ?? [])
            let list: [Double] = subject == nil ? overallPath(items, weights: data.weights) : steps
            guard let first = list.first, let now = list.last, list.count > 1 else { return "Il me faut au moins deux notes." }
            let gap: Double = now - first
            return abs(gap) < 0.005 ? "Stable, \(text(now))." : "\(gap > 0 ? "Oui, elle monte" : "Elle descend") : \(text(first)) au début, \(text(now)) maintenant."
        }
        let asksAverage: Bool = DonneesText.hasStem(words, ["moyenne", "note", "bulletin"])
        guard asksAverage || ((asksNeed || words.contains("combien")) && subject != nil) else { return nil }
        if let subject = subject {
            let target: Int = numbers.first { $0 > 0 }.map { $0 * 100 } ?? data.targets[subject.name] ?? usualTarget(subject.average)
            // « Pour avoir la moyenne » : 10.
            let wantsPass: Bool = numbers.isEmpty && words.contains("moyenne") && (asksNeed || words.contains("dois")) && subject.average < 10
            let goal: Int = wantsPass ? 1000 : target
            return "\(text(subject.average)) en \(subject.name). \(DonneesText.capitalized(needText(need(subject.items, target: goal), target: goal)))."
        }
        guard asksAverage, let all = overall(items, weights: data.weights) else { return nil }
        guard list.count > 1, let best = list.max(by: { $0.average < $1.average }), let low = list.min(by: { $0.average < $1.average }) else { return "\(text(all)) de moyenne." }
        return "\(text(all)) de moyenne générale. En tête, \(best.name) à \(text(best.average)). \(low.name) à \(text(low.average))."
    }
}
