import Foundation

struct ICSEvent: Equatable {
    let title: String
    let start: Date
    let end: Date
}

struct ICSParseResult: Equatable {
    var events: [ICSEvent] = []
    /// Événements répétés (RRULE) ou illisibles, non repris.
    var skipped: Int = 0
}

/// Lecture simple d'un fichier .ics : événements datés avec heure. Les répétitions ne sont pas développées.
enum ICSTimetableParser {

    static func parse(_ text: String, calendar: Calendar) -> ICSParseResult {
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if (raw.hasPrefix(" ") || raw.hasPrefix("\t")), !lines.isEmpty {
                lines[lines.count - 1] += String(raw.dropFirst())
            } else {
                lines.append(raw)
            }
        }
        var result: ICSParseResult = ICSParseResult()
        var inside: Bool = false
        var title: String = ""
        var start: Date? = nil
        var end: Date? = nil
        var repeats: Bool = false
        for line in lines {
            if line == "BEGIN:VEVENT" {
                inside = true
                title = ""
                start = nil
                end = nil
                repeats = false
                continue
            }
            if !inside { continue }
            if line == "END:VEVENT" {
                inside = false
                if !repeats, let s = start, let e = end, e > s {
                    result.events.append(ICSEvent(title: title.isEmpty ? "Cours" : title, start: s, end: e))
                } else {
                    result.skipped += 1
                }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let head: [String] = String(line[line.startIndex..<colon]).components(separatedBy: ";")
            let value: String = String(line[line.index(after: colon)...])
            let zone: String? = head.first(where: { $0.hasPrefix("TZID=") }).map { String($0.dropFirst(5)) }
            switch head.first ?? "" {
            case "SUMMARY": title = value.replacingOccurrences(of: "\\,", with: ",")
            case "DTSTART": start = date(value, zoneID: zone, calendar: calendar)
            case "DTEND": end = date(value, zoneID: zone, calendar: calendar)
            case "RRULE": repeats = true
            default: break
            }
        }
        result.events.sort { (a: ICSEvent, b: ICSEvent) -> Bool in return a.start < b.start }
        return result
    }

    /// "20260105T080000Z" (UTC) ou "20260105T080000" (fuseau indiqué, sinon celui du téléphone).
    /// Une date sans heure (journée entière) n'est pas un cours : nil.
    static func date(_ value: String, zoneID: String?, calendar: Calendar) -> Date? {
        let isUTC: Bool = value.hasSuffix("Z")
        let body: String = isUTC ? String(value.dropLast()) : value
        let chars: [Character] = Array(body)
        if chars.count != 15 || chars[8] != "T" { return nil }
        func number(_ from: Int, _ length: Int) -> Int? {
            return Int(String(chars[from..<(from + length)]))
        }
        guard let year = number(0, 4), let month = number(4, 2), let day = number(6, 2),
              let hour = number(9, 2), let minute = number(11, 2) else { return nil }
        var cal: Calendar = calendar
        if isUTC {
            cal.timeZone = TimeZone(identifier: "UTC") ?? cal.timeZone
        } else if let id = zoneID, let zone = TimeZone(identifier: id) {
            cal.timeZone = zone
        }
        var comps: DateComponents = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        return cal.date(from: comps)
    }
}
