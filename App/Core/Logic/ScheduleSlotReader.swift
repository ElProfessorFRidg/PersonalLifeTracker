import Foundation

/// Planning rangé par créneau : les jours en colonnes, « Caisse 9h-13h » en rangées, et les prénoms dans les cases. Pur.
enum ScheduleSlotReader {
    private struct Column {
        let day: Date
        let midX: Double
    }

    private struct Slot {
        let range: ShiftTimeRange
        let label: OCRTextLine
    }

    private struct Person {
        let name: String
        let day: Date
        let slot: Slot
        let line: OCRTextLine
    }

    /// nil si la page n'est pas rangée comme ça.
    static func read(_ lines: [OCRTextLine], options: ScheduleParseOptions) -> ScheduleParseResult? {
        let calendar: Calendar = options.calendar
        let height: Double = ScheduleTextParser.median(lines.map { $0.height })
        let tolerance: Double = ScheduleTextParser.rowTolerance(height, share: 0.6)
        let headers: [OCRTextLine] = lines.filter { ScheduleTextParser.parseDayHeader($0.text) != nil }
        guard let header = ScheduleTextParser.clusterRows(headers, tolerance: tolerance).max(by: { $0.lines.count < $1.lines.count }),
              header.lines.count >= 2, let found = columns(header.lines, lines: lines, options: options), let first = found.columns.first else { return nil }
        let xs: [Double] = found.columns.map { $0.midX }
        let pitch: Double = ScheduleTextParser.median(zip(xs, xs.dropFirst()).map { $0.1 - $0.0 })
        if pitch < 0.005 { return nil }

        let below: [OCRTextLine] = lines.filter { $0.midY > header.meanY + tolerance }
        // « Matin = 6h-14h » sous un tableau de « Matin » et « Soir » : une légende, les cases ne sont pas des prénoms.
        let used: Set<String> = Set(below.filter { $0.midX >= first.midX - pitch * 0.4 }.compactMap { ShiftCodes.key($0.text) })
        let isCoded: Bool = options.legend.keys.contains { used.contains($0) }
        let slots: [Slot] = isCoded ? [] : below.filter { $0.midX < first.midX - pitch * 0.4 }.compactMap { (line: OCRTextLine) -> Slot? in
            let ranges: [ShiftTimeRange] = ScheduleTextParser.parseRanges(in: line.text)
            return ranges.count == 1 ? Slot(range: ranges[0], label: line) : nil
        }.sorted { $0.label.midY < $1.label.midY }
        let cells: [OCRTextLine] = below.filter { $0.midX >= first.midX - pitch * 0.4 }
        // Des heures dans les cases : c'est un tableau par personne.
        if slots.isEmpty || cells.contains(where: { !ScheduleTextParser.parseRanges(in: $0.text).isEmpty }) { return nil }

        // Étiquette en haut de son bloc quand rien n'est écrit au-dessus de la première ; sinon au milieu.
        let isTopAligned: Bool = !cells.contains { $0.midY < slots[0].label.midY - tolerance }
        var people: [Person] = []
        for cell in cells {
            guard let column = found.columns.min(by: { abs($0.midX - cell.midX) < abs($1.midX - cell.midX) }), abs(column.midX - cell.midX) <= pitch * 0.6 else { continue }
            let slot: Slot? = isTopAligned
                ? slots.last { $0.label.midY <= cell.midY + tolerance }
                : slots.min { abs($0.label.midY - cell.midY) < abs($1.label.midY - cell.midY) }
            guard let slot = slot else { continue }
            for name in names(cell.text) { people.append(Person(name: name, day: column.day, slot: slot, line: cell)) }
        }
        if people.count < 2 { return nil }

        var result: ScheduleParseResult = ScheduleParseResult()
        for person in people where !result.rowNames.contains(where: { same($0, person.name) }) { result.rowNames.append(person.name) }
        let scores: [Double] = result.rowNames.map { ScheduleTextParser.nameScore(rowName: $0, variants: options.names) }
        result.candidates = scores.indices.filter { scores[$0] >= 0.5 }
            .map { ScheduleNameCandidate(rowIndex: $0, name: result.rowNames[$0], score: scores[$0]) }.sorted { $0.score > $1.score }
        if let forced = options.forcedRowIndex, result.rowNames.indices.contains(forced) {
            result.chosenRowIndex = forced
        } else if let best = result.candidates.first, best.score >= 0.8 {
            result.chosenRowIndex = best.rowIndex
            result.needsLineChoice = result.candidates.filter { $0.score == best.score }.count > 1
        }
        result.averageConfidence = lines.reduce(0.0) { $0 + $1.confidence } / Double(max(1, lines.count))
        result.datesGuessed = found.isGuessed
        result.weekStart = calendar.date(byAdding: .day, value: -ScheduleTextParser.weekdayIndex(first.day, calendar), to: first.day)
        if found.isGuessed && options.guessedWeekOffset == 0 {
            result.warnings.append("Je n'ai pas trouvé les dates sur la photo, j'ai pris la semaine du prochain lundi.")
        }
        guard let chosen = result.chosenRowIndex else {
            result.failure = .nameNotFound
            return result
        }
        result.shifts = shifts(people.filter { same($0.name, result.rowNames[chosen]) }, isGuessed: found.isGuessed)
        return result
    }

    /// Deux créneaux qui se suivent n'en font qu'un.
    private static func shifts(_ mine: [Person], isGuessed: Bool) -> [ParsedShift] {
        var result: [ParsedShift] = []
        for person in mine.sorted(by: { $0.day != $1.day ? $0.day < $1.day : $0.slot.range.startMinutes < $1.slot.range.startMinutes }) {
            var range: ShiftTimeRange = person.slot.range
            if let last = result.last, last.day == person.day, range.startMinutes <= last.endMinutes {
                let end: Int = max(last.endMinutes, range.endMinutes)
                range = ShiftTimeRange(startMinutes: last.startMinutes, endMinutes: end, crossesMidnight: end > 1440)
                result.removeLast()
            }
            result.append(ScheduleContext.shift(range, day: person.day, confidence: isGuessed ? min(person.line.confidence, 0.5) : person.line.confidence,
                                                reason: isGuessed ? "Les dates ne sont pas sur la photo, vérifie le jour." : nil,
                                                text: person.slot.label.text))
        }
        return result
    }

    private static func columns(_ header: [OCRTextLine], lines: [OCRTextLine], options: ScheduleParseOptions) -> (columns: [Column], isGuessed: Bool)? {
        let calendar: Calendar = options.calendar
        let near: Date = calendar.startOfDay(for: options.referenceDate)
        let title: Date? = lines.lazy.compactMap { ScheduleTextParser.parseWeekTitle($0.text) }.first.flatMap {
            ScheduleTextParser.resolveDay(day: $0.day, month: $0.startMonth, year: $0.year, near: near, calendar: calendar)
        } ?? lines.lazy.compactMap { ScheduleTextParser.numberedWeek(in: $0.text, calendar: calendar) }.first
        let toMonday: Int = 7 - ScheduleTextParser.weekdayIndex(near, calendar) + 7 * options.guessedWeekOffset
        let monday: Date = calendar.date(byAdding: .day, value: toMonday, to: near) ?? near
        var isGuessed: Bool = false
        var result: [Column] = []
        var previous: Int = -1
        for line in header.sorted(by: { $0.midX < $1.midX }) {
            guard let day = ScheduleTextParser.parseDayHeader(line.text),
                  let weekday = day.weekdays.first(where: { $0 > previous }) ?? day.weekdays.first else { continue }
            previous = weekday
            var date: Date? = day.dayOfMonth.flatMap {
                ScheduleTextParser.searchDate(day: $0, month: day.month, weekday: weekday, anchor: title ?? near, calendar: calendar)
            }
            if date == nil, let title = title { date = ScheduleTextParser.firstDate(onOrAfter: title, weekday: weekday, calendar: calendar) }
            if date == nil {
                isGuessed = true
                date = calendar.date(byAdding: .day, value: weekday, to: monday)
            }
            if let date = date { result.append(Column(day: calendar.startOfDay(for: date), midX: line.midX)) }
        }
        return result.count >= 2 ? (result, isGuessed) : nil
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        return ScheduleTextParser.normalizeName(a) == ScheduleTextParser.normalizeName(b)
    }

    /// « Lina, Tom B. + Karim (fermeture) » : trois personnes.
    static func names(_ text: String) -> [String] {
        let bare: String = text.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s(?:et|and)\\s", with: ",", options: [.regularExpression, .caseInsensitive])
        return bare.components(separatedBy: CharacterSet(charactersIn: ",;/&+|\n")).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .-:\u{2022}\u{2013}")) }
            .filter { (name: String) -> Bool in
                if name.filter({ $0.isLetter }).count < 2 || name.contains(where: { $0.isNumber }) || name.count > 40 { return false }
                if case .rest = ScheduleTextParser.parseCell(name) { return false }
                return ScheduleTextParser.parseDayHeader(name) == nil
            }
    }
}
