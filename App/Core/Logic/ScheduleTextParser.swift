import Foundation

// Lecture d'un planning à partir de lignes de texte positionnées (section 16).
// Logique pure : Foundation seulement. Aucune lecture dans l'ordre du texte : tout passe par la position
// (en-têtes de jours = colonnes, une personne par ligne). Rien n'est deviné en silence : chaque créneau a une
// confiance et une raison, et les cas incertains remontent à l'écran de validation.

/// Une ligne de texte reconnue, avec sa position dans l'image. Coordonnées normalisées 0 à 1, origine en haut à gauche.
struct OCRTextLine: Equatable {
    let text: String
    let minX: Double
    let minY: Double
    let width: Double
    let height: Double
    /// Confiance de la reconnaissance, 0 à 1.
    let confidence: Double

    init(text: String, minX: Double, minY: Double, width: Double, height: Double, confidence: Double = 1.0) {
        self.text = text
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
        self.confidence = confidence
    }

    var midX: Double { return minX + width / 2 }
    var midY: Double { return minY + height / 2 }
}

enum ScheduleRestKind: Equatable {
    case rest
    case leave
    /// École, cours ou formation : ni un créneau de taf, ni un repos.
    case school
}

/// Une plage horaire en minutes depuis minuit du jour de la case. `endMinutes` dépasse 1440 si la fin est le lendemain.
struct ShiftTimeRange: Equatable {
    let startMinutes: Int
    let endMinutes: Int
    let crossesMidnight: Bool

    var durationMinutes: Int { return endMinutes - startMinutes }
}

/// Contenu d'une case du tableau.
enum ScheduleCellContent: Equatable {
    case empty
    case rest(ScheduleRestKind)
    case shifts([ShiftTimeRange])
    case unreadable
}

/// En-tête de colonne : "L 23", "Mardi 24/11", "Dim".
struct ScheduleDayHeader: Equatable {
    /// Jours possibles, 0 = lundi ... 6 = dimanche. Plusieurs valeurs pour la lettre "M" seule.
    let weekdays: [Int]
    let dayOfMonth: Int?
    let month: Int?
}

/// Titre de semaine : "Planning du 23 au 29 nov."
struct ScheduleWeekTitle: Equatable {
    let day: Int
    /// Mois du premier jour (déduit de la fin si le début n'en porte pas).
    let startMonth: Int?
    let year: Int?
}

enum ScheduleConfidenceLevel: Equatable {
    case high
    case mid
    case low
}

enum ScheduleConfidence {
    static let highThreshold: Double = 0.85
    static let midThreshold: Double = 0.6

    static func level(_ confidence: Double) -> ScheduleConfidenceLevel {
        if confidence >= highThreshold { return .high }
        if confidence >= midThreshold { return .mid }
        return .low
    }

    static func percent(_ confidence: Double) -> Int {
        let clamped = min(1.0, max(0.0, confidence))
        return Int((clamped * 100).rounded())
    }
}

struct ParsedShift: Equatable {
    /// Début du jour de la case (selon le calendrier des options).
    let day: Date
    let startMinutes: Int
    let endMinutes: Int
    let confidence: Double
    /// Pourquoi ce créneau est moins sûr (nil si rien à signaler).
    let reason: String?
    let rawText: String
    let crossesMidnight: Bool

    var level: ScheduleConfidenceLevel { return ScheduleConfidence.level(confidence) }

    func interval(calendar: Calendar) -> (start: Date, end: Date) {
        let start = ScheduleTextParser.date(day: day, minutes: startMinutes, calendar: calendar)
        let end = ScheduleTextParser.date(day: day, minutes: endMinutes, calendar: calendar)
        return (start, end)
    }
}

struct ParsedRestDay: Equatable {
    let day: Date
    let kind: ScheduleRestKind
}

/// Une case dont le texte n'a pas pu être lu : elle remonte à l'utilisateur, jamais devinée.
struct UnreadableCell: Equatable {
    let day: Date
    let rawText: String
}

/// Rectangle en coordonnées normalisées (0 à 1, origine en haut à gauche), pour surligner une ligne sur la photo.
struct NormalizedRect: Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

struct ScheduleNameCandidate: Equatable {
    let rowIndex: Int
    let name: String
    /// 1 = identique, 0,9 = contenu, 0,8 = initiales, 0,55 = ressemble (une lettre d'écart).
    let score: Double
}

enum ScheduleParseFailure: Equatable {
    /// Aucun texte lisible.
    case noText
    /// Pas d'en-têtes de jours reconnus (trois jours au moins).
    case noHeader
    /// Le tableau est là mais aucune ligne ne ressemble au nom donné.
    case nameNotFound
}

struct ScheduleParseResult: Equatable {
    var failure: ScheduleParseFailure? = nil
    /// Noms de toutes les lignes du tableau, dans l'ordre (pour choisir sa ligne).
    var rowNames: [String] = []
    var candidates: [ScheduleNameCandidate] = []
    var chosenRowIndex: Int? = nil
    /// Plusieurs lignes ressemblent au nom : l'utilisateur doit confirmer ou choisir.
    var needsLineChoice: Bool = false
    var shifts: [ParsedShift] = []
    var restDays: [ParsedRestDay] = []
    var unreadable: [UnreadableCell] = []
    var emptyCellCount: Int = 0
    var weekStart: Date? = nil
    /// Zone de la ligne retenue sur la photo d'origine.
    var highlight: NormalizedRect? = nil
    /// Les dates n'étaient pas sur la photo : la semaine est une hypothèse.
    var datesGuessed: Bool = false
    var warnings: [String] = []
    var averageConfidence: Double = 0
    /// Les heures lues font le total imprimé à côté du nom. Nil : pas de total, ou un jour d'école ou de congé qui compte aussi.
    var matchesTotal: Bool? = nil

    static func failed(_ failure: ScheduleParseFailure) -> ScheduleParseResult {
        var result = ScheduleParseResult()
        result.failure = failure
        return result
    }
}

struct ScheduleParseOptions {
    /// Variantes du nom de l'utilisateur : prénom, nom, initiales, surnoms.
    var names: [String]
    var referenceDate: Date
    var calendar: Calendar
    /// Ligne choisie par l'utilisateur (indice dans `rowNames`).
    var forcedRowIndex: Int?
    /// Décalage en semaines, utilisé seulement quand les dates ne sont pas sur la photo.
    var guessedWeekOffset: Int
    /// Heures des codes déjà connus (« M », « S1 ») ; la légende de la page passe avant.
    var codes: [String: [ShiftTimeRange]] = [:]
    /// Codes expliqués sur la page elle-même.
    var legend: [String: [ShiftTimeRange]] = [:]

    init(names: [String],
         referenceDate: Date,
         calendar: Calendar = Calendar.current,
         forcedRowIndex: Int? = nil,
         guessedWeekOffset: Int = 0) {
        self.names = names
        self.referenceDate = referenceDate
        self.calendar = calendar
        self.forcedRowIndex = forcedRowIndex
        self.guessedWeekOffset = guessedWeekOffset
    }
}

enum ScheduleTextParser {
    static let blurredReason: String = "La lecture de cette case est peu nette."
    static let strayTextWarning: String = "Du texte hors des colonnes a été ignoré."

    // MARK: - Texte

    /// Minuscules, sans accents.
    static func fold(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        return folded.lowercased()
    }

    /// Suites de lettres et suites de chiffres, repliées. Le reste sépare.
    static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var currentIsDigit = false
        for ch in fold(text) {
            let isDigit = ch.isASCII && ch.isNumber
            let isLetter = ch.isLetter
            if isDigit || isLetter {
                if !current.isEmpty && isDigit != currentIsDigit {
                    result.append(current)
                    current = ""
                }
                current.append(ch)
                currentIsDigit = isDigit
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func digitValue(_ ch: Character) -> Int? {
        if !ch.isASCII { return nil }
        return ch.wholeNumberValue
    }

    // MARK: - Heures

    private static func normalizedChars(_ text: String) -> [Character] {
        var out: [Character] = []
        for ch in fold(text) {
            switch ch {
            case "\u{2013}", "\u{2014}", "\u{2212}", "\u{2011}", "\u{2012}", "\u{2192}", "~":
                out.append("-")
            case "\u{00A0}", "\u{202F}", "\t", "\n":
                out.append(" ")
            default:
                out.append(ch)
            }
        }
        return out
    }

    /// Lit une heure à partir de `start` : "9", "9h", "9h30", "09:00", "16:30". Renvoie les minutes depuis minuit.
    private static func parseTime(_ c: [Character], _ start: Int, allowsFraction: Bool = false) -> (minutes: Int, next: Int)? {
        var i = start
        var hour = 0
        var hourDigits = 0
        while i < c.count, hourDigits < 2, let d = digitValue(c[i]) {
            hour = hour * 10 + d
            hourDigits += 1
            i += 1
        }
        if hourDigits == 0 { return nil }
        if i < c.count, digitValue(c[i]) != nil { return nil }
        var minute = 0
        if i < c.count, c[i] == ":" || c[i] == "h" {
            let isColon = c[i] == ":"
            i += 1
            if i + 1 < c.count, let m1 = digitValue(c[i]), let m2 = digitValue(c[i + 1]) {
                minute = m1 * 10 + m2
                i += 2
                if i < c.count, digitValue(c[i]) != nil { return nil }
            } else if isColon {
                return nil
            }
        } else if allowsFraction, let fraction = parseFraction(c, i) {
            minute = fraction.minutes
            i = fraction.next
        }
        if hour > 24 || minute > 59 { return nil }
        if hour == 24 && minute > 0 { return nil }
        return (hour * 60 + minute, i)
    }

    /// « 13.30 » et « 8,5 » : des minutes d'horloge, ou des quarts d'heure écrits en décimal (,25 ,5 ,75).
    private static func parseFraction(_ c: [Character], _ dot: Int) -> (minutes: Int, next: Int)? {
        guard dot < c.count, c[dot] == "." || c[dot] == "," else { return nil }
        var digits: String = ""
        var i: Int = dot + 1
        while i < c.count, digitValue(c[i]) != nil { digits.append(c[i]); i += 1 }
        let known: [String: Int] = ["00": 0, "15": 15, "30": 30, "45": 45, "5": 30, "25": 15, "50": 30, "75": 45]
        guard let minutes = known[digits], i >= c.count || (c[i] != "." && c[i] != ",") else { return nil }
        return (minutes, i)
    }

    private static func skipSpaces(_ c: [Character], _ from: Int) -> Int {
        var i = from
        while i < c.count, c[i] == " " { i += 1 }
        return i
    }

    /// Toutes les plages horaires d'un texte : "9-16", "9h-16h", "09:00-16:30", "8h-12h / 14h-18h", "9h à 16h".
    static func parseRanges(in text: String) -> [ShiftTimeRange] {
        let c = normalizedChars(text)
        var ranges: [ShiftTimeRange] = []
        var i = 0
        while i < c.count {
            if digitValue(c[i]) == nil {
                i += 1
                continue
            }
            guard let t1 = parseTime(c, i, allowsFraction: true) else {
                while i < c.count, digitValue(c[i]) != nil { i += 1 }
                continue
            }
            var j = skipSpaces(c, t1.next)
            var matched = false
            if j < c.count, c[j] == "-" {
                j += 1
                matched = true
            } else if j + 1 < c.count, c[j] == "a", c[j + 1] == " " || digitValue(c[j + 1]) != nil {
                j += 1
                matched = true
            }
            if !matched {
                i = max(t1.next, i + 1)
                continue
            }
            j = skipSpaces(c, j)
            guard j < c.count, let t2 = parseTime(c, j, allowsFraction: true) else {
                i = max(t1.next, i + 1)
                continue
            }
            i = max(t2.next, i + 1)
            if t2.minutes == t1.minutes { continue }
            if t2.minutes > t1.minutes {
                ranges.append(ShiftTimeRange(startMinutes: t1.minutes, endMinutes: t2.minutes, crossesMidnight: false))
            } else {
                ranges.append(ShiftTimeRange(startMinutes: t1.minutes, endMinutes: t2.minutes + 1440, crossesMidnight: true))
            }
        }
        return ranges
    }

    /// Une seule heure saisie à la main ("9:00", "09h", "9h30"). Nil si le texte n'est pas une heure.
    static func parseClockInput(_ text: String) -> Int? {
        let c = normalizedChars(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if c.isEmpty { return nil }
        guard let t = parseTime(c, 0) else { return nil }
        if t.next != c.count { return nil }
        if t.minutes >= 1440 { return nil }
        return t.minutes
    }

    /// Une heure tapée au clavier, comme elle vient : « 930 », « 9 h 30 », « 9.30 », « 9 heures », « midi », « 24h ».
    static func typedClock(_ text: String) -> Int? {
        if let known = parseClockInput(text) { return known }
        var t: String = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).filter { !$0.isWhitespace }
        if t == "midi" { return 720 }
        if t == "minuit" || t == "24h" || t == "24h00" || t == "24:00" { return 0 }
        for word in ["heures", "heure"] { t = t.replacingOccurrences(of: word, with: "h") }
        for mark in [".", ",", ";"] { t = t.replacingOccurrences(of: mark, with: ":") }
        if (3...4).contains(t.count), t.allSatisfy({ $0.isASCII && $0.isNumber }) { t = "\(t.dropLast(2)):\(t.suffix(2))" }
        return parseClockInput(t)
    }

    private static let restWords: Set<String> = ["r", "repos", "rh", "off", "rc"]
    private static let leaveWords: Set<String> = ["conge", "conges", "cp", "rtt", "vacances", "ferie", "maladie", "absent", "abs",
                                                  "paternite", "maternite", "parental", "pied"]
    private static let schoolWords: Set<String> = ["ecole", "cours", "cfa", "formation"]
    private static let fillerWords: Set<String> = ["paye", "payes", "jour", "de", "du", "le", "en", "h", "sans", "solde", "annuel", "mise", "a"]

    /// « Hepos », « Renos », « Repo » : « Repos » lu sur un texte minuscule, à une lettre près.
    private static func isBlurredRest(_ word: String) -> Bool {
        let others: Set<String> = ["repas", "depos", "depot"]
        if word == "repo" { return true }
        return word.count == 5 && !others.contains(word) && editDistance(word, "repos") == 1
    }

    private static func isDayOffWord(_ word: String) -> Bool {
        return restWords.contains(word) || leaveWords.contains(word) || schoolWords.contains(word)
    }

    /// Heures isolées avec leurs minutes : "09:00 17:00", "9h30". Nil si le texte contient autre chose.
    static func isolatedTimes(in text: String) -> [Int]? {
        let c = normalizedChars(text)
        var times: [Int] = []
        var i = 0
        while i < c.count {
            if c[i] == " " { i += 1; continue }
            guard digitValue(c[i]) != nil, let time = parseTime(c, i), time.next - i >= 4 else { return nil }
            times.append(time.minutes)
            i = time.next
        }
        return times.isEmpty ? nil : times
    }

    /// Début et fin écrits l'un sous l'autre dans la même case, sans tiret.
    private static func pairedTimes(in text: String) -> ShiftTimeRange? {
        guard let times = isolatedTimes(in: text), times.count == 2, times[0] != times[1] else { return nil }
        let isNextDay = times[1] < times[0]
        return ShiftTimeRange(startMinutes: times[0], endMinutes: times[1] + (isNextDay ? 1440 : 0),
                              crossesMidnight: isNextDay)
    }

    /// Contenu d'une case : horaires, repos, congé, vide ou illisible.
    static func parseCell(_ text: String) -> ScheduleCellContent {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }
        let emptyChars: Set<Character> = [" ", "-", "_", ".", "/", "|", "\u{2013}", "\u{2014}"]
        if trimmed.allSatisfy({ emptyChars.contains($0) }) { return .empty }

        let words: [String] = tokens(trimmed).filter { Int($0) == nil }
        let hasRestWord = words.contains(where: { isDayOffWord($0) })
        let ranges = parseRanges(in: trimmed)
        if !ranges.isEmpty {
            if hasRestWord { return .unreadable }
            return .shifts(ranges)
        }
        if let pair = pairedTimes(in: trimmed) { return .shifts([pair]) }
        if words.isEmpty { return .unreadable }
        if words.count == 1 && isBlurredRest(words[0]) { return .rest(.rest) }
        let allKnown = words.allSatisfy { isDayOffWord($0) || fillerWords.contains($0) }
        if allKnown && hasRestWord {
            if words.contains(where: { schoolWords.contains($0) }) { return .rest(.school) }
            if words.contains(where: { leaveWords.contains($0) }) { return .rest(.leave) }
            return .rest(.rest)
        }
        return .unreadable
    }

    // MARK: - En-têtes et titre

    private static let weekdayWords: [String: [Int]] = [
        "lundi": [0], "lun": [0], "lu": [0], "l": [0],
        "mardi": [1], "mar": [1], "ma": [1],
        "mercredi": [2], "mer": [2], "me": [2],
        "jeudi": [3], "jeu": [3], "je": [3], "j": [3],
        "vendredi": [4], "ven": [4], "ve": [4], "v": [4],
        "samedi": [5], "sam": [5], "sa": [5], "s": [5],
        "dimanche": [6], "dim": [6], "di": [6], "d": [6],
        "m": [1, 2],
        "monday": [0], "mon": [0], "tuesday": [1], "tue": [1], "wednesday": [2], "wed": [2],
        "thursday": [3], "thu": [3], "friday": [4], "fri": [4], "saturday": [5], "sat": [5],
        "sunday": [6], "sun": [6]
    ]

    /// Jour d'un mot entier d'au moins trois lettres ("lun", "mardi", "Friday"). Nil sinon.
    static func weekday(ofWord word: String) -> Int? {
        let folded = fold(word)
        guard folded.count >= 3, let days = weekdayWords[folded], days.count == 1 else { return nil }
        return days[0]
    }

    private static let monthNames: [String] = [
        "janvier", "fevrier", "mars", "avril", "mai", "juin",
        "juillet", "aout", "septembre", "octobre", "novembre", "decembre"
    ]

    private static let englishMonthNames: [String] = [
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december"
    ]

    /// Numéro de mois (1 à 12) d'un mot replié : "nov", "novembre", "janv". Nil si ambigu ou inconnu.
    static func monthNumber(_ token: String) -> Int? {
        if token.count < 3 { return nil }
        var found: Int? = nil
        for (index, name) in monthNames.enumerated() {
            if name.hasPrefix(token) || englishMonthNames[index].hasPrefix(token) {
                if found != nil { return nil }
                found = index + 1
            }
        }
        return found
    }

    private static func smallInt(_ s: String, _ maxValue: Int) -> Int? {
        if s.count > 2 { return nil }
        guard let n = Int(s), n >= 1, n <= maxValue else { return nil }
        return n
    }

    private static func yearValue(_ s: String) -> Int? {
        if s.count != 4 { return nil }
        guard let y = Int(s), y >= 2000, y <= 2100 else { return nil }
        return y
    }

    static func parseDayHeader(_ text: String) -> ScheduleDayHeader? {
        let t = tokens(text)
        guard let first = t.first, let days = weekdayWords[first] else { return nil }
        var dayOfMonth: Int? = nil
        var month: Int? = nil
        var index = 1
        while index < t.count {
            let token = t[index]
            if let n = smallInt(token, 31) {
                if dayOfMonth == nil {
                    dayOfMonth = n
                } else if month == nil && n <= 12 {
                    month = n
                } else {
                    return nil
                }
            } else if yearValue(token) != nil {
                // année ignorée
            } else if let m = monthNumber(token) {
                month = m
            } else {
                return nil
            }
            index += 1
        }
        if month != nil && dayOfMonth == nil { return nil }
        return ScheduleDayHeader(weekdays: days, dayOfMonth: dayOfMonth, month: month)
    }

    /// Date seule en tête de colonne : "28/12", "28/12/2026", "28 déc.". Jamais "8-12", qui est un horaire.
    static func parseDateHeader(_ text: String) -> (day: Int, month: Int)? {
        let t = tokens(text)
        guard t.count == 2 || (t.count == 3 && yearValue(t[2]) != nil) else { return nil }
        guard let day = smallInt(t[0], 31) else { return nil }
        if let month = monthNumber(t[1]) { return (day, month) }
        guard text.contains("/") || text.contains("."), let month = smallInt(t[1], 12) else { return nil }
        return (day, month)
    }

    /// Total d'heures imprimé sous le nom : "35h00 +17h00" donne 2100. Nil si le texte contient autre chose.
    /// `isTotal` reste vrai pour un solde seul ("-35h00"), qui n'est pas un nom non plus.
    static func parseRowTotal(_ text: String) -> (isTotal: Bool, minutes: Int?) {
        let compact = String(normalizedChars(text).filter { $0 != " " })
        let pattern = #"^[+-]?\d{1,3}h\d{0,2}([+-]\d{1,3}h\d{0,2})?$"#
        guard compact.range(of: pattern, options: .regularExpression) != nil else { return (false, nil) }
        let t = tokens(compact)
        guard let first = compact.first, digitValue(first) != nil, let hours = Int(t[0]) else { return (true, nil) }
        var minutes = 0
        if t.count >= 3, compact.dropFirst(t[0].count + 1).first?.isNumber == true, let m = Int(t[2]), m < 60 { minutes = m }
        return (true, hours * 60 + minutes)
    }

    private static func isHalfDayLabel(_ text: String) -> Bool {
        let label = tokens(text).joined(separator: " ")
        return label == "matin" || label == "apres midi"
    }

    /// "Planning du 23 au 29 nov.", "Semaine du 23/11 au 29/11", "du 28 au 3 déc."
    static func parseWeekTitle(_ text: String) -> ScheduleWeekTitle? {
        let t = tokens(text)
        guard let duIndex = t.firstIndex(of: "du") else { return nil }
        var i = duIndex + 1
        guard i < t.count, let d1 = smallInt(t[i], 31) else { return nil }
        i += 1
        var m1: Int? = nil
        var year: Int? = nil
        if i < t.count {
            if let m = smallInt(t[i], 12) {
                m1 = m
                i += 1
            } else if let m = monthNumber(t[i]) {
                m1 = m
                i += 1
            }
        }
        if i < t.count, let y = yearValue(t[i]) {
            year = y
            i += 1
        }
        if i < t.count, t[i] == "au" || t[i] == "a" {
            i += 1
        }
        var d2: Int? = nil
        var m2: Int? = nil
        if i < t.count, let d = smallInt(t[i], 31) {
            d2 = d
            i += 1
            if i < t.count {
                if let m = smallInt(t[i], 12) {
                    m2 = m
                    i += 1
                } else if let m = monthNumber(t[i]) {
                    m2 = m
                    i += 1
                }
            }
            if year == nil, i < t.count, let y = yearValue(t[i]) {
                year = y
            }
        }
        var startMonth: Int? = m1
        if startMonth == nil, let end = m2 {
            if let endDay = d2, d1 > endDay {
                startMonth = end == 1 ? 12 : end - 1
            } else {
                startMonth = end
            }
        }
        if startMonth == nil && year == nil && d2 == nil { return nil }
        return ScheduleWeekTitle(day: d1, startMonth: startMonth, year: year)
    }

    // MARK: - Noms

    /// Nom replié, ponctuation retirée : "L.M." devient "l m".
    static func normalizeName(_ text: String) -> String {
        return tokens(text).joined(separator: " ")
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a)
        let y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var previous: [Int] = Array(0...y.count)
        for i in 1...x.count {
            var current: [Int] = [i]
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                current.append(min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost))
            }
            previous = current
        }
        return previous[y.count]
    }

    /// Ressemblance entre un nom de ligne et les variantes du profil. Insensible aux accents et à la casse.
    static func nameScore(rowName: String, variants: [String]) -> Double {
        let rn = normalizeName(rowName)
        if rn.isEmpty { return 0 }
        let rt: [String] = rn.split(separator: " ").map { String($0) }
        let rc = rt.joined()
        var best = 0.0
        for variant in variants {
            let v = normalizeName(variant)
            let vt: [String] = v.split(separator: " ").map { String($0) }
            if vt.isEmpty { continue }
            let vc = vt.joined()
            var score = 0.0
            if rn == v || rc == vc {
                score = 1.0
            } else if vt.allSatisfy({ rt.contains($0) }) {
                score = 0.9
            } else if vt.count >= 2 && vt.allSatisfy({ word in
                rt.contains { $0 == word || (min($0.count, word.count) >= 4 && ($0.hasPrefix(word) || word.hasPrefix($0))) }
            }) {
                score = 0.85
            } else if vt.count >= 2 && rt.contains(where: { $0.count >= 4 }) && rt.allSatisfy({ vt.contains($0) }) {
                // Une seule des deux lignes du nom a été lue.
                score = 0.8
            } else if rt.count >= 2 && vc.count >= 2 && vc.count <= 3 && String(rt.compactMap { $0.first }) == vc {
                score = 0.8
            } else {
                var similar = false
                for vtok in vt where vtok.count >= 3 {
                    for rtok in rt where rtok.count >= 3 {
                        if editDistance(vtok, rtok) == 1 { similar = true }
                    }
                }
                if similar { score = 0.55 }
            }
            best = max(best, score)
        }
        return best
    }

    /// Noms à retenir après un import validé : la ligne choisie, plus les anciennes variantes qui ne désignent personne d'autre.
    static func learnedNames(_ names: [String], rowNames: [String], chosen: Int) -> [String] {
        guard rowNames.indices.contains(chosen), !normalizeName(rowNames[chosen]).isEmpty else { return names }
        let mine = rowNames[chosen].replacingOccurrences(of: ",", with: " ")
        let kept = names.filter { name in
            normalizeName(name) != normalizeName(mine) && !rowNames.indices.contains {
                $0 != chosen && nameScore(rowName: rowNames[$0], variants: [name]) >= 0.5
            }
        }
        return [mine] + kept
    }

    // MARK: - Dates

    static func weekdayIndex(_ date: Date, _ cal: Calendar) -> Int {
        return (cal.component(.weekday, from: date) + 5) % 7
    }

    /// Date d'un jour du mois la plus proche de `near`, mois et année déduits si absents.
    static func resolveDay(day: Int, month: Int?, year: Int?, near: Date, calendar cal: Calendar) -> Date? {
        let refYear = cal.component(.year, from: near)
        var years: [Int] = [refYear - 1, refYear, refYear + 1]
        if let y = year { years = [y] }
        var months: [Int] = Array(1...12)
        if let m = month { months = [m] }
        var best: Date? = nil
        var bestDistance = Double.infinity
        for y in years {
            for m in months {
                var comps = DateComponents()
                comps.year = y
                comps.month = m
                comps.day = day
                guard let d = cal.date(from: comps) else { continue }
                if cal.component(.day, from: d) != day || cal.component(.month, from: d) != m { continue }
                let startOfDay = cal.startOfDay(for: d)
                let distance = abs(startOfDay.timeIntervalSince(near))
                if distance < bestDistance {
                    bestDistance = distance
                    best = startOfDay
                }
            }
        }
        return best
    }

    static func searchDate(day: Int, month: Int?, weekday: Int, anchor: Date, calendar cal: Calendar) -> Date? {
        var offsets: [Int] = [0]
        for step in 1...45 {
            offsets.append(step)
            offsets.append(-step)
        }
        for offset in offsets {
            guard let d = cal.date(byAdding: .day, value: offset, to: anchor) else { continue }
            if cal.component(.day, from: d) != day { continue }
            if weekdayIndex(d, cal) != weekday { continue }
            if let m = month, cal.component(.month, from: d) != m { continue }
            return cal.startOfDay(for: d)
        }
        return nil
    }

    static func firstDate(onOrAfter start: Date, weekday: Int, calendar cal: Calendar) -> Date? {
        for offset in 0...6 {
            guard let d = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            if weekdayIndex(d, cal) == weekday { return cal.startOfDay(for: d) }
        }
        return nil
    }

    /// Instant d'une heure en minutes depuis minuit du jour `day` (1440 et plus : jours suivants).
    static func date(day: Date, minutes: Int, calendar: Calendar) -> Date {
        let extraDays = minutes / 1440
        let remainder = minutes % 1440
        var base = calendar.startOfDay(for: day)
        if extraDays > 0, let shifted = calendar.date(byAdding: .day, value: extraDays, to: base) {
            base = calendar.startOfDay(for: shifted)
        }
        if let d = calendar.date(bySettingHour: remainder / 60, minute: remainder % 60, second: 0, of: base) {
            return d
        }
        return base.addingTimeInterval(Double(remainder) * 60)
    }

    // MARK: - Grille

    private struct HeaderToken {
        let line: OCRTextLine
        let header: ScheduleDayHeader
    }

    private struct GridColumn {
        let weekday: Int
        let dayOfMonth: Int?
        let month: Int?
        let midX: Double
    }

    private struct GridRow {
        var name: String
        var cells: [Int: [OCRTextLine]]
        var lastY: Double
        var lines: [OCRTextLine]
        var totalMinutes: Int?
    }

    private struct Grid {
        var columns: [GridColumn]
        var rows: [GridRow]
        var pitch: Double
        var layoutUncertain: Bool
        var strayCount: Int
        var isTransposed: Bool
    }

    struct RowCluster {
        var lines: [OCRTextLine]
        var meanY: Double
    }

    static func median(_ values: [Double]) -> Double {
        if values.isEmpty { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }

    /// Écart de hauteur permis sur une même rangée : une part de la hauteur du texte, avec un plancher pour les photos un peu penchées.
    /// Sur un texte minuscule (tableau perdu dans une capture d'écran), ce plancher mélangerait des rangées voisines.
    static func rowTolerance(_ height: Double, share: Double, floor: Double = 0.008) -> Double {
        return max(min(floor, height * max(0.75, share)), height * share)
    }

    static func clusterRows(_ lines: [OCRTextLine], tolerance: Double) -> [RowCluster] {
        let sorted = lines.sorted { $0.midY < $1.midY }
        var clusters: [RowCluster] = []
        for line in sorted {
            if let last = clusters.last, abs(line.midY - last.meanY) <= tolerance {
                var updated = last
                updated.lines.append(line)
                let total = updated.lines.reduce(0.0) { $0 + $1.midY }
                updated.meanY = total / Double(updated.lines.count)
                clusters[clusters.count - 1] = updated
            } else {
                clusters.append(RowCluster(lines: [line], meanY: line.midY))
            }
        }
        return clusters
    }

    private static func transposed(_ line: OCRTextLine) -> OCRTextLine {
        return OCRTextLine(text: line.text, minX: line.minY, minY: line.minX,
                           width: line.height, height: line.width, confidence: line.confidence)
    }

    /// Faisceau de droites presque parallèles : la pente change peu à peu d'un bord à l'autre, comme les lignes d'une
    /// feuille photographiée en perspective. `base` est la pente à 0, `growth` ce qu'elle gagne jusqu'à 1.
    private struct Pencil {
        var base: Double = 0
        var growth: Double = 0

        func slope(at across: Double) -> Double { return base + growth * across }

        /// Position ramenée au milieu de la photo.
        func level(across: Double, along: Double) -> Double {
            let t = along - 0.5
            let scale = 1 + growth * t
            return scale > 0.5 ? (across - base * t) / scale : across
        }

        /// Inverse de `level`.
        func restore(across: Double, along: Double) -> Double {
            return across + slope(at: across) * (along - 0.5)
        }
    }

    private struct PencilPoint {
        let along: Double
        let across: Double
        let reach: Double
    }

    /// Droite robuste (médiane des pentes entre paires) à travers des couples position, pente.
    private static func robustPencil(_ samples: [(across: Double, slope: Double)]) -> Pencil {
        var growths: [Double] = []
        for i in 0..<samples.count {
            for j in 0..<i {
                let gap = samples[i].across - samples[j].across
                if abs(gap) < 0.05 { continue }
                growths.append((samples[i].slope - samples[j].slope) / gap)
            }
        }
        let growth = growths.count >= 3 ? median(growths) : 0
        return Pencil(base: median(samples.map { $0.slope - growth * $0.across }), growth: growth)
    }

    /// Mesure le faisceau entre voisins d'une même ligne (ou colonne), puis l'affine sur les lignes entières.
    private static func fitPencil(_ points: [PencilPoint], minGap: Double, maxGap: Double, threshold: Double) -> Pencil? {
        if points.count > 400 { return nil }
        var samples: [(across: Double, slope: Double)] = []
        for point in points {
            var nearest = maxGap
            var slope: Double? = nil
            for other in points {
                let gap = other.along - point.along
                if gap < minGap || gap >= nearest { continue }
                let drop = other.across - point.across
                if abs(drop) > min(point.reach, other.reach) { continue }
                nearest = gap
                slope = drop / gap
            }
            if let found = slope { samples.append((point.across, found)) }
        }
        if samples.count < 12 { return nil }
        var pencil = robustPencil(samples)
        let tolerance = median(points.map { $0.reach })
        for _ in 0..<2 {
            let current = pencil
            let leveled = points.map { (point: $0, level: current.level(across: $0.across, along: $0.along)) }
                .sorted { $0.level < $1.level }
            var groups: [[PencilPoint]] = []
            var lastLevel = -Double.infinity
            for item in leveled {
                if item.level - lastLevel > tolerance * 0.5 { groups.append([]) }
                groups[groups.count - 1].append(item.point)
                lastLevel = item.level
            }
            var lines: [(across: Double, slope: Double)] = []
            for group in groups where group.count >= 4 {
                let count = Double(group.count)
                let meanAlong = group.reduce(0.0) { $0 + $1.along } / count
                let meanAcross = group.reduce(0.0) { $0 + $1.across } / count
                let spread = group.reduce(0.0) { $0 + ($1.along - meanAlong) * ($1.along - meanAlong) }
                if spread / count < 0.005 { continue }
                let shared = group.reduce(0.0) { $0 + ($1.along - meanAlong) * ($1.across - meanAcross) }
                let slope = shared / spread
                lines.append((meanAcross - slope * (meanAlong - 0.5), slope))
            }
            // Trop peu de lignes entières pour mesurer une perspective : une seule pente pour toute la page.
            if lines.count < 3 {
                pencil = Pencil(base: median(samples.map { $0.slope }), growth: 0)
                break
            }
            pencil = robustPencil(lines)
        }
        let strongest = max(abs(pencil.slope(at: 0)), abs(pencil.slope(at: 1)))
        return strongest > threshold && strongest < 0.5 ? pencil : nil
    }

    private static func moved(_ line: OCRTextLine, midX: Double, midY: Double) -> OCRTextLine {
        return OCRTextLine(text: line.text, minX: midX - line.width / 2, minY: midY - line.height / 2,
                           width: line.width, height: line.height, confidence: line.confidence)
    }

    /// Une date à moitié cachée peut être mal lue ("20/12" pour "28/12") : écartée si les autres avancent d'un jour
    /// par colonne sans elle. Sa colonne est ensuite retrouvée par sa place.
    private static func withoutMisreadDates(_ lines: [OCRTextLine], near: Date, calendar cal: Calendar) -> [OCRTextLine] {
        let sorted = lines.sorted { $0.midX < $1.midX }
        if sorted.count < 5 || sorted.count > 7 { return lines }
        let dates: [Date?] = sorted.map { line in
            parseDateHeader(line.text).flatMap { resolveDay(day: $0.day, month: $0.month, year: nil, near: near, calendar: cal) }
        }
        func days(_ i: Int, _ j: Int) -> Int? {
            guard let a = dates[i], let b = dates[j] else { return nil }
            return cal.dateComponents([.day], from: a, to: b).day
        }
        let steps: [Int] = (1..<sorted.count).map { days($0 - 1, $0) ?? 0 }
        if steps.allSatisfy({ $0 >= 1 }) && steps.reduce(0, +) <= 6 { return lines }
        let pitch = median((1..<sorted.count).map { sorted[$0].midX - sorted[$0 - 1].midX })
        if pitch < 0.005 { return lines }
        var best: [Int] = []
        for anchor in sorted.indices {
            let agreeing = sorted.indices.filter { index in
                days(anchor, index) == Int(((sorted[index].midX - sorted[anchor].midX) / pitch).rounded())
            }
            if agreeing.count > best.count { best = agreeing }
        }
        return best.count >= 4 && sorted.count - best.count <= 2 ? best.map { sorted[$0] } : lines
    }

    /// "(4h00)" : une durée, pas un nom.
    private static func isDuration(_ text: String) -> Bool {
        let letters = fold(text).filter { $0.isLetter }
        return letters == "h" && text.contains { $0.isNumber }
    }

    /// « (4h00) » donne 240.
    private static func printedDuration(_ text: String) -> Int? {
        return isDuration(text) ? parseRowTotal(text.filter { $0 != "(" && $0 != ")" }).minutes : nil
    }

    private static func isCell(_ text: String) -> Bool {
        switch parseCell(text) {
        case .shifts, .rest: return true
        case .empty: return false
        case .unreadable: return !parseRanges(in: text).isEmpty
        }
    }

    /// Jour voisin d'une colonne connue, nil s'il sort de la semaine sans date pour le confirmer.
    private static func neighbour(of column: GridColumn, by offset: Int, midX: Double,
                                  near: Date, calendar cal: Calendar) -> GridColumn? {
        if let day = column.dayOfMonth, let month = column.month,
           let date = resolveDay(day: day, month: month, year: nil, near: near, calendar: cal),
           let moved = cal.date(byAdding: .day, value: offset, to: date) {
            return GridColumn(weekday: weekdayIndex(moved, cal), dayOfMonth: cal.component(.day, from: moved),
                              month: cal.component(.month, from: moved), midX: midX)
        }
        let weekday = column.weekday + offset
        if weekday < 0 || weekday > 6 { return nil }
        return GridColumn(weekday: weekday, dayOfMonth: nil, month: nil, midX: midX)
    }

    /// Jours dont l'en-tête n'a pas été lu (page repliée, reflet, ombre), retrouvés par leur place.
    /// Entre deux jours : l'écart et le nombre de jours doivent dire la même chose. Au bord : il faut des cases à cet endroit.
    private static func completed(_ known: [GridColumn], lines: [OCRTextLine], isTransposed: Bool, headerY: Double,
                                  near: Date, calendar cal: Calendar) -> [GridColumn] {
        if known.count < 3 || known.count >= 7 { return known }
        let pitch = median((1..<known.count).map { known[$0].midX - known[$0 - 1].midX })
        if pitch < 0.005 { return known }
        var columns: [GridColumn] = [known[0]]
        for next in known.dropFirst() {
            let last = columns[columns.count - 1]
            let step = next.weekday > last.weekday ? next.weekday - last.weekday : next.weekday + 7 - last.weekday
            let gap = next.midX - last.midX
            if step > 1 && step < 7 && Int((gap / pitch).rounded()) == step {
                for k in 1..<step {
                    if let added = neighbour(of: last, by: k, midX: last.midX + gap * Double(k) / Double(step),
                                             near: near, calendar: cal) { columns.append(added) }
                }
            }
            columns.append(next)
        }
        if isTransposed { return columns }
        let below: [(midX: Double, isCell: Bool)] = lines.filter { $0.midY > headerY + 0.0001 && $0.width <= pitch }
            .map { ($0.midX, isHalfDayLabel($0.text) || (isCell($0.text) && !parseRowTotal($0.text).isTotal)) }
        /// Des cases, pas la colonne des noms : là, les totaux et les noms sont plus nombreux que les horaires.
        func hasCells(at x: Double, _ width: Double) -> Bool {
            let here = below.filter { abs($0.midX - x) <= width * 0.4 }
            let cells = here.filter { $0.isCell }.count
            return cells >= 2 && cells * 2 > here.count
        }
        while columns.count < 7 {
            let width = columns[1].midX - columns[0].midX
            let x = columns[0].midX - width
            guard width < pitch * 1.5, hasCells(at: x, width),
                  let added = neighbour(of: columns[0], by: -1, midX: x, near: near, calendar: cal) else { break }
            columns.insert(added, at: 0)
        }
        while columns.count < 7 {
            let last = columns[columns.count - 1]
            let width = last.midX - columns[columns.count - 2].midX
            let x = last.midX + width
            guard width < pitch * 1.5, hasCells(at: x, width),
                  let added = neighbour(of: last, by: 1, midX: x, near: near, calendar: cal) else { break }
            columns.append(added)
        }
        return columns
    }

    /// Colonnes tirées des dates seules, quand le nom des jours manque ou est imprimé sur une autre ligne.
    private static func dateColumns(_ clusters: [RowCluster], near: Date,
                                    calendar cal: Calendar) -> (index: Int, columns: [GridColumn])? {
        var best: (index: Int, columns: [GridColumn])? = nil
        let dates: [OCRTextLine] = clusters.flatMap { $0.lines }.filter { parseDateHeader($0.text) != nil }
        for (index, cluster) in clusters.enumerated() {
            // Une date lue un peu plus haut ou plus bas que les autres compte quand même.
            let nearby = withoutMisreadDates(dates.filter { abs($0.midY - cluster.meanY) <= $0.height },
                                             near: near, calendar: cal)
            var columns: [GridColumn] = []
            var previous: Date? = nil
            var isOrdered = true
            for line in nearby.sorted(by: { $0.midX < $1.midX }) {
                guard let header = parseDateHeader(line.text),
                      let date = resolveDay(day: header.day, month: header.month, year: nil,
                                            near: previous ?? near, calendar: cal) else { continue }
                if let p = previous {
                    let step = cal.dateComponents([.day], from: p, to: date).day ?? 0
                    if step < 1 || step > 6 { isOrdered = false }
                }
                previous = date
                columns.append(GridColumn(weekday: weekdayIndex(date, cal), dayOfMonth: header.day,
                                          month: header.month, midX: line.midX))
            }
            if !isOrdered || columns.count < 3 { continue }
            if columns.count > (best?.columns.count ?? 0) { best = (index, columns) }
        }
        return best
    }

    private static func buildGrid(_ allLines: [OCRTextLine], isTransposed: Bool, near: Date, calendar: Calendar, keepsHalfDays: Bool) -> Grid? {
        let lines = keepsHalfDays ? allLines : allLines.filter { !isHalfDayLabel($0.text) }
        if lines.isEmpty { return nil }
        var tolerance = 0.03
        if !isTransposed {
            tolerance = min(0.03, rowTolerance(median(lines.map { $0.height }), share: 0.6))
        }
        let clusters = clusterRows(lines, tolerance: tolerance)

        var bestIndex: Int? = nil
        var bestTokens: [HeaderToken] = []
        for (index, cluster) in clusters.enumerated() {
            var found: [HeaderToken] = []
            for line in cluster.lines {
                if let header = parseDayHeader(line.text) {
                    found.append(HeaderToken(line: line, header: header))
                }
            }
            if found.count > bestTokens.count {
                bestTokens = found
                bestIndex = index
            }
        }
        let dated = isTransposed ? nil : dateColumns(clusters, near: near, calendar: calendar)
        let usesDates = (dated?.columns.count ?? 0) >= max(3, bestTokens.count)
        // Deux jours suffisent (week-end) s'ils sont écrits en toutes lettres ; le tableau doit alors avoir au moins deux noms.
        let isPair: Bool = !usesDates && bestTokens.count == 2 && bestTokens.allSatisfy { $0.header.weekdays.count == 1 && tokens($0.line.text).first.map { $0.count >= 3 } == true }
        guard let headerIndex = usesDates ? dated?.index : bestIndex, usesDates || bestTokens.count >= 3 || isPair else { return nil }

        let sortedTokens = bestTokens.sorted { $0.line.midX < $1.line.midX }
        var columns: [GridColumn] = []
        var previous: Int? = nil
        var uncertain = false
        for token in sortedTokens {
            let candidates = token.header.weekdays
            var chosen = candidates[0]
            if let p = previous {
                if candidates.contains(p + 1) {
                    chosen = p + 1
                } else if candidates.count > 1 {
                    chosen = candidates.first(where: { $0 > p }) ?? candidates[0]
                }
                if chosen <= p { uncertain = true }
            }
            columns.append(GridColumn(weekday: chosen, dayOfMonth: token.header.dayOfMonth,
                                      month: token.header.month, midX: token.line.midX))
            previous = chosen
        }
        if usesDates, let found = dated {
            // Le jour écrit au-dessus de la date fait foi : s'il la contredit, l'analyse des dates le signale.
            let labels = columns
            uncertain = false
            columns = found.columns.map { column in
                let label = labels.first { abs($0.midX - column.midX) < 0.03 }
                return GridColumn(weekday: label?.weekday ?? column.weekday, dayOfMonth: column.dayOfMonth,
                                  month: column.month, midX: column.midX)
            }
        }

        if !uncertain {
            columns = completed(columns, lines: allLines, isTransposed: isTransposed, headerY: clusters[headerIndex].meanY,
                                near: near, calendar: calendar)
        }
        var gaps: [Double] = []
        for k in 1..<columns.count {
            gaps.append(columns[k].midX - columns[k - 1].midX)
        }
        let pitch = median(gaps)
        if pitch < 0.005 { return nil }
        let boundary = columns[0].midX - pitch * 0.6

        var rows: [GridRow] = []
        var stray = 0
        // Une suite de case sur deux lignes ne se rattache que si elle est tout près de la ligne nommée au-dessus.
        let mergeGap: Double = isTransposed ? 0 : 2.5 * median(lines.map { $0.height })
        let headerY = clusters[headerIndex].meanY
        for cluster in clusters where cluster.meanY > headerY + 0.0001 {
            var nameLines: [OCRTextLine] = []
            var total: Int? = nil
            var cells: [Int: [OCRTextLine]] = [:]
            for line in cluster.lines.sorted(by: { $0.midX < $1.midX }) {
                if line.midX < boundary {
                    // Axe des heures d'un agenda ("08:00", "09:00"...), pas un nom.
                    if isolatedTimes(in: line.text)?.count == 1 { continue }
                    let printed = parseRowTotal(line.text)
                    if printed.isTotal {
                        total = printed.minutes ?? total
                        continue
                    }
                    // Une case collée au nom n'en fait pas partie.
                    if isCell(line.text) || isDuration(line.text) {
                        stray += 1
                        continue
                    }
                    nameLines.append(line)
                    continue
                }
                if usesDates && parseDateHeader(line.text) != nil { continue }
                // Pied de page ou légende : bien plus large qu'une colonne et sans horaire.
                if !isTransposed && line.width > pitch * 1.5 && parseRanges(in: line.text).isEmpty { continue }
                var nearest = 0
                var nearestDistance = Double.infinity
                for (k, column) in columns.enumerated() {
                    let d = abs(line.midX - column.midX)
                    if d < nearestDistance {
                        nearestDistance = d
                        nearest = k
                    }
                }
                if nearestDistance <= pitch * 0.6 {
                    var existing: [OCRTextLine] = cells[nearest] ?? []
                    existing.append(line)
                    cells[nearest] = existing
                } else {
                    stray += 1
                }
            }
            if nameLines.isEmpty {
                // Suite d'une case sur deux lignes : rattachée à la ligne nommée juste au-dessus.
                if var lastRow = rows.last, cluster.meanY - lastRow.lastY <= mergeGap {
                    lastRow.lastY = cluster.meanY
                    lastRow.totalMinutes = lastRow.totalMinutes ?? total
                    lastRow.lines.append(contentsOf: cluster.lines)
                    for (k, extra) in cells {
                        var existing: [OCRTextLine] = lastRow.cells[k] ?? []
                        existing.append(contentsOf: extra)
                        lastRow.cells[k] = existing
                    }
                    rows[rows.count - 1] = lastRow
                } else {
                    stray += cells.values.reduce(0) { $0 + $1.count }
                }
                continue
            }
            // Prénom au-dessus du nom : l'ordre est vertical, même si le cadrage les met sur la même ligne.
            let isStacked = nameLines.count > 1 && !isTransposed && nameLines.allSatisfy { a in
                nameLines.allSatisfy { b in abs(a.midX - b.midX) < (a.width + b.width) / 2 }
            }
            if isStacked { nameLines.sort { $0.midY < $1.midY } }
            let name = nameLines.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            if name.contains("=") { continue }
            // Une deuxième ligne de case ("(4h00)", "Paternité") accompagne parfois le nom de famille.
            let isDetail = !cells.isEmpty && cells.values.allSatisfy { group in
                group.allSatisfy { parseCell($0.text) == .unreadable || parseCell($0.text) == .rest(.leave) }
            }
            if !isTransposed, var previous = rows.last, cells.isEmpty != previous.cells.isEmpty || isDetail,
               cluster.meanY - previous.lastY <= tolerance * 2.5 {
                // Le prénom et le nom peuvent être imprimés sur deux lignes dans la même case.
                previous.name += " " + name
                previous.lastY = cluster.meanY
                previous.lines.append(contentsOf: cluster.lines)
                previous.totalMinutes = previous.totalMinutes ?? total
                for (k, extra) in cells {
                    previous.cells[k] = (previous.cells[k] ?? []) + extra
                }
                rows[rows.count - 1] = previous
            } else {
                rows.append(GridRow(name: name, cells: cells, lastY: cluster.meanY,
                                    lines: cluster.lines, totalMinutes: total))
            }
        }
        if isPair && (rows.count < 2 || rows.contains { $0.name.isEmpty || !parseRanges(in: $0.name).isEmpty }) { return nil }
        if rows.isEmpty && !isTransposed {
            // Semaine d'une seule personne : des colonnes de jours, aucun nom à gauche.
            var own = GridRow(name: "", cells: [:], lastY: headerY, lines: [], totalMinutes: nil)
            for cluster in clusters where cluster.meanY > headerY + 0.0001 {
                for line in cluster.lines where line.midX >= boundary && line.width <= pitch * 1.5 {
                    let content = parseCell(line.text)
                    if content == .empty || (content == .unreadable && isolatedTimes(in: line.text) == nil) { continue }
                    guard let nearest = columns.indices.min(by: {
                        abs(columns[$0].midX - line.midX) < abs(columns[$1].midX - line.midX)
                    }), abs(columns[nearest].midX - line.midX) <= pitch * 0.6 else { continue }
                    own.cells[nearest, default: []].append(line)
                    own.lines.append(line)
                }
            }
            if own.cells.isEmpty { return nil }
            rows = [own]
            stray = 0
        }
        if rows.isEmpty { return nil }
        return Grid(columns: columns, rows: rows, pitch: pitch, layoutUncertain: uncertain, strayCount: stray, isTransposed: isTransposed)
    }

    static func numberedWeek(in text: String, calendar: Calendar) -> Date? {
        let pattern = #"\bsemaine\s+(\d{1,2})\s*/\s*(\d{4})\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              let weekRange = Range(match.range(at: 1), in: text),
              let yearRange = Range(match.range(at: 2), in: text),
              let week = Int(text[weekRange]), (1...53).contains(week),
              let year = Int(text[yearRange]) else { return nil }
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        var components = DateComponents()
        components.yearForWeekOfYear = year
        components.weekOfYear = week
        components.weekday = 2
        guard let monday = iso.date(from: components),
              iso.component(.weekOfYear, from: monday) == week,
              iso.component(.yearForWeekOfYear, from: monday) == year else { return nil }
        return monday
    }

    private static func hoursText(_ minutes: Int) -> String {
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest < 10 ? "0" : "")\(rest)"
    }

    private static func straighten(_ clean: [OCRTextLine]) -> (lines: [OCRTextLine], rows: Pencil?, columns: Pencil?) {
        // Feuille penchée ou en perspective : lignes remises à plat, puis colonnes remises droites.
        let rowPencil: Pencil? = fitPencil(clean.map { PencilPoint(along: $0.midX, across: $0.midY, reach: 0.6 * $0.height) },
                                           minGap: 0.02, maxGap: 0.25, threshold: 0.004)
        var level: [OCRTextLine] = clean
        if let pencil = rowPencil {
            level = level.map { moved($0, midX: $0.midX, midY: pencil.level(across: $0.midY, along: $0.midX)) }
        }
        let columnPencil: Pencil? = fitPencil(level.map { PencilPoint(along: $0.midY, across: $0.midX, reach: 0.35 * $0.width) },
                                              minGap: 0.02, maxGap: 0.15, threshold: 0.02)
        if let pencil = columnPencil {
            level = level.map { moved($0, midX: pencil.level(across: $0.midX, along: $0.midY), midY: $0.midY) }
        }
        return (level, rowPencil, columnPencil)
    }

    /// Page remise à plat, pour les lecteurs qui ont besoin de toute la page.
    static func straightened(_ lines: [OCRTextLine]) -> [OCRTextLine] {
        return straighten(lines).lines
    }

    /// Deux cases par jour, matin et après-midi, même quand ces libellés n'ont pas été lus.
    private static func hasHalfDayColumns(_ grid: Grid) -> Bool {
        var total = 0
        var halved = 0
        for row in grid.rows {
            for (k, lines) in row.cells where lines.contains(where: { isCell($0.text) }) {
                total += 1
                let left = lines.filter { $0.midX < grid.columns[k].midX - grid.pitch * 0.12 }
                let right = lines.filter { $0.midX > grid.columns[k].midX + grid.pitch * 0.12 }
                if left.contains(where: { isCell($0.text) }) && right.contains(where: { isCell($0.text) }) { halved += 1 }
            }
        }
        return total >= 4 && halved * 10 >= total * 7
    }

    // MARK: - Analyse

    static func parse(lines: [OCRTextLine], options: ScheduleParseOptions) -> ScheduleParseResult {
        let clean = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if clean.isEmpty { return ScheduleParseResult.failed(.noText) }

        let cal = options.calendar
        let refDay = cal.startOfDay(for: options.referenceDate)
        let straight = straighten(clean)
        let level: [OCRTextLine] = straight.lines
        let rowPencil: Pencil? = straight.rows
        let columnPencil: Pencil? = straight.columns
        // « Matin » écrit dans une case est un code quand la légende, ou toi, en donne les heures, ou quand la page n'a aucune heure.
        let halfDays: Set<String> = Set(clean.filter { isHalfDayLabel($0.text) }.compactMap { ShiftCodes.key($0.text) })
        let keepsHalfDays: Bool = !halfDays.isEmpty && (halfDays.contains { options.legend[$0] != nil || options.codes[$0] != nil }
            || clean.allSatisfy { parseRanges(in: $0.text).isEmpty })
        let normalGrid = buildGrid(level, isTransposed: false, near: refDay, calendar: cal, keepsHalfDays: keepsHalfDays)
        let flippedGrid = buildGrid(clean.map { transposed($0) }, isTransposed: true, near: refDay, calendar: cal, keepsHalfDays: keepsHalfDays)
        var chosenGrid: Grid? = normalGrid
        if let n = normalGrid, let f = flippedGrid {
            chosenGrid = f.columns.count > n.columns.count ? f : n
        } else if normalGrid == nil {
            chosenGrid = flippedGrid
        }
        guard var grid = chosenGrid else { return ScheduleParseResult.failed(.noHeader) }
        // « M1 | 6h-14h » sous le tableau explique un code, ce n'est pas une personne.
        let legend: [String: [ShiftTimeRange]] = options.legend
        if !legend.isEmpty {
            grid.rows.removeAll { $0.cells.isEmpty && ["legende", "codes", "horaires"].contains(fold($0.name).trimmingCharacters(in: CharacterSet(charactersIn: " :"))) }
            let used: Set<String> = Set(grid.rows.flatMap { $0.cells.values.flatMap { $0 } }.compactMap { ShiftCodes.key($0.text) })
            grid.rows.removeAll { (row: GridRow) -> Bool in ShiftCodes.key(row.name).map { legend[$0] != nil && used.contains($0) } ?? false }
        }

        var result = ScheduleParseResult()
        result.rowNames = grid.rows.map { $0.name }
        let ocrValues = clean.map { $0.confidence }
        result.averageConfidence = ocrValues.reduce(0.0, +) / Double(ocrValues.count)

        // Nom
        let variants: [String] = options.names.filter { !normalizeName($0).isEmpty }
        var candidates: [ScheduleNameCandidate] = []
        for (index, row) in grid.rows.enumerated() {
            let score = nameScore(rowName: row.name, variants: variants)
            if score >= 0.5 {
                candidates.append(ScheduleNameCandidate(rowIndex: index, name: row.name, score: score))
            }
        }
        candidates.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.rowIndex < b.rowIndex
        }
        result.candidates = candidates

        var chosen: Int? = nil
        var fuzzyName = false
        if let forced = options.forcedRowIndex, forced >= 0, forced < grid.rows.count {
            chosen = forced
        } else if grid.rows.count == 1 && grid.rows[0].name.isEmpty {
            chosen = 0
        } else if candidates.count == 1 {
            chosen = candidates[0].rowIndex
            fuzzyName = candidates[0].score < 0.8
        } else if candidates.count >= 2 {
            result.needsLineChoice = true
            if candidates[0].score - candidates[1].score >= 0.2 {
                chosen = candidates[0].rowIndex
                fuzzyName = candidates[0].score < 0.8
            }
        }
        result.chosenRowIndex = chosen

        // Dates
        var title: ScheduleWeekTitle? = nil
        for line in clean.sorted(by: { $0.midY < $1.midY }) {
            if let t = parseWeekTitle(line.text) {
                title = t
                break
            }
        }
        var titleStart: Date? = nil
        if let t = title {
            titleStart = resolveDay(day: t.day, month: t.startMonth, year: t.year, near: refDay, calendar: cal)
        }
        let weekFromNumber = clean.lazy.compactMap { numberedWeek(in: $0.text, calendar: cal) }.first
        var headerStart: Date? = nil
        if let first = grid.columns.first, let day = first.dayOfMonth, let month = first.month {
            headerStart = resolveDay(day: day, month: month, year: nil, near: refDay, calendar: cal)
        }
        let anchor = titleStart ?? weekFromNumber ?? headerStart ?? refDay
        if clean.contains(where: { tokens($0.text).joined(separator: " ") == "non publiee" }) {
            result.warnings.append("La photo indique « Non publiée ». Vérifie que les horaires sont définitifs.")
        }
        let daysToNextMonday = 7 - weekdayIndex(refDay, cal)
        let nextMonday = cal.date(byAdding: .day, value: daysToNextMonday + 7 * options.guessedWeekOffset, to: refDay) ?? refDay
        var columnDates: [Date] = []
        var guessed = false
        var headerMismatch = false
        for column in grid.columns {
            var found: Date? = nil
            if let d = column.dayOfMonth {
                found = searchDate(day: d, month: column.month, weekday: column.weekday, anchor: anchor, calendar: cal)
                if found == nil { headerMismatch = true }
            }
            if found == nil, let start = titleStart ?? weekFromNumber {
                found = firstDate(onOrAfter: start, weekday: column.weekday, calendar: cal)
            }
            if found == nil {
                guessed = true
                let d = cal.date(byAdding: .day, value: column.weekday, to: nextMonday) ?? nextMonday
                found = cal.startOfDay(for: d)
            }
            columnDates.append(found ?? refDay)
        }
        result.datesGuessed = guessed
        if let firstColumn = grid.columns.first, let firstColumnDate = columnDates.first {
            result.weekStart = cal.date(byAdding: .day, value: -firstColumn.weekday, to: firstColumnDate)
        }
        // Semaine choisie à la main avec les flèches : plus rien à signaler.
        if guessed && options.guessedWeekOffset == 0 {
            result.warnings.append("Je n'ai pas trouvé les dates sur la photo, j'ai pris la semaine du prochain lundi.")
        }
        if headerMismatch {
            result.warnings.append("Un numéro de jour de l'en-tête ne colle pas avec son jour de la semaine.")
        }
        // Un mois entier repasse par lundi : des dates qui se suivent n'ont rien d'inhabituel.
        let isChronological: Bool = !guessed && zip(columnDates, columnDates.dropFirst()).allSatisfy { $0.0 < $0.1 }
        if grid.layoutUncertain && !isChronological {
            result.warnings.append("Les jours de l'en-tête sont dans un ordre inhabituel.")
        }
        if grid.strayCount > 0 {
            result.warnings.append(strayTextWarning)
        }

        guard let rowIndex = chosen else {
            if candidates.isEmpty { result.failure = .nameNotFound }
            return result
        }
        let row = grid.rows[rowIndex]
        if !row.lines.isEmpty {
            // Retour aux positions de la photo d'origine.
            let shown: [OCRTextLine] = grid.isTransposed ? row.lines : row.lines.map { line in
                let x = columnPencil?.restore(across: line.midX, along: line.midY) ?? line.midX
                let y = rowPencil?.restore(across: line.midY, along: x) ?? line.midY
                return moved(line, midX: x, midY: y)
            }
            let minX = shown.map { $0.minX }.min() ?? 0
            let maxX = shown.map { $0.minX + $0.width }.max() ?? 1
            let minY = shown.map { $0.minY }.min() ?? 0
            let maxY = shown.map { $0.minY + $0.height }.max() ?? 1
            let pad = 0.008
            let x0 = max(0.0, minX - pad)
            let y0 = max(0.0, minY - pad)
            let w = min(1.0, maxX + pad) - x0
            let h = min(1.0, maxY + pad) - y0
            if grid.isTransposed {
                result.highlight = NormalizedRect(x: y0, y: x0, width: h, height: w)
            } else {
                result.highlight = NormalizedRect(x: x0, y: y0, width: w, height: h)
            }
        }

        let splitDayColumns = !grid.isTransposed && (hasHalfDayColumns(grid)
            || clean.lazy.filter { tokens($0.text).joined(separator: " ") == "matin" }.prefix(2).count == 2
            && clean.contains { tokens($0.text).joined(separator: " ") == "apres midi" })
        let codes: [String: [ShiftTimeRange]] = options.codes.merging(legend) { (_, printed) in printed }
        // « École (4h00) » : ces heures comptent dans le total de la feuille. Nil : un jour d'école sans durée lisible.
        var schoolMinutes: Int? = 0
        for (k, column) in grid.columns.enumerated() {
            let day = columnDates[k]
            let cellLines: [OCRTextLine] = (row.cells[k] ?? []).sorted { a, b in
                if abs(a.midY - b.midY) > 0.0001 { return a.midY < b.midY }
                return a.midX < b.midX
            }
            var groups = [cellLines]
            if splitDayColumns && parseCell(cellLines.map(\.text).joined(separator: " ")) == .unreadable {
                let morning = cellLines.filter { $0.midX < column.midX - grid.pitch * 0.08 }
                let afternoon = cellLines.filter { $0.midX > column.midX + grid.pitch * 0.08 }
                if !morning.isEmpty && !afternoon.isEmpty && morning.count + afternoon.count == cellLines.count {
                    groups = [morning, afternoon]
                }
            }
            let shiftsBefore = result.shifts.count
            let unreadableBefore = result.unreadable.count
            for group in groups {
                let text = group.map { $0.text }.joined(separator: " ")
                var content = parseCell(text)
                if content == .unreadable, let ranges = ShiftCodes.key(text).flatMap({ codes[$0] }) { content = .shifts(ranges) }
                let ocrConfidence = group.map { $0.confidence }.min() ?? 1.0
                var maxOffset = 0.0
                for line in group {
                    maxOffset = max(maxOffset, abs(line.midX - column.midX) / grid.pitch)
                }
                switch content {
                case .empty:
                    result.emptyCellCount += 1
                case .rest(let kind):
                    if kind == .school {
                        let words: Int = group.filter { parseCell($0.text) == .rest(.school) }.count
                        let printed: [Int] = group.compactMap { printedDuration($0.text) }
                        schoolMinutes = printed.count == words ? schoolMinutes.map { $0 + printed.reduce(0, +) } : nil
                    }
                    if !result.restDays.contains(where: { $0.day == day }) {
                        result.restDays.append(ParsedRestDay(day: day, kind: kind))
                    }
                case .unreadable:
                    result.unreadable.append(UnreadableCell(day: day, rawText: text))
                case .shifts(let ranges):
                    for range in ranges {
                        var confidence = ocrConfidence
                        var reasons: [String] = []
                        if guessed {
                            confidence = min(confidence, 0.5)
                            reasons.append("Les dates ne sont pas sur la photo, vérifie le jour.")
                        }
                        if grid.layoutUncertain {
                            confidence = min(confidence, 0.5)
                            reasons.append("Les colonnes de la photo sont dans un ordre bizarre.")
                        }
                        if range.durationMinutes > 720 {
                            confidence *= 0.6
                            reasons.append("Plus de 12 h d'affilée, regarde la photo avant de garder.")
                        }
                        if range.durationMinutes < 60 {
                            confidence *= 0.6
                            reasons.append("Moins d'une heure, regarde la photo avant de garder.")
                        }
                        if range.crossesMidnight {
                            // 0,8 (et non 0,85) : à 0,85 pile le créneau passait en confiance haute alors qu'on demande de vérifier.
                            confidence *= 0.8
                            reasons.append("La fin tombe le lendemain, vérifie.")
                        }
                        if fuzzyName {
                            confidence *= 0.65
                            reasons.append("Le nom de la ligne est écrit un peu différemment du tien.")
                        }
                        // Matin et après-midi sont chacun à un quart de colonne du centre du jour.
                        if maxOffset > (splitDayColumns ? 0.45 : 0.35) {
                            confidence *= 0.85
                            reasons.append("Le texte est entre deux colonnes.")
                        }
                        if ocrConfidence < 0.8 {
                            reasons.append(blurredReason)
                        }
                        result.shifts.append(ParsedShift(day: day,
                                                         startMinutes: range.startMinutes,
                                                         endMinutes: range.endMinutes,
                                                         confidence: min(1.0, max(0.0, confidence)),
                                                         reason: reasons.first,
                                                         rawText: text,
                                                         crossesMidnight: range.crossesMidnight))
                    }
                }
            }
            if result.shifts.count > shiftsBefore || result.unreadable.count > unreadableBefore {
                result.restDays.removeAll { $0.day == day }
            }
        }
        if let total = row.totalMinutes, let school = schoolMinutes, !result.restDays.contains(where: { $0.kind == .leave }) {
            let read: Int = result.shifts.map { $0.endMinutes - $0.startMinutes }.reduce(0, +) + school
            result.matchesTotal = read == total
            if read == total && total > 0 {
                // Le total imprimé confirme ces heures : une image floue ne les rend plus douteuses.
                result.shifts = result.shifts.map { (shift: ParsedShift) -> ParsedShift in
                    guard shift.reason == nil || shift.reason == blurredReason else { return shift }
                    return ParsedShift(day: shift.day, startMinutes: shift.startMinutes, endMinutes: shift.endMinutes,
                                       confidence: max(shift.confidence, 0.9), reason: nil, rawText: shift.rawText, crossesMidnight: shift.crossesMidnight)
                }
            }
            if read != total {
                result.warnings.append("La feuille indique \(hoursText(total)), j'ai lu \(hoursText(read)).")
                // Le compte ne tombe pas juste : aucun créneau de la ligne n'est donné pour sûr.
                result.shifts = result.shifts.map { (shift: ParsedShift) -> ParsedShift in
                    return ParsedShift(day: shift.day, startMinutes: shift.startMinutes, endMinutes: shift.endMinutes,
                                       confidence: min(shift.confidence, ScheduleConfidence.midThreshold + 0.1),
                                       reason: shift.reason ?? "Le total de la feuille ne correspond pas.",
                                       rawText: shift.rawText, crossesMidnight: shift.crossesMidnight)
                }
            }
        }
        result.shifts.sort { a, b in
            if a.day != b.day { return a.day < b.day }
            return a.startMinutes < b.startMinutes
        }
        return result
    }
}
