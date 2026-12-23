import Foundation

struct ICSItem: Equatable {
    let title: String
    let start: Date
    let end: Date
}

/// Lecteur de fichiers de calendrier (.ics) : événements datés, répétitions par jour et par semaine, exceptions, annulations.
/// Les journées entières et les répétitions rares (par mois, par an) sont comptées à part.
enum ICSReader {
    struct Result: Equatable {
        var items: [ICSItem] = []
        var skipped: Int = 0
    }

    /// Les répétitions sont développées sur cette durée, à partir d'aujourd'hui.
    static let horizonDays: Int = 180

    private struct Raw {
        var uid: String = ""
        var title: String = ""
        var location: String = ""
        var start: Date? = nil
        var zone: TimeZone? = nil
        var end: Date? = nil
        var duration: TimeInterval? = nil
        var rule: String? = nil
        var excluded: Set<Date> = []
        var replaces: Date? = nil
        var isCancelled: Bool = false
    }

    static func read(_ text: String, calendar: Calendar, now: Date = Date()) -> Result {
        let raws: [Raw] = events(text, calendar: calendar)
        var replaced: [String: Set<Date>] = [:]
        for raw in raws {
            if let date = raw.replaces, !raw.uid.isEmpty { replaced[raw.uid, default: []].insert(date) }
        }
        var result: Result = Result()
        for raw in raws {
            guard let start = raw.start, let end = raw.end ?? raw.duration.map({ start.addingTimeInterval($0) }), end > start,
                  !raw.isCancelled else {
                result.skipped += 1
                continue
            }
            guard let rule = raw.rule else {
                result.items.append(ICSItem(title: withRoom(raw.title, location: raw.location), start: start, end: end))
                continue
            }
            var local: Calendar = calendar
            local.timeZone = raw.zone ?? calendar.timeZone
            guard let dates = occurrences(rule, start: start, calendar: local, now: now) else {
                result.skipped += 1
                continue
            }
            let hidden: Set<Date> = raw.excluded.union(raw.uid.isEmpty ? [] : replaced[raw.uid] ?? [])
            for date in dates where !hidden.contains(date) {
                result.items.append(ICSItem(title: withRoom(raw.title, location: raw.location), start: date, end: date.addingTimeInterval(end.timeIntervalSince(start))))
            }
        }
        result.items.sort { $0.start < $1.start }
        return result
    }

    /// « Maths » et « Salle B204 » : « Maths, B204 ». Une adresse n'est pas une salle.
    static func withRoom(_ title: String, location: String?) -> String {
        let first: String = (location ?? "").components(separatedBy: CharacterSet(charactersIn: ",;\n")).first?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !title.isEmpty, !first.isEmpty, first.count <= 20, let room = TimetablePhotoReader.room(first)?.room,
              title.range(of: room, options: [.caseInsensitive, .diacriticInsensitive]) == nil else { return title }
        return title + ", " + room
    }

    // MARK: Lignes

    /// Recolle les lignes pliées (suite commençant par une espace ou une tabulation).
    static func unfold(_ text: String) -> [String] {
        var lines: [String] = []
        let normalized: String = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            if let first = raw.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += raw.dropFirst()
            } else {
                lines.append(String(raw))
            }
        }
        return lines
    }

    private static func events(_ text: String, calendar: Calendar) -> [Raw] {
        var list: [Raw] = []
        var current: Raw? = nil
        /// Un rappel (VALARM) dans l'événement a ses propres champs.
        var depth: Int = 0
        for line in unfold(text) {
            let upper: String = line.uppercased()
            if upper == "BEGIN:VEVENT" {
                current = Raw()
                depth = 0
                continue
            }
            guard var raw = current else { continue }
            if upper == "END:VEVENT" {
                list.append(raw)
                current = nil
                continue
            }
            if upper.hasPrefix("BEGIN:") { depth += 1 }
            if upper.hasPrefix("END:") { depth -= 1 }
            guard depth == 0, let colon = separator(line) else { continue }
            let head: [String] = String(line[..<colon]).components(separatedBy: ";")
            let value: String = String(line[line.index(after: colon)...])
            let zone: TimeZone? = head.first(where: { $0.uppercased().hasPrefix("TZID=") })
                .flatMap { TimeZone(identifier: String($0.dropFirst(5)).replacingOccurrences(of: "\"", with: "")) }
            switch head[0].uppercased() {
            case "UID": raw.uid = value
            case "SUMMARY": raw.title = unescaped(value)
            case "LOCATION": raw.location = unescaped(value)
            case "DTSTART":
                raw.start = date(value, zone: zone, calendar: calendar)
                raw.zone = value.hasSuffix("Z") ? TimeZone(identifier: "UTC") : zone
            case "DTEND": raw.end = date(value, zone: zone, calendar: calendar)
            case "DURATION": raw.duration = duration(value)
            case "RRULE": raw.rule = value.uppercased()
            case "EXDATE": raw.excluded.formUnion(value.components(separatedBy: ",").compactMap { date($0, zone: zone, calendar: calendar) })
            case "RECURRENCE-ID": raw.replaces = date(value, zone: zone, calendar: calendar)
            case "STATUS": raw.isCancelled = value.uppercased() == "CANCELLED"
            default: break
            }
            current = raw
        }
        return list
    }

    /// Le « : » qui sépare le nom de la valeur, hors guillemets.
    private static func separator(_ line: String) -> String.Index? {
        var quoted: Bool = false
        for index in line.indices {
            if line[index] == "\"" { quoted.toggle() }
            if line[index] == ":" && !quoted { return index }
        }
        return nil
    }

    private static func unescaped(_ value: String) -> String {
        return value.replacingOccurrences(of: "\\n", with: " ", options: .caseInsensitive)
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// « 20260105T080000Z » (UTC) ou « 20260105T080000 » (fuseau indiqué, sinon celui du téléphone). Nil sans heure.
    static func date(_ value: String, zone: TimeZone?, calendar: Calendar) -> Date? {
        let isUTC: Bool = value.hasSuffix("Z")
        let digits: [Character] = Array(isUTC ? String(value.dropLast()) : value)
        if digits.count != 15 || digits[8] != "T" { return nil }
        func number(_ from: Int, _ length: Int) -> Int? { return Int(String(digits[from..<(from + length)])) }
        guard let year = number(0, 4), let month = number(4, 2), let day = number(6, 2),
              let hour = number(9, 2), let minute = number(11, 2),
              (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60 else { return nil }
        var local: Calendar = Calendar(identifier: .gregorian)
        local.timeZone = isUTC ? (TimeZone(identifier: "UTC") ?? calendar.timeZone) : (zone ?? calendar.timeZone)
        return local.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
    }

    /// « PT1H30M », « P1DT2H ».
    static func duration(_ value: String) -> TimeInterval? {
        var total: TimeInterval = 0
        var number: String = ""
        for character in value.uppercased() {
            if character.isNumber {
                number.append(character)
                continue
            }
            let count: Double = Double(number) ?? 0
            number = ""
            switch character {
            case "W": total += count * 7 * 86_400
            case "D": total += count * 86_400
            case "H": total += count * 3600
            case "M": total += count * 60
            case "S": total += count
            case "P", "T", "+": break
            default: return nil
            }
        }
        return total > 0 ? total : nil
    }

    // MARK: Répétitions

    /// Dates d'une règle DAILY ou WEEKLY, de la veille à l'horizon. Nil si la règle n'est pas gérée.
    static func occurrences(_ rule: String, start: Date, calendar: Calendar, now: Date) -> [Date]? {
        var fields: [String: String] = [:]
        for part in rule.components(separatedBy: ";") {
            let pair: [String] = part.components(separatedBy: "=")
            if pair.count == 2 { fields[pair[0]] = pair[1] }
        }
        let handled: Set<String> = ["FREQ", "INTERVAL", "COUNT", "UNTIL", "BYDAY", "WKST"]
        guard let frequency = fields["FREQ"], frequency == "DAILY" || frequency == "WEEKLY", Set(fields.keys).isSubset(of: handled) else { return nil }
        let interval: Int = max(1, fields["INTERVAL"].flatMap { Int($0) } ?? 1)
        let names: [String] = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
        let days: Set<Int> = Set((fields["BYDAY"]?.components(separatedBy: ",") ?? []).compactMap { names.firstIndex(of: $0) })
        if fields["BYDAY"] != nil && days.isEmpty { return nil }
        let first: Int = (calendar.component(.weekday, from: start) + 5) % 7
        var last: Date = now.addingTimeInterval(TimeInterval(horizonDays) * 86_400)
        if let until = fields["UNTIL"] {
            let end: Date? = until.count == 8 ? date(until + "T235900", zone: calendar.timeZone, calendar: calendar)
                : date(until, zone: calendar.timeZone, calendar: calendar)
            guard let end = end else { return nil }
            last = min(last, end)
        }
        var left: Int = fields["COUNT"].flatMap { Int($0) } ?? Int.max
        let from: Date = now.addingTimeInterval(-86_400)
        var result: [Date] = []
        // Dix ans de recul suffisent : au-delà, la règle ne sert plus.
        for offset in 0..<4000 {
            guard left > 0, let date = calendar.date(byAdding: .day, value: offset, to: start), date <= last else { break }
            let weekday: Int = (first + offset) % 7
            let turn: Int = frequency == "DAILY" ? offset : (first + offset) / 7
            let isDay: Bool = days.isEmpty ? (frequency == "DAILY" || weekday == first) : days.contains(weekday)
            guard turn % interval == 0, isDay else { continue }
            left -= 1
            if date >= from { result.append(date) }
        }
        return result
    }
}
