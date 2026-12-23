import Foundation

/// Conversation copiée (WhatsApp, SMS) : « [22/12/2026 14:03] Karim: demain 10h-18h ». La date du message n'est pas un jour de taf,
/// et « demain » se compte à partir d'elle. Pur.
enum PlanningChatLog {
    struct Message: Equatable {
        /// Jour et heure d'envoi, nil si le téléphone n'a donné que l'heure.
        let sent: Date?
        let author: String
        var text: String
    }

    private static let date: String = "(\\d{1,2})[/.-](\\d{1,2})[/.-](\\d{2,4})"
    private static let clock: String = "(\\d{1,2})[:h](\\d{2})(?::\\d{2})?"
    private static let author: String = "(\\+[\\d\\s().-]{6,20}|~?\\s?[\\p{L}][^:\\[\\]]{0,40}?)"
    private static let dateFirst: String = "^\\[?" + date + ",?\\s*(?:[àa]\\s*)?" + clock + "\\s*\\]?\\s*(?:-\\s*)?" + author + "\\s*:\\s*(.*)$"
    private static let clockFirst: String = "^\\[" + clock + ",?\\s*" + date + "\\]\\s*" + author + "\\s*:\\s*(.*)$"
    private static let dateAfter: String = "^" + author + "\\s*\\(\\s*" + date + ",?\\s*(?:[àa]\\s*)?" + clock + "\\s*\\)\\s*:\\s*(.*)$"
    private static let clockOnly: String = "^\\[" + clock + "\\]\\s*" + author + "\\s*:\\s*(.*)$"

    /// Les messages dans l'ordre, ceux de la même personne le même jour réunis. nil si ce n'est pas une conversation copiée.
    static func messages(_ text: String, calendar: Calendar) -> [Message]? {
        var list: [Message] = []
        var hasHeader: Bool = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let line: String = raw.filter { !["\u{200E}", "\u{200F}", "\u{202A}", "\u{202C}", "\u{FEFF}"].contains($0) }.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            guard let head = header(line, calendar: calendar) else {
                if list.isEmpty { list.append(Message(sent: nil, author: "", text: line)) } else { list[list.count - 1].text += "\n" + line }
                continue
            }
            hasHeader = true
            if let last = list.last, last.author == head.author, isSameDay(last.sent, head.sent, calendar) {
                list[list.count - 1].text += "\n" + head.text
            } else {
                list.append(head)
            }
        }
        return hasHeader ? list : nil
    }

    private static func isSameDay(_ a: Date?, _ b: Date?, _ calendar: Calendar) -> Bool {
        guard let a = a, let b = b else { return a == nil && b == nil }
        return calendar.isDate(a, inSameDayAs: b)
    }

    private static func header(_ line: String, calendar: Calendar) -> Message? {
        if let m = groups(dateFirst, line) { return message(m, day: 1, month: 2, year: 3, hour: 4, minute: 5, author: 6, text: 7, calendar) }
        if let m = groups(clockFirst, line) { return message(m, day: 3, month: 4, year: 5, hour: 1, minute: 2, author: 6, text: 7, calendar) }
        if let m = groups(dateAfter, line) { return message(m, day: 2, month: 3, year: 4, hour: 5, minute: 6, author: 1, text: 7, calendar) }
        if let m = groups(clockOnly, line) { return Message(sent: nil, author: m[3], text: m[4]) }
        return nil
    }

    private static func message(_ m: [String], day: Int, month: Int, year: Int, hour: Int, minute: Int, author: Int, text: Int, _ calendar: Calendar) -> Message? {
        guard let d = Int(m[day]), let mo = Int(m[month]), let y = Int(m[year]), let h = Int(m[hour]), let mi = Int(m[minute]),
              (1...31).contains(d), (1...12).contains(mo), h < 24, mi < 60,
              let sent = calendar.date(from: DateComponents(year: y < 100 ? 2000 + y : y, month: mo, day: d, hour: h, minute: mi)) else { return nil }
        return Message(sent: sent, author: m[author].trimmingCharacters(in: .whitespaces), text: m[text])
    }

    private static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { (i: Int) -> String in
            Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
