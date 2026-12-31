import Foundation

struct EchImported: Equatable, Identifiable {
    var id: String { return "\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)" }
    let start: Date
    let end: Date
    let title: String
}

/// Créneaux lus dans un fichier de calendrier ou un CSV.
enum EchICSReader {
    struct Result: Equatable {
        var events: [EchImported] = []
        var skipped: Int = 0
        /// Noms d'un fichier de toute l'équipe, tant qu'aucun n'est le tien.
        var people: [String] = []
        /// Seules tes lignes ont été gardées.
        var isMine: Bool = false
    }

    static func read(_ text: String, calendar: Calendar, now: Date = Date()) -> Result {
        let found: ICSReader.Result = ICSReader.read(text, calendar: calendar, now: now)
        let valid: [ICSItem] = found.items.filter { PlanningRules.validate(start: $0.start, end: $0.end) == .valid && !isOff($0.title) }
        return Result(events: valid.map { EchImported(start: $0.start, end: $0.end, title: $0.title) },
                      skipped: found.skipped + found.items.count - valid.count)
    }

    /// « Indisponible », « Repos », « Congé payé » : posés au calendrier avec des heures, mais pas du taf.
    static func isOff(_ title: String) -> Bool {
        guard let first = DonneesText.words(title).first else { return false }
        return ["indisponible", "indisponibilite", "indispo", "repos", "conge", "conges", "absence", "absent", "absente", "off", "rtt", "cp", "vacances", "maladie"].contains(first)
    }
}

/// Des séances courtes, surtout du lundi au vendredi : un emploi du temps. Sinon du taf. Toujours modifiable à l'écran.
enum EchImportGuess {
    static func activity(_ events: [EchImported], calendar: Calendar = Calendar.current) -> ActivityType {
        if events.count < 4 { return .work }
        let lengths: [TimeInterval] = events.map { $0.end.timeIntervalSince($0.start) }.sorted()
        let weekend: Int = events.filter { calendar.isDateInWeekend($0.start) }.count
        return lengths[lengths.count / 2] <= 2.5 * 3600 && weekend * 5 < events.count ? .education : .work
    }
}

/// CSV d'un tableur : la date et les deux heures sont cherchées dans la ligne, quel que soit l'ordre des autres colonnes.
/// « 17/11/2026 ; 9h ; 17h », « Tom ; mar. 17/11 ; 09:00-12:00 ; 14:00-18:00 ; caisse ».
enum EchCSVReader {
    static func read(_ text: String, calendar: Calendar, now: Date = Date(), names: [String] = []) -> EchICSReader.Result {
        var result: EchICSReader.Result = EchICSReader.Result()
        var owners: [Bool] = []
        var people: [String] = []
        var nameColumns: [Int] = []
        var ignored: Set<Int> = []
        // « 7,5 » reste entier dans un fichier à points-virgules.
        let separator: Character = [";", "\t"].first { text.contains($0) } ?? ","
        for line in PlanningMessageParser.halfDays(text).split(whereSeparator: \.isNewline) {
            var fields: [String] = split(line, separator)
            if people.isEmpty, nameColumns.isEmpty, ignored.isEmpty, let titles = titles(fields) {
                nameColumns = titles.names
                ignored = titles.ignored
                if titles.isWhole { continue }
            }
            for index in fields.indices where ignored.contains(index) { fields[index] = "" }
            // « 28/12/2026 09:00 » dans une seule case : le jour, puis l'heure.
            let parts: [String] = fields.flatMap { (field: String) -> [String] in
                return DonneesText.matches("^(\\d{1,4}[-/.]\\d{1,2}[-/.]\\d{1,4})[ T]+(\\d{1,2}[:h].*)$", in: field).first.map { [$0[1], $0[2]] } ?? [field]
            }
            guard let index = parts.firstIndex(where: { parseDay($0, calendar: calendar, now: now) != nil }),
                  let day = parseDay(parts[index], calendar: calendar, now: now) else {
                result.skipped += 1
                continue
            }
            var others: [String] = parts.enumerated().filter { $0.offset != index && !$0.element.isEmpty && parseDay($0.element, calendar: calendar, now: now) == nil }
                .map { $0.element }
            let ranges: [ShiftTimeRange] = hours(&others)
            // Deux plages qui se chevauchent le même jour : celles de plusieurs personnes.
            let ordered: [ShiftTimeRange] = ranges.sorted { $0.startMinutes < $1.startMinutes }
            if ranges.isEmpty || zip(ordered, ordered.dropFirst()).contains(where: { $0.1.startMinutes < $0.0.endMinutes }) {
                result.skipped += 1
                continue
            }
            let who: String = nameColumns.compactMap { fields.indices.contains($0) && !fields[$0].isEmpty ? fields[$0] : nil }.joined(separator: " ")
            let isMine: Bool = others.contains { ScheduleTextParser.nameScore(rowName: $0, variants: names) >= 0.8 }
            let label: String = others.first { (other: String) -> Bool in
                other.contains(where: { $0.isLetter }) && !DonneesText.weekdays.contains(DonneesText.fold(other)) && !["repos", "true", "false", "vrai", "faux", "non", "oui"].contains(DonneesText.fold(other)) && !(nameColumns.contains { fields.indices.contains($0) && fields[$0] == other })
            } ?? ""
            for r in ranges {
                result.events.append(EchImported(start: ScheduleTextParser.date(day: day, minutes: r.startMinutes, calendar: calendar),
                                                 end: ScheduleTextParser.date(day: day, minutes: r.endMinutes, calendar: calendar),
                                                 title: label))
                owners.append(isMine)
                people.append(who)
            }
        }
        // Le fichier de toute l'équipe : seulement tes lignes, ou les noms à choisir.
        if owners.contains(true) {
            result.events = zip(result.events, owners).filter { $0.1 }.map { $0.0 }
            result.isMine = true
        } else {
            for name in people where !name.isEmpty && !result.people.contains(name) { result.people.append(name) }
            if result.people.count < 2 {
                result.people = []
            } else {
                result.events = zip(result.events, people).filter { $0.1.isEmpty }.map { $0.0 }
            }
        }
        result.events.sort { $0.start < $1.start }
        return result
    }

    private static let nameHeaders: Set<String> = ["nom", "prenom", "nom prenom", "prenom nom", "nom et prenom", "salarie", "employe", "collaborateur",
                                                   "collaboratrice", "equipier", "agent", "personne", "qui", "name", "employee"]

    /// Ce qui se compte et n'est pas une heure de la journée.
    private static let countHeaders: [String] = ["pause", "break", "duree", "total", "amplitude", "semaine", "taux", "montant", "ecart", "nb", "nombre", "heures travaillees", "heures effectuees", "heures payees", "duration", "week", "matricule", "code"]
    private static let otherHeaders: [String] = ["date", "jour", "debut", "fin", "arrivee", "depart", "prise de poste", "heure", "horaire", "poste", "start", "end", "matin", "apres-midi", "lieu", "site", "commentaire", "subject", "description"]

    /// « Poste », « Pause », « Nom » : un titre de colonne, pas une personne.
    static func isTitle(_ folded: String) -> Bool {
        return nameHeaders.contains(folded) || (countHeaders + otherHeaders + ["repos", "off", "note", "remarque", "equipe"]).contains { folded.hasPrefix($0) }
    }

    /// La ligne de titres : où sont les noms, et les colonnes qui ne disent pas quand tu bosses. nil si ce n'en est pas une.
    private static func titles(_ fields: [String]) -> (names: [Int], ignored: Set<Int>, isWhole: Bool)? {
        let folded: [String] = fields.map { DonneesText.fold($0).trimmingCharacters(in: .whitespaces) }
        if folded.contains(where: { $0.contains(where: { $0.isNumber }) }) { return nil }
        let names: [Int] = folded.indices.filter { nameHeaders.contains(folded[$0]) }
        let counts: Set<Int> = Set(folded.indices.filter { (index: Int) -> Bool in countHeaders.contains { folded[index].hasPrefix($0) } })
        let others: Int = folded.filter { (title: String) -> Bool in otherHeaders.contains { title.hasPrefix($0) } }.count
        if names.isEmpty && counts.isEmpty && others == 0 { return nil }
        return (names, counts, names.count + counts.count + others >= 2)
    }

    /// Les cases d'une ligne. Entre guillemets, le séparateur est du texte.
    private static func split(_ line: Substring, _ separator: Character) -> [String] {
        var fields: [String] = []
        var field: String = ""
        var isQuoted: Bool = false
        for one in line {
            if one == "\"" {
                isQuoted.toggle()
            } else if one == separator && !isQuoted {
                fields.append(field)
                field = ""
            } else {
                field.append(one)
            }
        }
        return (fields + [field]).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Heures de la ligne, deux par deux ou « 9h-12h » dans une seule case. Les cases lues sont retirées.
    private static func hours(_ fields: inout [String]) -> [ShiftTimeRange] {
        var ranges: [ShiftTimeRange] = []
        var pending: Int? = nil
        var rest: [String] = []
        // « 3 » est une heure si les autres sont écrites pareil, pas à côté de « 09:00 ».
        let isWritten: Bool = fields.contains { !DonneesText.matches("^\\d{1,2} ?[:hH]", in: $0).isEmpty }
        for field in fields {
            // « 09:00:00 » d'Excel.
            let clock: String = field.replacingOccurrences(of: "^(\\d{1,2}:\\d{2}):00$", with: "$1", options: .regularExpression)
            let isBare: Bool = isWritten && !clock.isEmpty && clock.allSatisfy { $0.isNumber || $0 == "," || $0 == "." }
            if !isBare, let minutes = ScheduleTextParser.parseClockInput(clock), clock.contains(where: { !$0.isNumber }) || pending != nil || clock.count <= 2 {
                if let from = pending {
                    pending = nil
                    if from != minutes { ranges.append(ShiftTimeRange(startMinutes: from, endMinutes: minutes > from ? minutes : minutes + 1440, crossesMidnight: minutes < from)) }
                } else {
                    pending = minutes
                }
                continue
            }
            let read: [ShiftTimeRange] = ScheduleTextParser.parseRanges(in: field)
            if read.isEmpty { rest.append(field) } else { ranges += read }
        }
        fields = rest
        // « 09:00 ; 17:00 ; 00:30 ; 07:30 » sans titres : la pause et le total, pas une nuit.
        if ranges.count == 2 {
            let worked: Int = ranges[0].endMinutes - ranges[0].startMinutes
            if ranges[1].startMinutes <= 180, ranges[1].startMinutes + ranges[1].endMinutes == worked { ranges.removeLast() }
        }
        return ranges
    }

    /// « 17/11/2026 », « 2026-11-17 », « 17/11/26 », « mar. 17/11 ».
    static func parseDay(_ text: String, calendar: Calendar, now: Date = Date()) -> Date? {
        let found: [[String]] = DonneesText.matches("^(?:\\p{L}+\\.? +)?(\\d{1,4})([-/.])(\\d{1,2})(?:\\2(\\d{4}|\\d{2}))?$", in: text)
        guard let m = found.first, let first = Int(m[1]), let month = Int(m[3]) else { return nil }
        let last: Int? = Int(m[4])
        let isYearFirst: Bool = m[1].count == 4
        guard let day = isYearFirst ? last : first, m[1].count != 3 else { return nil }
        // « 5-12 » : des heures, pas le 5 décembre.
        if last == nil && text.contains("-") { return nil }
        let year: Int? = isYearFirst ? first : last.map { $0 < 100 ? 2000 + $0 : $0 }
        if let y = year, y < 2000 { return nil }
        guard (1...12).contains(month) else { return nil }
        return ScheduleTextParser.resolveDay(day: day, month: month, year: year, near: now, calendar: calendar)
    }
}
