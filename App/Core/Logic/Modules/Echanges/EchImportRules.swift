import Foundation

struct EchImported: Equatable, Identifiable {
    var id: String { return "\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)" }
    let start: Date
    let end: Date
    let title: String
}

/// Petit lecteur ICS : VEVENT, DTSTART, DTEND, SUMMARY. Les récurrences (RRULE) et les journées entières sont ignorées et comptées.
enum EchICSReader {
    struct Result: Equatable {
        var events: [EchImported] = []
        var skipped: Int = 0
    }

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

    /// `20261117T140000Z` (UTC), ou local avec TZID, sinon fuseau du calendrier. nil pour une date sans heure.
    static func date(_ value: String, parameters: String, calendar: Calendar) -> Date? {
        let isUTC: Bool = value.hasSuffix("Z")
        let core: String = isUTC ? String(value.dropLast()) : value
        let formatter: DateFormatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss"
        formatter.isLenient = false
        var zone: TimeZone = calendar.timeZone
        if isUTC {
            zone = TimeZone(identifier: "UTC") ?? zone
        } else if let found = parameters.components(separatedBy: ";").first(where: { $0.uppercased().hasPrefix("TZID=") }),
                  let named = TimeZone(identifier: String(found.dropFirst(5)).replacingOccurrences(of: "\"", with: "")) {
            zone = named
        }
        formatter.timeZone = zone
        return core.count == 15 ? formatter.date(from: core) : nil
    }

    static func read(_ text: String, calendar: Calendar) -> Result {
        var result: Result = Result()
        var inside: Bool = false
        var start: Date? = nil
        var end: Date? = nil
        var title: String = ""
        var recurring: Bool = false
        for line in unfold(text) {
            if line.uppercased() == "BEGIN:VEVENT" {
                inside = true
                start = nil
                end = nil
                title = ""
                recurring = false
                continue
            }
            if !inside { continue }
            if line.uppercased() == "END:VEVENT" {
                inside = false
                if let s = start, let e = end, PlanningRules.validate(start: s, end: e) == .valid, !recurring {
                    result.events.append(EchImported(start: s, end: e, title: title))
                } else {
                    result.skipped += 1
                }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let head: String = String(line[..<colon])
            let value: String = String(line[line.index(after: colon)...])
            let name: String = head.components(separatedBy: ";")[0].uppercased()
            switch name {
            case "DTSTART": start = date(value, parameters: head, calendar: calendar)
            case "DTEND": end = date(value, parameters: head, calendar: calendar)
            case "SUMMARY": title = value.replacingOccurrences(of: "\\,", with: ",")
            case "RRULE": recurring = true
            default: break
            }
        }
        result.events.sort { $0.start < $1.start }
        return result
    }
}

/// CSV simple : une ligne « date ; début ; fin » (date 17/11/2026 ou 2026-11-17).
enum EchCSVReader {
    static func read(_ text: String, calendar: Calendar) -> EchICSReader.Result {
        var result: EchICSReader.Result = EchICSReader.Result()
        for line in text.split(whereSeparator: \.isNewline) {
            let fields: [String] = line.split(whereSeparator: { $0 == ";" || $0 == "," || $0 == "\t" })
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) }
            guard fields.count >= 3, let day = parseDay(fields[0], calendar: calendar),
                  let from = ScheduleTextParser.parseClockInput(fields[1]),
                  let to = ScheduleTextParser.parseClockInput(fields[2]), from != to else {
                result.skipped += 1
                continue
            }
            let start: Date = ScheduleTextParser.date(day: day, minutes: from, calendar: calendar)
            let end: Date = ScheduleTextParser.date(day: day, minutes: to > from ? to : to + 1440, calendar: calendar)
            result.events.append(EchImported(start: start, end: end, title: fields.count > 3 ? fields[3] : ""))
        }
        result.events.sort { $0.start < $1.start }
        return result
    }

    static func parseDay(_ text: String, calendar: Calendar) -> Date? {
        let parts: [Int] = text.split(whereSeparator: { $0 == "/" || $0 == "-" }).compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let y: Int = text.contains("-") ? parts[0] : parts[2]
        let d: Int = text.contains("-") ? parts[2] : parts[0]
        guard y >= 2000, let date = calendar.date(from: DateComponents(year: y, month: parts[1], day: d)),
              calendar.component(.day, from: date) == d, calendar.component(.month, from: date) == parts[1] else { return nil }
        return date
    }
}
