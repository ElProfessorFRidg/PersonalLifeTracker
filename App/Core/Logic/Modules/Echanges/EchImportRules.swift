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
    }

    static func read(_ text: String, calendar: Calendar, now: Date = Date()) -> Result {
        let found: ICSReader.Result = ICSReader.read(text, calendar: calendar, now: now)
        let valid: [ICSItem] = found.items.filter { PlanningRules.validate(start: $0.start, end: $0.end) == .valid }
        return Result(events: valid.map { EchImported(start: $0.start, end: $0.end, title: $0.title) },
                      skipped: found.skipped + found.items.count - valid.count)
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
