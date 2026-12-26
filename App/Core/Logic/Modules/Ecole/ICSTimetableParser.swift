import Foundation

struct ICSEvent: Equatable {
    let title: String
    let start: Date
    let end: Date
}

struct ICSParseResult: Equatable {
    var events: [ICSEvent] = []
    /// Journées entières, annulations et événements illisibles, non repris.
    var skipped: Int = 0
}

/// Cours lus dans un fichier .ics.
enum ICSTimetableParser {
    static func parse(_ text: String, calendar: Calendar, now: Date = Date()) -> ICSParseResult {
        let found: ICSReader.Result = ICSReader.read(text, calendar: calendar, now: now)
        return ICSParseResult(events: found.items.map { ICSEvent(title: $0.title.isEmpty ? "Cours" : $0.title, start: $0.start, end: $0.end) },
                              skipped: found.skipped)
    }
}
