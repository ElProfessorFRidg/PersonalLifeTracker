import Foundation

/// Un jour férié (jour calculé, début de journée dans le calendrier donné).
struct PublicHoliday: Equatable, Identifiable {
    let day: Date
    let name: String
    var id: String { return "\(name)-\(day.timeIntervalSince1970)" }
}

/// Zone scolaire française (A, B ou C). Les vacances d'été, Toussaint et Noël sont communes aux trois.
enum SchoolZone: String, CaseIterable, Codable {
    case a = "A"
    case b = "B"
    case c = "C"

    var title: String { return "Zone \(rawValue)" }
}

/// Une plage de vacances ou de pause. Les jours sont écrits "yyyy-MM-dd" (premier et dernier jour sans cours, inclus).
/// `zone` vaut "A", "B", "C" ou "all" (toutes les zones). `isCustom` : saisie par l'utilisateur.
struct SchoolBreak: Equatable, Codable, Identifiable {
    var id: String
    var name: String
    var zone: String
    var startDay: String
    var endDay: String
    var note: String
    var isCustom: Bool

    init(id: String, name: String, zone: String, startDay: String, endDay: String, note: String = "", isCustom: Bool = false) {
        self.id = id
        self.name = name
        self.zone = zone
        self.startDay = startDay
        self.endDay = endDay
        self.note = note
        self.isCustom = isCustom
    }

    /// `note` et `isCustom` peuvent manquer dans le fichier JSON.
    init(from decoder: Decoder) throws {
        let c: KeyedDecodingContainer<CodingKeys> = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        zone = try c.decode(String.self, forKey: .zone)
        startDay = try c.decode(String.self, forKey: .startDay)
        endDay = try c.decode(String.self, forKey: .endDay)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, zone, startDay, endDay, note, isCustom
    }
}

/// Une plage de vacances avec ses jours déjà lus.
struct BreakSpan: Equatable {
    let item: SchoolBreak
    let start: Date
    let end: Date
}

/// Contenu du fichier school_calendar.json.
struct SchoolCalendarData: Equatable, Codable {
    var source: String
    var verificationNote: String
    var breaks: [SchoolBreak]
}

/// Règles pures du calendrier scolaire (section 30) : jours fériés calculés, vacances en données.
enum SchoolCalendarRules {

    // MARK: Jours fériés

    /// Dimanche de Pâques, début de journée dans `calendar`. Le calcul est celui de `FrenchHolidays`.
    static func easterSunday(year: Int, calendar: Calendar) -> Date {
        let e = FrenchHolidays.easter(year: year)
        return makeDay(year: year, month: e.month, day: e.day, calendar: calendar)
    }

    /// Les jours fériés légaux de l'année, triés par date : 8 fixes (1 janvier, 1 mai, 8 mai, 14 juillet, 15 août,
    /// 1 novembre, 11 novembre, 25 décembre) et 3 liés à Pâques (lundi de Pâques +1 jour, Ascension +39 jours,
    /// lundi de Pentecôte +50 jours). Le dimanche de Pâques n'est pas dans la liste légale. Source : Code du travail, article L3133-1.
    static func publicHolidays(year: Int, calendar: Calendar) -> [PublicHoliday] {
        let key: String = "\(year) \(calendar.identifier) \(calendar.timeZone.identifier)"
        holidayLock.lock()
        let known: [PublicHoliday]? = holidayCache[key]
        holidayLock.unlock()
        if let known = known { return known }
        let made: [PublicHoliday] = makeHolidays(year: year, calendar: calendar)
        holidayLock.lock()
        holidayCache[key] = made
        holidayLock.unlock()
        return made
    }

    /// Demandé pour chaque jour de chaque écran : la liste d'une année ne se fabrique qu'une fois.
    private static let holidayLock: NSLock = NSLock()
    private static var holidayCache: [String: [PublicHoliday]] = [:]

    private static func makeHolidays(year: Int, calendar: Calendar) -> [PublicHoliday] {
        var result: [PublicHoliday] = []
        let fixed: [(Int, Int, String)] = [
            (1, 1, "Jour de l'an"),
            (5, 1, "Fête du Travail"),
            (5, 8, "Victoire 1945"),
            (7, 14, "Fête nationale"),
            (8, 15, "Assomption"),
            (11, 1, "Toussaint"),
            (11, 11, "Armistice 1918"),
            (12, 25, "Noël")
        ]
        for item in fixed {
            result.append(PublicHoliday(day: makeDay(year: year, month: item.0, day: item.1, calendar: calendar), name: item.2))
        }
        let easter: Date = easterSunday(year: year, calendar: calendar)
        let moving: [(Int, String)] = [
            (1, "Lundi de Pâques"),
            (39, "Ascension"),
            (50, "Lundi de Pentecôte")
        ]
        for item in moving {
            if let d = calendar.date(byAdding: .day, value: item.0, to: easter) {
                result.append(PublicHoliday(day: calendar.startOfDay(for: d), name: item.1))
            }
        }
        result.sort { (x: PublicHoliday, y: PublicHoliday) -> Bool in return x.day < y.day }
        return result
    }

    /// Le jour férié de ce jour, s'il y en a un.
    static func holiday(on day: Date, calendar: Calendar) -> PublicHoliday? {
        let year: Int = calendar.component(.year, from: day)
        let start: Date = calendar.startOfDay(for: day)
        for h in publicHolidays(year: year, calendar: calendar) where h.day == start {
            return h
        }
        return nil
    }

    static func isPublicHoliday(_ day: Date, calendar: Calendar) -> Bool {
        return holiday(on: day, calendar: calendar) != nil
    }

    /// Les `count` prochains jours fériés à partir de `day` inclus (cherche sur l'année en cours et la suivante).
    static func upcomingHolidays(from day: Date, count: Int, calendar: Calendar) -> [PublicHoliday] {
        let start: Date = calendar.startOfDay(for: day)
        let year: Int = calendar.component(.year, from: start)
        var all: [PublicHoliday] = publicHolidays(year: year, calendar: calendar)
        all.append(contentsOf: publicHolidays(year: year + 1, calendar: calendar))
        var result: [PublicHoliday] = []
        for h in all where h.day >= start {
            if result.count >= count { break }
            result.append(h)
        }
        return result
    }

    // MARK: Jours en texte

    /// "2026-10-17" donne le début de ce jour. Nil si le texte n'est pas une date valide.
    static func parseDay(_ text: String, calendar: Calendar) -> Date? {
        let parts: [String] = text.split(separator: "-").map { String($0) }
        if parts.count != 3 { return nil }
        guard let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        if m < 1 || m > 12 || d < 1 || d > 31 { return nil }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        guard let date = calendar.date(from: comps) else { return nil }
        // Refuse "2026-02-31" : le calendrier le décale au mois suivant.
        let back: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        if back.year != y || back.month != m || back.day != d { return nil }
        return calendar.startOfDay(for: date)
    }

    /// Le jour de `date` au format "yyyy-MM-dd".
    static func dayText(_ date: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let y: Int = c.year ?? 0
        let m: Int = c.month ?? 0
        let d: Int = c.day ?? 0
        return "\(y)-\(m < 10 ? "0" : "")\(m)-\(d < 10 ? "0" : "")\(d)"
    }

    private static func makeDay(year: Int, month: Int, day: Int, calendar: Calendar) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        let date: Date = calendar.date(from: comps) ?? Date(timeIntervalSince1970: 0)
        return calendar.startOfDay(for: date)
    }

    // MARK: Vacances

    /// Vrai si la plage concerne cette zone. `zone` nil (zone inconnue) : seules les plages "all" comptent.
    static func applies(_ item: SchoolBreak, zone: SchoolZone?) -> Bool {
        if item.zone == "all" { return true }
        guard let zone = zone else { return false }
        return item.zone == zone.rawValue
    }

    /// Plages valides (jours lisibles, fin non avant début) pour la zone, triées par début.
    static func breaks(_ all: [SchoolBreak], zone: SchoolZone?, calendar: Calendar) -> [BreakSpan] {
        var result: [BreakSpan] = []
        for b in all where applies(b, zone: zone) {
            guard let s = parseDay(b.startDay, calendar: calendar), let e = parseDay(b.endDay, calendar: calendar) else { continue }
            if e < s { continue }
            result.append(BreakSpan(item: b, start: s, end: e))
        }
        result.sort { (x: BreakSpan, y: BreakSpan) -> Bool in return x.start < y.start }
        return result
    }

    /// La plage qui couvre ce jour (bornes incluses), si elle existe.
    static func breakCovering(_ day: Date, in all: [SchoolBreak], zone: SchoolZone?, calendar: Calendar) -> SchoolBreak? {
        let d: Date = calendar.startOfDay(for: day)
        for entry in breaks(all, zone: zone, calendar: calendar) where d >= entry.start && d <= entry.end {
            return entry.item
        }
        return nil
    }

    static func isSchoolBreak(_ day: Date, in all: [SchoolBreak], zone: SchoolZone?, calendar: Calendar) -> Bool {
        return breakCovering(day, in: all, zone: zone, calendar: calendar) != nil
    }

    /// La même réponse que `isSchoolBreak` pour beaucoup de jours : les plages ne sont lues qu'une fois.
    static func breakTest(in all: [SchoolBreak], zone: SchoolZone?, calendar: Calendar) -> (Date) -> Bool {
        let spans: [BreakSpan] = breaks(all, zone: zone, calendar: calendar)
        return { (day: Date) -> Bool in
            let d: Date = calendar.startOfDay(for: day)
            return spans.contains { d >= $0.start && d <= $0.end }
        }
    }

    /// La prochaine plage (ou celle en cours) dont la fin n'est pas passée.
    static func nextBreak(from day: Date, in all: [SchoolBreak], zone: SchoolZone?, calendar: Calendar) -> SchoolBreak? {
        let d: Date = calendar.startOfDay(for: day)
        for entry in breaks(all, zone: zone, calendar: calendar) where entry.end >= d {
            return entry.item
        }
        return nil
    }

    /// « Les vacances de février ? » : celles-là, pas les prochaines. Nil quand ta zone manque pour les dater.
    static func asked(_ words: [String], from day: Date, in all: [SchoolBreak], zone: SchoolZone?, calendar: Calendar) -> SchoolBreak? {
        let names: [(said: Set<String>, stem: String)] = [(["toussaint", "octobre"], "toussaint"), (["noel", "decembre"], "noel"), (["hiver", "fevrier", "ski"], "hiver"),
                                                          (["printemps", "paques", "avril"], "printemps"), (["ete", "juillet", "aout", "septembre"], "d'ete")]
        guard let wanted = names.first(where: { !$0.said.isDisjoint(with: words) })?.stem else { return nextBreak(from: day, in: all, zone: zone, calendar: calendar) }
        return nextBreak(from: day, in: all.filter { DonneesText.fold($0.name).contains(wanted) }, zone: zone, calendar: calendar)
    }

    /// Plages qui touchent l'année civile donnée.
    static func breaks(inYear year: Int, in all: [SchoolBreak], zone: SchoolZone?, calendar: Calendar) -> [SchoolBreak] {
        var result: [SchoolBreak] = []
        for entry in breaks(all, zone: zone, calendar: calendar) {
            let ys: Int = calendar.component(.year, from: entry.start)
            let ye: Int = calendar.component(.year, from: entry.end)
            if ys == year || ye == year { result.append(entry.item) }
        }
        return result
    }

    /// Nombre de jours entre deux débuts de jour (négatif si `to` est avant `from`).
    static func daysBetween(_ from: Date, _ to: Date, calendar: Calendar) -> Int {
        let a: Date = calendar.startOfDay(for: from)
        let b: Date = calendar.startOfDay(for: to)
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    // MARK: Saisie d'une pause

    enum BreakValidation: Equatable {
        case valid
        case emptyName
        case endBeforeStart
    }

    static func validate(name: String, start: Date, end: Date, calendar: Calendar) -> BreakValidation {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .emptyName }
        if calendar.startOfDay(for: end) < calendar.startOfDay(for: start) { return .endBeforeStart }
        return .valid
    }

    /// Texte "du 17 octobre au 1 novembre" (jours sans cours).
    static func rangeText(start: Date, end: Date, calendar: Calendar) -> String {
        let f: DateFormatter = Formatting.formatter("d MMMM", calendar: calendar)
        if calendar.isDate(start, inSameDayAs: end) { return "le \(f.string(from: start))" }
        return "du \(f.string(from: start)) au \(f.string(from: end))"
    }
}
