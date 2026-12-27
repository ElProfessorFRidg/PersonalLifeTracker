import Foundation

/// Un mot utile d'un message de planning.
enum MessageToken: Equatable {
    case week(day: Int, month: Int?, year: Int?)
    case weekNumber(Int, year: Int?)
    case weekOffset(Int)
    /// « 2ème semaine » : comptée depuis la première du message.
    case weekOrdinal(Int)
    case weekday(Int)
    /// « L », « M », « J » en début de ligne.
    case letter(Character)
    case date(day: Int, month: Int?, year: Int?)
    case relative(Int)
    case everyDay
    case nextOne
    case range(ShiftTimeRange)
    case hour(Int)
    case number(Int)
    case rest
    case broken
    case name(String)
    case second
    case to
    case and
    case except
    /// « vendredi : idem »
    case same
    case comma
    case link
    case word

    var isRange: Bool { if case .range = self { return true } else { return false } }
    var isHour: Bool { if case .hour = self { return true } else { return false } }
    var isDay: Bool {
        switch self {
        case .weekday, .letter, .date, .relative, .everyDay: return true
        default: return false
        }
    }
}

/// Découpe une ligne de message. Les expressions sont essayées dans l'ordre à chaque position.
struct MessageScanner {
    private let line: [Character]
    private let folded: NSString
    private let isUppercase: Bool
    private var at: Int = 0
    private var tokens: [MessageToken] = []
    private var isAfterEntre: Bool = false

    static func tokens(_ line: String) -> [MessageToken] {
        var scanner: MessageScanner = MessageScanner(line)
        return scanner.scan()
    }

    private init(_ text: String) {
        let kept: [Character] = Array(text)
        line = kept
        // Même longueur que l'original : une position vaut pour les deux.
        let plain: [String] = kept.map { (c: Character) -> String in
            switch c {
            case "–", "—", "−", "‑", "‒", "→": return "-"
            case "’", "‘": return "'"
            case "\u{00A0}", "\u{202F}", "\t": return " "
            default:
                let simple: String = ScheduleTextParser.fold(String(c))
                return simple.utf16.count == 1 ? simple : " "
            }
        }
        folded = plain.joined() as NSString
        let letters: [Character] = kept.filter { $0.isLetter }
        isUppercase = letters.count > 3 && letters.allSatisfy { $0.isUppercase }
    }

    // MARK: Expressions

    private static let month: String = "(janv(?:ier)?|fevr?(?:ier)?|mars|avr(?:il)?|mai|juin|juil(?:let)?|aout|sept(?:embre)?|oct(?:obre)?|nov(?:embre)?|dec(?:embre)?)\\b\\.?"

    private static func make(_ pattern: String) -> NSRegularExpression? {
        return try? NSRegularExpression(pattern: pattern)
    }

    private static let phone = make("(?:\\+33\\s?|0)\\d(?:[ .-]?\\d{2}){4}\\b")
    private static let pauseAfter = make("pauses?\\b(?:\\s+(?:dej\\w*|repas|midi))?\\s*(?:de|:|=|entre)?\\s*(?:\\d{1,2}\\s?(?:[h:]\\s?\\d{0,2})?\\s*(?:-|a|et)\\s*\\d{1,2}\\s?(?:[h:]\\s?\\d{0,2})?|\\d{1,2}\\s?h\\s?\\d{0,2}|\\d+\\s?m\\w*)?")
    private static let pauseBefore = make("\\d{1,2}\\s?(?:h\\s?\\d{0,2}|m\\w*)\\s*(?:de\\s+)?pause\\b")
    private static let total = make("(?:total|soit|=)\\s*[:|]?\\s*(?:de\\s+)?\\d{1,3}(?:[.,]\\d+)?\\s?(?:h(?:eures?)?\\s?\\d{0,2})?")
    private static let weekNamed = make("semaine\\s+(pro\\b|prochaine|suivante|d'apres)|(cette)\\s+semaine|la\\s+(semaine)\\s+(?:en cours)")
    private static let weekFrom = make("sem(?:aine)?\\.?\\s+du\\s+(?:lundi\\s+|lun\\.?\\s+)?(\\d{1,2})(?:er)?(?:\\s*[/.]\\s*(\\d{1,2}))?(?:\\s*[/.]\\s*(\\d{4}|\\d{2}))?(?:\\s+\(month))?(?:\\s*(?:au|-)\\s*(?:dimanche\\s+|dim\\.?\\s+|samedi\\s+)?(\\d{1,2})(?:\\s*[/.]\\s*(\\d{1,2}))?(?:\\s*[/.]\\s*(?:\\d{4}|\\d{2}))?(?:\\s+\(month))?)?")
    private static let weekNumbered = make("(?:sem(?:aine)?\\.?\\s*(?:n\\s*o?\\s*)?|s)(\\d{1,2})(?:\\s*/\\s*(\\d{4}))?\\b(?!\\s*:\\d|\\s*h|\\s*-\\s*\\d)")
    private static let weekOrdinal = make("(?:(\\d)\\s?(?:ere|er|eme|em|nde|nd|e)|(premiere)|(deuxieme|seconde)|(troisieme)|(quatrieme))\\s+sem(?:aine)?\\b")
    private static let everyDay = make("tous\\s+les\\s+jours|toute\\s+la\\s+semaine")
    private static let monthDate = make("(\\d{1,2})(?:er)?\\s+\(month)(?:\\s+(\\d{4}))?")
    private static let slashDate = make("(\\d{1,2})\\s?[/.]\\s?(\\d{1,2})(?:\\s?[/.]\\s?(\\d{4}|\\d{2}))?(?!\\d|\\s?h|:\\d)")
    private static let dashDate = make("(\\d{1,2})-(\\d{1,2})(?:-(\\d{4}|\\d{2}))?(?!\\d|\\s?h|:\\d)")
    private static let decimal = make("\\d{1,2}[.,]\\d{1,2}(?:\\s?h(?:eures?)?)?(?![\\dh:a-z]|\\s*[-/]\\s*\\d)")
    private static let dayNumber = make("(\\d{1,2})(?:er)?(?![\\dh:]|\\s?h\\b|\\s*[-/]\\s*\\d|\\s+a\\s+\\d|\\s?[ap]m\\b)|(\\d{1,2})(?=\\s*:\\s+)")
    private static let time = make("(\\d{1,2})(?:[h:]|\\sh\\s|\\s?heures?\\s)([0-5]\\d)(?!\\d|\\s?h)|(\\d{1,2})\\s?h(?:eures?|rs?)?(?![a-z])|(\\d{1,2})\\s?([ap])m\\b|(midi|minuit)\\b|(\\d{1,2})(?!\\d)")
    private static let joint = make("\\s*(?:-+>?|=*>|/|jusqu'?\\s*(?:a|au)\\b|jusque\\b|a(?=\\s|\\d)|to\\b)\\s*(?:la\\s+)?(?:(?:fermeture|ferm\\w*|fin)\\b)?\\s*\\(?\\s*(?=\\d|mi)")
    private static let andJoint = make("\\s*et\\s*(?=\\d|mi)")
    private static let relative = make("(apres[- ]demain)|(demain)\\b|(aujourd'?hui|auj\\b|ce\\s+soir|ce\\s+matin|ce\\s+midi|cet?\\s+aprem|cet\\s+apres[- ]midi)")
    /// « Pas besoin de toi samedi », « tu bosses pas lundi » : le jour n'est pas travaillé.
    private static let notNeeded = make("(?:pas (?:besoin(?: de toi)?|de (?:taf|boulot|travail|shift|service))|(?:bosses?|bosseras|travailles?|travailleras|viens|viendras) (?:pas|rien|plus(?=\\s*(?:$|[,.!;)]|demain|ce soir|ce matin|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|finalement|du tout)))|(?:pas la peine|inutile) de (?:venir|passer)|(?:pas|plus) oblige d[e\'] ?(?:venir|passer)|restes? chez toi)\\b(?! avant\\b| plus tot\\b)")
    private static let nextOne = make("(?:prochaine?|qui vient)\\b")
    private static let firstPart = make("[a-z]{3,}(?=-)")
    private static let words = make("[a-z][a-z'-]*")
    private static let endsRange = make("\\s*[-/.]\\s?\\d")

    private func match(_ regex: NSRegularExpression?, at start: Int? = nil) -> NSTextCheckingResult? {
        let from: Int = start ?? at
        if from >= folded.length { return nil }
        return regex?.firstMatch(in: folded as String, options: [.anchored, .withTransparentBounds],
                                range: NSRange(location: from, length: folded.length - from))
    }

    private func group(_ m: NSTextCheckingResult, _ index: Int) -> String? {
        guard index < m.numberOfRanges else { return nil }
        let range: NSRange = m.range(at: index)
        return range.location == NSNotFound ? nil : folded.substring(with: range)
    }

    private func value(_ m: NSTextCheckingResult, _ index: Int) -> Int? { return group(m, index).flatMap { Int($0) } }

    private func year(_ m: NSTextCheckingResult, _ index: Int) -> Int? {
        return value(m, index).map { $0 < 100 ? 2000 + $0 : $0 }
    }

    private func isMonth(_ value: Int) -> Bool { return (1...12).contains(value) }

    /// Une heure plus loin sur la ligne : « 6/12 8h-12h » est une date, « 6/12 » seul des horaires.
    private func hasTime(after end: Int) -> Bool {
        let rest: String = folded.substring(from: min(end, folded.length))
        return rest.range(of: "\\d", options: .regularExpression) != nil
    }

    // MARK: Lecture

    private mutating func scan() -> [MessageToken] {
        while at < folded.length {
            let before: Int = at
            // Un caractère que rien ne lit ne doit jamais arrêter la lecture sur place.
            if !step() || at <= before { at = before + 1 }
        }
        return withoutChains()
    }

    /// « lundi-mercredi-vendredi » est une liste, « lundi-vendredi » une suite.
    private func withoutChains() -> [MessageToken] {
        var result: [MessageToken] = tokens
        for index in result.indices where index + 4 < tokens.count {
            let part: ArraySlice<MessageToken> = tokens[index...(index + 4)]
            let isChain: Bool = part.enumerated().allSatisfy { $0.offset % 2 == 0 ? $0.element.isDay : $0.element == .to }
            if isChain {
                result[index + 1] = .and
                result[index + 3] = .and
            }
        }
        return result
    }

    private var isWordStart: Bool {
        if at == 0 { return true }
        let previous: Character = Character(folded.substring(with: NSRange(location: at - 1, length: 1)))
        return !previous.isLetter && !previous.isNumber
    }

    private mutating func step() -> Bool {
        let c: Character = Character(folded.substring(with: NSRange(location: at, length: 1)))
        if c.isNumber { return number() }
        // « +33 6 … » est un numéro, « 9h-12h + 14h-18h » deux horaires.
        if c == "+", let m = match(Self.phone) { return skip(m) }
        if c.isLetter { return isWordStart || !(tokens.isEmpty) ? word() : false }
        if c == "=" , let m = match(Self.total) { return skip(m) }
        switch c {
        case ",", ";", ".", "!", "?", "|", "•": push(.comma)
        case ":": push(.link)
        case "/", "&", "+": push(tokens.last?.isRange == true ? .comma : .and)
        case "-": push(tokens.last?.isDay == true ? .to : .link)
        default: at += 1
        }
        return true
    }

    private mutating func push(_ token: MessageToken) {
        tokens.append(token)
        at += 1
    }

    private mutating func take(_ m: NSTextCheckingResult, _ token: MessageToken) -> Bool {
        tokens.append(token)
        at = m.range.location + max(1, m.range.length)
        return true
    }

    private mutating func skip(_ m: NSTextCheckingResult) -> Bool {
        at = m.range.location + max(1, m.range.length)
        return true
    }

    private var isAfterWeekday: Bool {
        if case .weekday? = tokens.last { return true }
        return false
    }

    private mutating func number() -> Bool {
        if let m = match(Self.phone) { return skip(m) }
        if let m = match(Self.pauseBefore) { return skip(m) }
        if let week = weekOrdinal() { return week }
        if let m = match(Self.monthDate), let day = value(m, 1), let name = group(m, 2), let month = ScheduleTextParser.monthNumber(name) {
            return take(m, .date(day: day, month: month, year: year(m, 3)))
        }
        if let date = numericDate() { return take(date.0, date.1) }
        // « 14:00 20:30 6,50 » : le total de la ligne, pas une heure impossible.
        if tokens.last?.isRange == true, let m = match(Self.decimal) { return skip(m) }
        if let range = range() { return range }
        if let m = match(Self.dayNumber), let day = value(m, 1) ?? value(m, 2), (1...31).contains(day), isAfterWeekday || isAfterArticle {
            return take(m, .date(day: day, month: nil, year: nil))
        }
        if let m = match(Self.time) {
            let minutes: Int? = clock(m)?.minutes
            let isBare: Bool = group(m, 7) != nil
            if let minutes = minutes, !isBare { return take(m, .hour(minutes)) }
            // « 14-88 » : une heure impossible collée à une autre.
            let joined: Bool = tokens.last == .link || tokens.last == .comma
            let isImpossible: Bool = isBare && (value(m, 7) ?? 0) > 31 && joined
            return take(m, isImpossible ? .broken : .number(value(m, 7) ?? 0))
        }
        while at < folded.length, Character(folded.substring(with: NSRange(location: at, length: 1))).isNumber { at += 1 }
        tokens.append(.word)
        return true
    }

    /// « le 28 », « du 28 au 31 ».
    private var isAfterArticle: Bool {
        let start: Int = max(0, at - 4)
        let before: String = folded.substring(with: NSRange(location: start, length: at - start))
        return before.range(of: "(?:^|\\s)(?:le|du|au|les)\\s+$", options: .regularExpression) != nil
    }

    private func numericDate() -> (NSTextCheckingResult, MessageToken)? {
        if let m = match(Self.slashDate), let day = value(m, 1), let month = value(m, 2), (1...31).contains(day), isMonth(month) {
            let end: Int = m.range.location + m.range.length
            // « samedi 21/11 CP » : le 21 novembre est bien un samedi, et 21 h à 11 h n'est pas un service.
            let isNoShift: Bool = day >= month && day - month < 12
            // « Mer 20/01 Repos » : un mois écrit « 01 » et un jour qui tombe juste.
            let isWritten: Bool = group(m, 1)?.count == 2 && group(m, 2)?.hasPrefix("0") == true && (isAfterWeekday && fits(day: day, month: month) || opensLine(before: end))
            let isSure: Bool = isWritten || day > 24 || value(m, 3) != nil || isAfterArticle || (isAfterWeekday && isNoShift && fits(day: day, month: month))
            if isSure || (hasTime(after: end) && !(tokens.last?.isRange ?? false) && !hasRangeJoint(after: end) && fits(day: day, month: month)) {
                return (m, .date(day: day, month: month, year: year(m, 3)))
            }
        }
        if let m = match(Self.dashDate), let day = value(m, 1), let month = value(m, 2), day > 24, day <= 31, isMonth(month) {
            return (m, .date(day: day, month: month, year: year(m, 3)))
        }
        return nil
    }

    /// « 19/01 : OFF » en début de ligne : une date, pas 19 h à 1 h.
    private func opensLine(before end: Int) -> Bool {
        return tokens.allSatisfy { $0 == .link } && folded.substring(from: min(end, folded.length)).range(of: "^\\s*(?::|[a-z])", options: .regularExpression) != nil
    }

    private func hasRangeJoint(after end: Int) -> Bool { return match(Self.endsRange, at: end) != nil }

    /// « lundi 9/12 14/18 » : le 9 décembre n'est pas un lundi, ce sont des heures.
    private func fits(day: Int, month: Int) -> Bool {
        guard case .weekday(let index)? = tokens.last else { return true }
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let year: Int = calendar.component(.year, from: Date())
        return [year - 1, year, year + 1].contains { (y: Int) -> Bool in
            guard let date = calendar.date(from: DateComponents(year: y, month: month, day: day, hour: 12)) else { return false }
            return ScheduleTextParser.weekdayIndex(date, calendar) == index
        }
    }

    private struct Clock {
        let minutes: Int
        let isWritten: Bool
        let isMidnight: Bool
        let end: Int
    }

    private func clock(_ m: NSTextCheckingResult) -> Clock? {
        let end: Int = m.range.location + m.range.length
        if let hour = value(m, 1), let minute = value(m, 2) { return hour < 24 || (hour == 24 && minute == 0) ? Clock(minutes: hour * 60 + minute, isWritten: true, isMidnight: hour == 24, end: end) : nil }
        if let hour = value(m, 3) { return hour <= 24 ? Clock(minutes: hour * 60, isWritten: true, isMidnight: hour == 24, end: end) : nil }
        if let hour = value(m, 4), let half = group(m, 5) {
            guard (1...12).contains(hour) else { return nil }
            return Clock(minutes: (hour % 12 + (half == "p" ? 12 : 0)) * 60, isWritten: true, isMidnight: false, end: end)
        }
        if let word = group(m, 6) { return Clock(minutes: word == "midi" ? 720 : 1440, isWritten: true, isMidnight: word == "minuit", end: end) }
        if let hour = value(m, 7) { return hour <= 24 ? Clock(minutes: hour * 60, isWritten: false, isMidnight: hour == 24, end: end) : nil }
        return nil
    }

    /// Deux heures reliées par un tiret, « à », « / », ou côte à côte si elles sont écrites en toutes lettres (« 10h 18h »).
    private mutating func range() -> Bool? {
        guard let first = match(Self.time) else { return nil }
        let start: Clock? = clock(first)
        let end: Int = first.range.location + first.range.length
        let link: NSTextCheckingResult? = match(Self.joint, at: end) ?? (isAfterEntre ? match(Self.andJoint, at: end) : nil)
        var next: Int = link.map { $0.range.location + $0.range.length } ?? end
        if link == nil {
            while next < folded.length, folded.substring(with: NSRange(location: next, length: 1)) == " " { next += 1 }
        }
        guard let second = match(Self.time, at: next) else { return nil }
        let stop: Clock? = clock(second)
        let last: Int = second.range.location + second.range.length
        guard let from = start, let to = stop else {
            if link == nil { return nil }
            at = last
            tokens.append(.broken)
            return true
        }
        if link == nil && !(from.isWritten && to.isWritten) { return nil }
        // « samedi midi 14h-18h » : « midi » dit le moment, les heures suivent.
        if link == nil && group(first, 6) != nil && match(Self.joint, at: last) != nil { return nil }
        // « 06-12-34 » n'est pas une plage.
        if !from.isWritten && !to.isWritten && match(Self.endsRange, at: last) != nil && folded.substring(with: NSRange(location: last, length: 1)) != " " { return nil }
        let begin: Int = from.isMidnight ? 0 : from.minutes
        let crosses: Bool = to.minutes < begin
        let finish: Int = to.minutes + (crosses ? 1440 : 0)
        let length: Int = finish - begin
        // « midi 11h-15h » : côte à côte, onze heures le lendemain n'aurait pas de sens.
        if link == nil && (length == 0 || length > 14 * 60) { return nil }
        // « vendredi 21/11 » qui ne tombe pas un vendredi : une date fausse, pas 21 h à 11 h.
        let isDate: Bool = crosses && length > 12 * 60 && !from.isWritten && !to.isWritten
            && link.map { folded.substring(with: $0.range).contains("/") } == true
        // « RDV lundi 18 à 7h45 » : le 18, pas 18 h jusqu'au matin.
        if crosses, length > 12 * 60, !from.isWritten, to.isWritten, isAfterWeekday, start != nil, from.minutes > 0, from.minutes <= 24 * 60 {
            tokens.append(.date(day: from.minutes / 60, month: nil, year: nil))
            at = end
            return true
        }
        at = last
        isAfterEntre = false
        tokens.append(length == 0 || length > 16 * 60 || isDate ? .broken
                      : .range(ShiftTimeRange(startMinutes: begin, endMinutes: finish, crossesMidnight: crosses)))
        return true
    }

    // MARK: Mots

    private mutating func word() -> Bool {
        for regex in [Self.pauseAfter, Self.total] {
            if let m = match(regex) { return skip(m) }
        }
        if isWordStart, let m = match(Self.notNeeded) { return take(m, .rest) }
        if let week = weekOrdinal() { return week }
        if let m = match(Self.weekNamed) { return take(m, .weekOffset(group(m, 1) == nil ? 0 : 1)) }
        if let m = match(Self.weekFrom), let day = value(m, 1) {
            let month: Int? = value(m, 2) ?? group(m, 4).flatMap { ScheduleTextParser.monthNumber($0) } ?? endMonth(m, day)
            return take(m, .week(day: day, month: month, year: year(m, 3)))
        }
        if let m = match(Self.weekNumbered), let number = value(m, 1), (1...53).contains(number) {
            return take(m, .weekNumber(number, year: value(m, 2)))
        }
        if let m = match(Self.everyDay) { return take(m, .everyDay) }
        if let m = match(Self.relative) { return take(m, .relative(group(m, 1) != nil ? 2 : (group(m, 2) != nil ? 1 : 0))) }
        if let m = match(Self.nextOne) { return take(m, tokens.last?.isDay == true ? .nextOne : .word) }
        if let m = match(Self.time), group(m, 6) != nil {
            // « midi-18h » est une plage, « lundi midi » non.
            if let range = range() { return range }
            return take(m, .word)
        }
        if let m = match(Self.firstPart), let day = weekday(folded.substring(with: m.range), isLineStart: false, m) { return take(m, .weekday(day)) }
        guard let m = match(Self.words) else { return false }
        return classify(m, folded.substring(with: m.range))
    }

    private mutating func weekOrdinal() -> Bool? {
        guard let m = match(Self.weekOrdinal) else { return nil }
        let written: Int? = (2...5).first { group(m, $0) != nil }.map { $0 - 1 }
        guard let number = value(m, 1) ?? written, (1...6).contains(number) else { return nil }
        return take(m, .weekOrdinal(number))
    }

    /// « semaine du 28 au 3 janvier » : le 28 est en décembre.
    private func endMonth(_ m: NSTextCheckingResult, _ day: Int) -> Int? {
        guard let last = value(m, 5), let month = value(m, 6) ?? group(m, 7).flatMap({ ScheduleTextParser.monthNumber($0) }) else { return nil }
        if last >= day { return month }
        return month == 1 ? 12 : month - 1
    }

    private static let restWords: Set<String> = ["repos", "off", "rh", "rc", "conge", "conges", "cp", "rtt", "vacances", "ferie", "maladie", "absent", "annule", "annulee",
                                                 "ecole", "cours", "cfa", "formation"]
    private static let secondWords: Set<String> = ["tu", "toi", "te", "t'es", "t'as", "ton", "tes"]
    private static let withWords: Set<String> = ["avec", "remplace", "remplaces", "remplacer", "remplacement", "chez", "par", "pour", "que", "a", "de", "d'"]
    private static let greetings: Set<String> = ["salut", "bonjour", "coucou", "hello", "bonsoir", "hey", "cc", "slt", "bjr", "merci", "bisous", "yo", "bon", "bonne",
                                                  // « Finalement samedi repos » : personne ne s'appelle Finalement.
                                                  "finalement", "greve", "neige", "intemperies", "canicule", "exceptionnellement", "desole", "desolee", "normalement", "apparemment", "malheureusement", "donc", "alors", "super", "nickel",
                                                  "imprevu", "correction", "erreur", "modif", "modification", "tiens", "ecoute", "bref", "parfait", "cool", "top", "dommage"]
    private static let known: Set<String> = [
        "caisse", "drive", "rayon", "accueil", "reserve", "salle", "cuisine", "bar", "plonge", "ouverture", "fermeture", "livraison",
        "boutique", "magasin", "stock", "mise", "service", "inventaire", "reunion", "matin", "soir", "midi", "aprem", "apres-midi", "journee",
        "nuit", "coupure", "ok", "planning", "horaires", "horaire", "semaine", "semaines", "travail", "taf", "poste", "equipe", "voici", "voila",
        "rappel", "info", "attention", "note", "nb", "ps", "total", "heures", "fin", "debut", "vaisselle", "terrasse", "vestiaire", "manutention",
        "boulangerie", "boucherie", "poissonnerie", "fruits", "legumes", "frais", "surgeles", "epicerie", "bazar", "textile", "sav", "comptoir",
        "noel", "paques", "toussaint", "jour", "jours", "date", "lieu", "je", "il", "elle", "on", "nous", "vous", "ils", "elles", "et", "ou", "le", "la", "les", "il", "puis", "sinon",
        "paye", "payee", "payes", "paie", "remuneration", "remunere", "salaire", "taux", "tarif", "tenue", "prime", "brut", "net", "mission", "extra", "dispo", "urgent", "besoin",
        "adresse", "contact", "pause", "repas", "panier", "transport", "prevoir", "possible", "changement",
        "du", "de", "des", "au", "aux", "en", "dans", "entre", "vers", "tous", "toutes", "chaque", "non", "oui", "rdv", "rendez-vous", "reprise", "vacances", "permanence", "astreinte", "tot", "tard"
    ]

    private mutating func classify(_ m: NSTextCheckingResult, _ raw: String) -> Bool {
        let word: String = raw.trimmingCharacters(in: CharacterSet(charactersIn: "'-"))
        let isLineStart: Bool = tokens.isEmpty
        let isLabel: Bool = isLineStart || (line[m.range.location].isUppercase && isFollowedByColon(m))
        if isLabel, word.count == 1, "lmjvsd".contains(word), startsShortDay(m) { return take(m, .letter(Character(word))) }
        if let day = weekday(word, isLineStart: isLabel, m) { return take(m, .weekday(day)) }
        if Self.restWords.contains(word) || (word == "r" && tokens.last?.isDay == true) { return take(m, .rest) }
        if Self.secondWords.contains(word) { return take(m, .second) }
        switch word {
        case "et": return take(m, .and)
        // « Pas samedi mais dimanche 9h-13h » : ce qui suit repart de zéro.
        case "mais": return take(m, .comma)
        case "au", "a", "jusqu'a", "jusqu'au": return take(m, tokens.last?.isDay == true && !leadsToPlace(m) ? .to : .word)
        case "sauf", "hors", "excepte": return take(m, .except)
        case "idem", "pareil": return take(m, .same)
        case "entre":
            isAfterEntre = true
            return take(m, .word)
        default: break
        }
        if let name = name(m, word) {
            tokens.append(.name(name))
            at = m.range.location + name.count
            return true
        }
        return take(m, .word)
    }

    /// « Samedi au magasin, lundi 9-17 » : un endroit, pas « du samedi au lundi ».
    private func leadsToPlace(_ m: NSTextCheckingResult) -> Bool {
        let rest: String = folded.substring(from: m.range.location + m.range.length)
        let places: String = "magasin|boutique|drive|depot|entrepot|caisses?|rayon|accueil|reserve|resto|restaurant|bar|cafe|salon|hotel|club|centre|marche|stand|poste|bureau|taf|taff|boulot|travail|lieu|stock|siege|comptoir|sav|cuisine|plonge|salle|terrasse|labo|quai|\\d{1,3} (?:bis |ter )?(?:rue|avenue|boulevard|bd|place|quai|impasse|chemin|allee)"
        return rest.range(of: "^\\s+(?:la |le |l')?(?:\(places))\\b", options: .regularExpression) != nil
    }

    /// Le reste de la ligne commence par une heure, un repos ou deux-points : « L 9h-13h », « Me : repos ».
    private func startsShortDay(_ m: NSTextCheckingResult) -> Bool {
        let rest: String = folded.substring(from: m.range.location + m.range.length)
        return rest.range(of: "^\\.?\\s*(?::|-)?\\s*(?:\\d|repos|off|rh|cp|conge|midi|de\\s+\\d|$)", options: .regularExpression) != nil
    }

    private func isFollowedByColon(_ m: NSTextCheckingResult) -> Bool {
        return folded.substring(from: m.range.location + m.range.length).range(of: "^\\s*:", options: .regularExpression) != nil
    }

    private static let weekdays: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    /// « vend », « samdi », « mecredi ».
    private func misspelled(_ word: String) -> Int? {
        if word.count >= 4, let day = Self.weekdays.firstIndex(where: { $0.hasPrefix(word) }) { return day }
        guard word.count >= 5 else { return nil }
        return Self.weekdays.firstIndex { ScheduleTextParser.editDistance($0, word) == 1 }
    }

    private func weekday(_ word: String, isLineStart: Bool, _ m: NSTextCheckingResult) -> Int? {
        let single: String = word.count > 5 && word.hasSuffix("s") ? String(word.dropLast()) : word
        if let day = ScheduleTextParser.weekday(ofWord: single) ?? misspelled(single) { return day }
        // « me », « je », « sa » sont aussi des mots : jour seulement en tête, devant des heures.
        guard word.count == 2, isLineStart, startsShortDay(m) else { return nil }
        return ["lu": 0, "ma": 1, "me": 2, "je": 3, "ve": 4, "sa": 5, "di": 6][word]
    }

    /// « Site Gare », « rue des Lilas » : un endroit, pas quelqu'un.
    private static let siteWords: Set<String> = ["site", "gare", "rue", "avenue", "boulevard", "place", "quai", "secteur", "zone", "hall", "entrepot", "depot", "magasin", "agence", "batiment", "client", "des"]

    /// « Aubin et Léa lundi 9h-13h » : deux prénoms, pas « Livraison et mardi ».
    private func isPairOfNames(_ after: String, from: Int) -> Bool {
        guard let link = after.range(of: "^\\s*(?:et|&)\\s+(?=[a-z]{2,})", options: .regularExpression) else { return false }
        let next: Int = from + after.distance(from: after.startIndex, to: link.upperBound)
        let word: String = String(after[link.upperBound...].prefix { $0.isLetter })
        return next < line.count && line[next].isUppercase && !Self.known.contains(word) && !Self.restWords.contains(word)
            && ScheduleTextParser.weekday(ofWord: word) == nil && misspelled(word) == nil
    }

    /// Un mot inconnu avec une majuscule au milieu d'une phrase, ou en tête devant deux-points, un jour ou une heure.
    private func name(_ m: NSTextCheckingResult, _ word: String) -> String? {
        let start: Int = m.range.location
        guard word.count >= 2, line[start].isUppercase, !Self.known.contains(word), !Self.greetings.contains(word) else { return nil }
        let before: String = folded.substring(to: start).trimmingCharacters(in: .whitespaces)
        let previous: String = before.split(whereSeparator: { !$0.isLetter && $0 != "'" }).last.map { String($0) } ?? ""
        let isJoined: Bool = before.last.map { $0.isLetter || $0 == "'" } ?? false
        if isJoined && (Self.withWords.contains(previous) || Self.greetings.contains(previous) || Self.siteWords.contains(previous)) { return nil }
        let after: String = folded.substring(from: start + m.range.length)
        if before.isEmpty {
            // « Tom G. : » et « Tom Garnier : » : le nom entier, puis deux-points ou la fin de la ligne.
            if let more = after.range(of: "^(?:\\s+[a-z][a-z'-]*\\.?){1,2}(?=\\s*(?::|$))", options: .regularExpression) {
                let length: Int = m.range.length + after.distance(from: after.startIndex, to: more.upperBound)
                let words: [Substring] = String(line[start..<(start + length)]).split(separator: " ")
                if words.allSatisfy({ $0.first?.isUppercase == true }) { return String(line[start..<(start + length)]) }
            }
            let isHeading: Bool = after.range(of: "^\\s*(?::|,|-|$|\\d|(?:lun|mar|mer|jeu|ven|sam|dim)(?:di|credi|edi|anche|dredi)?\\b)", options: .regularExpression) != nil
            return isHeading || isPairOfNames(after, from: start + m.range.length) ? String(line[start..<(start + m.range.length)]) : nil
        }
        // Une ligne tout en majuscules ne dit rien ; un début de phrase non plus.
        if isUppercase || [".", "!", "?", ":"].contains(before.last) && !(tokens.contains { $0.isDay }) { return nil }
        // « … de 13h à 20h. Tenue de sécurité obligatoire » : une phrase commence, personne n'est nommé.
        if [".", "!", "?"].contains(before.last), after.range(of: "^\\s+(?!(?:lun|mar|mer|jeu|ven|sam|dim)(?:di|credi|edi|anche|dredi)?\\b)[a-z]", options: .regularExpression) != nil { return nil }
        return String(line[start..<(start + m.range.length)])
    }
}
