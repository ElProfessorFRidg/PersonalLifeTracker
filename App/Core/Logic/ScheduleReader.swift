import Foundation

// Porte d'entrée de la lecture d'un planning, quelle que soit sa forme : tableau d'équipe, semaine d'une seule
// personne, plusieurs semaines sur une page, calendrier du mois, liste d'une app. Chaque forme a son lecteur ; ce
// qui reste ambigu remonte à l'écran de validation, jamais deviné en silence.

enum ScheduleReader {

    static func read(lines: [OCRTextLine], options given: ScheduleParseOptions) -> ScheduleParseResult {
        let clean: [OCRTextLine] = ScheduleLineCleaner.clean(lines)
        if clean.isEmpty { return ScheduleParseResult.failed(.noText) }
        var options: ScheduleParseOptions = given
        options.legend = ShiftCodes.legend(lines).merging(ShiftCodes.legend(clean)) { (raw, _) in raw }
        let level: [OCRTextLine] = ScheduleTextParser.straightened(clean)
        if let month = ScheduleMonthReader.read(level, options: options) { return month }
        if let slots = ScheduleSlotReader.read(level, options: options) { return slots }
        let table: ScheduleParseResult = readTables(clean, level: level, options: options)
        let isSettled: Bool = table.failure == nil && !(table.shifts.isEmpty && table.restDays.isEmpty && table.unreadable.isEmpty)
        if isSettled || options.forcedRowIndex != nil || table.needsLineChoice { return table }
        if let list = ScheduleListReader.read(level, options: options) {
            // Tableau d'équipe dont ta ligne n'est pas connue : un créneau isolé serait celui d'un collègue.
            let isTeam: Bool = table.failure == .nameNotFound && table.rowNames.count >= 2
            if !isTeam || Set(list.shifts.map { $0.day }).count >= 3 { return list }
        }
        return table
    }

    // MARK: - Plusieurs tableaux sur la même page

    private static func readTables(_ lines: [OCRTextLine], level: [OCRTextLine], options: ScheduleParseOptions) -> ScheduleParseResult {
        let sections: [[OCRTextLine]] = splitTables(level)
        if sections.count < 2 { return ScheduleTextParser.parse(lines: lines, options: options) }

        var open: ScheduleParseOptions = options
        open.forcedRowIndex = nil
        var results: [ScheduleParseResult] = sections.map { ScheduleTextParser.parse(lines: $0, options: open) }
        if results.contains(where: { $0.rowNames.isEmpty }) {
            return ScheduleTextParser.parse(lines: lines, options: options)
        }
        var names: [String] = []
        for result in results {
            for name in result.rowNames where !names.contains(where: { sameName($0, name) }) { names.append(name) }
        }
        var wanted: String? = nil
        if let forced = options.forcedRowIndex, names.indices.contains(forced) {
            wanted = names[forced]
        } else {
            wanted = results.lazy.compactMap { r in r.chosenRowIndex.map { r.rowNames[$0] } }.first
        }
        if let name = wanted {
            for (index, section) in sections.enumerated() {
                guard let row = results[index].rowNames.firstIndex(where: { sameName($0, name) }) else { continue }
                var forced: ScheduleParseOptions = options
                forced.forcedRowIndex = row
                let ambiguous: Bool = results[index].needsLineChoice
                results[index] = ScheduleTextParser.parse(lines: section, options: forced)
                results[index].needsLineChoice = ambiguous && options.forcedRowIndex == nil
            }
        }
        return merge(results, names: names, wanted: wanted)
    }

    private static func merge(_ results: [ScheduleParseResult], names: [String], wanted: String?) -> ScheduleParseResult {
        var merged = ScheduleParseResult()
        merged.rowNames = names
        merged.chosenRowIndex = wanted.flatMap { name in names.firstIndex(where: { sameName($0, name) }) }
        if merged.chosenRowIndex == nil { merged.failure = .nameNotFound }
        for result in results {
            merged.needsLineChoice = merged.needsLineChoice || result.needsLineChoice
            merged.datesGuessed = merged.datesGuessed || result.datesGuessed
            merged.emptyCellCount += result.emptyCellCount
            merged.averageConfidence += result.averageConfidence / Double(results.count)
            merged.highlight = merged.highlight ?? result.highlight
            if let matches = result.matchesTotal { merged.matchesTotal = matches && merged.matchesTotal != false }
            for shift in result.shifts where !merged.shifts.contains(shift) { merged.shifts.append(shift) }
            for rest in result.restDays where !merged.restDays.contains(rest) { merged.restDays.append(rest) }
            merged.unreadable.append(contentsOf: result.unreadable)
            for warning in result.warnings where !merged.warnings.contains(warning) { merged.warnings.append(warning) }
            for candidate in result.candidates {
                guard let index = names.firstIndex(where: { sameName($0, candidate.name) }),
                      !merged.candidates.contains(where: { $0.rowIndex == index }) else { continue }
                merged.candidates.append(ScheduleNameCandidate(rowIndex: index, name: candidate.name, score: candidate.score))
            }
            if let start = result.weekStart { merged.weekStart = min(start, merged.weekStart ?? start) }
        }
        merged.shifts.sort { a, b in a.day != b.day ? a.day < b.day : a.startMinutes < b.startMinutes }
        return merged
    }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        return ScheduleTextParser.normalizeName(a) == ScheduleTextParser.normalizeName(b)
    }

    /// Coupe la page à chaque nouvelle ligne d'en-tête de jours. Le titre d'une semaine suit le tableau du dessous.
    private static func splitTables(_ lines: [OCRTextLine]) -> [[OCRTextLine]] {
        let height: Double = ScheduleTextParser.median(lines.map { $0.height })
        let headers: [OCRTextLine] = lines.filter { ScheduleTextParser.parseDayHeader($0.text) != nil }
        let clusters: [ScheduleTextParser.RowCluster] = ScheduleTextParser.clusterRows(headers, tolerance: ScheduleTextParser.rowTolerance(height, share: 1))
        let tops: [Double] = clusters.filter { cluster in
            let days: Set<Int> = Set(cluster.lines.compactMap { ScheduleTextParser.parseDayHeader($0.text)?.weekdays.first })
            return days.count >= 3
        }.map { $0.meanY }
        if tops.count < 2 { return [lines] }
        var sections: [[OCRTextLine]] = Array(repeating: [], count: tops.count)
        for line in lines {
            var index: Int = tops.lastIndex(where: { $0 - height * 1.5 <= line.midY }) ?? 0
            let isTitle: Bool = ScheduleTextParser.parseWeekTitle(line.text) != nil
                || ScheduleTextParser.numberedWeek(in: line.text, calendar: Calendar(identifier: .iso8601)) != nil
            if isTitle, index + 1 < tops.count, line.midY > tops[index] + height { index += 1 }
            sections[index].append(line)
        }
        return sections
    }
}

// MARK: - Nettoyage

enum ScheduleLineCleaner {

    static func clean(_ lines: [OCRTextLine]) -> [OCRTextLine] {
        var result: [OCRTextLine] = []
        for line in lines {
            let text: String = repairTimes(latin(line.text).trimmingCharacters(in: .whitespacesAndNewlines))
            if text.isEmpty { continue }
            result.append(contentsOf: split(replacing(line, text: text)))
        }
        return joinDayNumbers(result)
    }

    /// Sur un texte minuscule, la lecture mélange des lettres cyrilliques qui ont la même forme : « Кероs ».
    private static func latin(_ text: String) -> String {
        if !text.unicodeScalars.contains(where: { (0x400...0x4FF).contains($0.value) }) { return text }
        let twins: [Character: Character] = ["А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "У": "Y", "Х": "X",
                                             "а": "a", "е": "e", "к": "k", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x"]
        return String(text.map { twins[$0] ?? $0 })
    }

    private static func replacing(_ line: OCRTextLine, text: String) -> OCRTextLine {
        return OCRTextLine(text: text, minX: line.minX, minY: line.minY, width: line.width, height: line.height,
                           confidence: line.confidence)
    }

    static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < match.numberOfRanges, let range = Range(match.range(at: index), in: text) else { return nil }
        return String(text[range])
    }

    /// Répare les confusions courantes de lecture ("O7:00-l4:00", "07.00-14.00", "0700-1400", "9h00/17h00"),
    /// seulement quand le texte entier devient alors une plage valide.
    static func repairTimes(_ text: String) -> String {
        let digit = "[0-9OoQlI|SB]"
        let pattern = "(?<![\\p{L}0-9:/.])(\(digit){1,2})\\s?([:;.,hH-]?)\\s?(\(digit){2})\\s*([-\u{2013}\u{2014}~_=>\u{2192}/\u{E0}]*)\\s*(\(digit){1,2})\\s?([:;.,hH-]?)\\s?(\(digit){2})(?![\\p{L}0-9:/.])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var output: String = text
        let found = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in found.reversed() {
            guard let whole = Range(match.range, in: output),
                  let h1 = number(group(match, 1, in: text)), let m1 = number(group(match, 3, in: text)),
                  let h2 = number(group(match, 5, in: text)), let m2 = number(group(match, 7, in: text)) else { continue }
            let firstMark: String = group(match, 2, in: text) ?? ""
            let secondMark: String = group(match, 6, in: text) ?? ""
            let dash: String = group(match, 4, in: text) ?? ""
            if h1 > 24 || h2 > 24 || m1 > 59 || m2 > 59 { continue }
            // "14:00-22-00" ou "14-00-22:00" : un deux-points lu comme un tiret. Sans l'autre, ce pourrait être une date.
            if (secondMark == "-" && firstMark != ":") || (firstMark == "-" && secondMark != ":") { continue }
            // "5h00 -13h00" est un total et son solde. Écrit avec des h, le texte se lit déjà sans réparation.
            let isHourStyle: Bool = firstMark.lowercased() == "h" && secondMark.lowercased() == "h"
            let isPlainDash: Bool = dash.allSatisfy { "-\u{2013}\u{2014}".contains($0) }
            if isHourStyle && isPlainDash { continue }
            let isClear: Bool = ":;hH".contains(firstMark) && !firstMark.isEmpty && ":;hH".contains(secondMark) && !secondMark.isEmpty
            // "01.12 - 07.12" est une semaine, "0612345678" un numéro : sans deux-points, il faut des quarts d'heure et un tiret.
            if !isClear && (m1 % 15 != 0 || m2 % 15 != 0 || dash.isEmpty || dash == "/") { continue }
            let start: String = String(format: "%02d:%02d", h1, m1)
            let end: String = String(format: "%02d:%02d", h2, m2)
            output.replaceSubrange(whole, with: start + "-" + end)
        }
        return output
    }

    private static func number(_ text: String?) -> Int? {
        guard let text else { return nil }
        var digits: String = ""
        for ch in text {
            switch ch {
            case "O", "o", "Q": digits.append("0")
            case "l", "I", "|": digits.append("1")
            case "S": digits.append("5")
            case "B": digits.append("8")
            default: digits.append(ch)
            }
        }
        return Int(digits)
    }

    /// La lecture colle parfois deux cases voisines ("Lun 21 Mar 22", "07:00-14:00 Repos") : on les recoupe.
    static func split(_ line: OCRTextLine) -> [OCRTextLine] {
        let text: String = line.text
        let days = "lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|lun|mar|mer|jeu|ven|sam|dim"
        let isPeriod: Bool = !matches("\\b(du|au|from|to)\\b", in: text).isEmpty
        var starts: [Int] = []
        let dayHits = matches("\\b(\(days))\\b", in: text)
        let items = matches("[0-9]{1,2}(?:[:h][0-9]{0,2})?\\s*[-\u{2013}\u{2014}]\\s*[0-9]{1,2}(?:[:h][0-9]{0,2})?|\\b(?:repos|rh|cong[\u{E9}e]|[\u{E9}e]cole|off)\\b", in: text)
        if dayHits.count >= 2 && !isPeriod && items.isEmpty {
            starts = dayHits.map { $0.range.location }
        } else if !items.isEmpty && dayHits.count <= 1 && ScheduleTextParser.parseRowTotal(text).isTotal == false {
            starts = items.map { $0.range.location }
            let head: String = (text as NSString).substring(to: starts[0])
            let letters: Int = head.filter { $0.isLetter }.count
            if letters < 3 || ScheduleTextParser.fold(head).contains("pause") { starts[0] = 0 }
        }
        if starts.isEmpty { return [line] }
        if starts[0] != 0 { starts.insert(0, at: 0) }
        if starts.count < 2 { return [line] }
        let source: NSString = text as NSString
        let total: Double = Double(max(1, source.length))
        var pieces: [OCRTextLine] = []
        for (index, start) in starts.enumerated() {
            let end: Int = index + 1 < starts.count ? starts[index + 1] : source.length
            let raw: String = source.substring(with: NSRange(location: start, length: end - start))
            let piece: String = raw.trimmingCharacters(in: CharacterSet(charactersIn: " /|,;:\u{2022}"))
            if piece.isEmpty { continue }
            pieces.append(OCRTextLine(text: piece, minX: line.minX + line.width * Double(start) / total, minY: line.minY,
                                      width: line.width * Double((piece as NSString).length) / total,
                                      height: line.height, confidence: line.confidence))
        }
        return pieces
    }

    /// Numéro seul, 1 à 31.
    static func dayNumber(_ text: String) -> Int? {
        let trimmed: String = ScheduleTextParser.fold(text.trimmingCharacters(in: .whitespaces))
        if trimmed == "1er" { return 1 }
        guard trimmed.count <= 2, let value = Int(trimmed), (1...31).contains(value) else { return nil }
        return value
    }

    /// "LUN" au-dessus de "21" devient "LUN 21".
    private static func joinDayNumbers(_ lines: [OCRTextLine]) -> [OCRTextLine] {
        let numbers: [Int] = lines.indices.filter { dayNumber(lines[$0].text) != nil }
        if numbers.isEmpty { return lines }
        var result: [OCRTextLine] = lines
        var used: Set<Int> = []
        for index in lines.indices {
            let line: OCRTextLine = lines[index]
            guard let header = ScheduleTextParser.parseDayHeader(line.text), header.dayOfMonth == nil else { continue }
            var best: Int? = nil
            var bestDistance: Double = Double.infinity
            for candidate in numbers where !used.contains(candidate) {
                let other: OCRTextLine = lines[candidate]
                let dx: Double = abs(other.midX - line.midX)
                let dy: Double = abs(other.midY - line.midY)
                let height: Double = max(line.height, other.height)
                let isStacked: Bool = dx <= max(line.width, other.width) * 0.6 && dy <= height * 2.2
                let isBeside: Bool = dy <= height * 0.5 && other.minX >= line.midX && other.minX - (line.minX + line.width) <= height * 1.5
                if !isStacked && !isBeside { continue }
                if dx + dy < bestDistance { bestDistance = dx + dy; best = candidate }
            }
            guard let match = best, let day = dayNumber(lines[match].text) else { continue }
            used.insert(match)
            let other: OCRTextLine = lines[match]
            let minX: Double = min(line.minX, other.minX)
            let minY: Double = min(line.minY, other.minY)
            result[index] = OCRTextLine(text: line.text + " \(day)", minX: minX, minY: minY,
                                        width: max(line.minX + line.width, other.minX + other.width) - minX,
                                        height: max(line.minY + line.height, other.minY + other.height) - minY,
                                        confidence: min(line.confidence, other.confidence))
        }
        // Un calendrier du mois a plusieurs rangées de numéros : son en-tête reste tel quel.
        let rows: Int = ScheduleTextParser.clusterRows(numbers.map { lines[$0] }, tolerance: 0.01).filter { $0.lines.count >= 3 }.count
        if rows >= 2 { return lines }
        return result.indices.filter { !used.contains($0) }.map { result[$0] }
    }
}

// MARK: - Contexte commun

enum ScheduleContext {
    /// Mois affiché en titre ("Décembre 2026", "déc. 2026").
    static func monthTitle(_ lines: [OCRTextLine], near: Date, calendar: Calendar) -> Date? {
        for line in lines {
            let t: [String] = ScheduleTextParser.tokens(line.text)
            guard (1...2).contains(t.count), let month = ScheduleTextParser.monthNumber(t[0]) else { continue }
            if ScheduleTextParser.weekday(ofWord: t[0]) != nil && t.count == 1 { continue }
            var year: Int? = nil
            if t.count == 2 {
                guard let value = Int(t[1]), (2000...2100).contains(value) else { continue }
                year = value
            } else if t[0].count < 4 && month != 5 {
                continue
            }
            if let date = ScheduleTextParser.resolveDay(day: 15, month: month, year: year, near: near, calendar: calendar) {
                return date
            }
        }
        return nil
    }

    static func shift(_ range: ShiftTimeRange, day: Date, confidence: Double, reason: String?, text: String) -> ParsedShift {
        var value: Double = confidence
        var why: String? = reason
        if range.durationMinutes > 720 {
            value *= 0.6
            why = why ?? "Plus de 12 h d'affilée, regarde la photo avant de garder."
        } else if range.durationMinutes < 60 {
            value *= 0.6
            why = why ?? "Moins d'une heure, regarde la photo avant de garder."
        }
        if range.crossesMidnight {
            value *= 0.8
            why = why ?? "La fin tombe le lendemain, vérifie."
        }
        if confidence < 0.8 { why = why ?? "La lecture de cette case est peu nette." }
        return ParsedShift(day: day, startMinutes: range.startMinutes, endMinutes: range.endMinutes,
                           confidence: min(1, max(0, value)), reason: why, rawText: text,
                           crossesMidnight: range.crossesMidnight)
    }

    /// Résultat d'un planning qui n'a qu'une personne : pas de ligne à choisir.
    static func personal(shifts: [ParsedShift], rest: [ParsedRestDay], unreadable: [UnreadableCell],
                         warnings: [String], guessed: Bool, lines: [OCRTextLine], calendar: Calendar) -> ScheduleParseResult {
        var result = ScheduleParseResult()
        result.rowNames = [""]
        result.chosenRowIndex = 0
        result.shifts = shifts.sorted { a, b in a.day != b.day ? a.day < b.day : a.startMinutes < b.startMinutes }
        result.restDays = rest
        result.unreadable = unreadable
        result.warnings = warnings
        result.datesGuessed = guessed
        result.averageConfidence = lines.reduce(0.0) { $0 + $1.confidence } / Double(max(1, lines.count))
        let days: [Date] = shifts.map { $0.day } + rest.map { $0.day } + unreadable.map { $0.day }
        if let first = days.min() {
            result.weekStart = calendar.date(byAdding: .day, value: -ScheduleTextParser.weekdayIndex(first, calendar), to: first)
        }
        if lines.contains(where: { ScheduleTextParser.normalizeName($0.text) == "non publiee" }) {
            result.warnings.append("La photo indique « Non publiée ». Vérifie que les horaires sont définitifs.")
        }
        return result
    }

    /// Heures d'une journée, à partir des textes de sa case ou de sa carte.
    static func dayContent(_ lines: [OCRTextLine]) -> (ranges: [(range: ShiftTimeRange, line: OCRTextLine)], isPaired: Bool, rest: ScheduleRestKind?) {
        var ranges: [(range: ShiftTimeRange, line: OCRTextLine)] = []
        var times: [(minutes: Int, line: OCRTextLine)] = []
        var rest: ScheduleRestKind? = nil
        for line in lines {
            let words: [String] = ScheduleTextParser.tokens(line.text)
            let ignored: Set<String> = ["pause", "total", "duree", "contrat", "solde", "break"]
            if words.contains(where: { ignored.contains($0) }) { continue }
            if case .rest(let kind) = ScheduleTextParser.parseCell(line.text) {
                rest = rest ?? kind
                continue
            }
            // "31h00 -4h00" est un total et son solde, pas une plage.
            if !ScheduleLineCleaner.matches("^\\d{1,3}h\\d{2}\\s+[-+]\\d{1,3}h\\d{2}$", in: line.text).isEmpty { continue }
            let found: [ShiftTimeRange] = ScheduleTextParser.parseRanges(in: line.text)
            for range in found where !ranges.contains(where: { $0.range == range }) { ranges.append((range, line)) }
            if !found.isEmpty { continue }
            let labels: Set<String> = ["debut", "fin", "de", "a", "arrivee", "depart", "start", "end"]
            let bare: String = line.text.split(separator: " ")
                .filter { !labels.contains(ScheduleTextParser.normalizeName(String($0))) && $0 != ":" }.joined(separator: " ")
            for value in ScheduleTextParser.isolatedTimes(in: bare) ?? [] { times.append((value, line)) }
        }
        if !ranges.isEmpty || times.count < 2 { return (ranges, false, rest) }
        // Début et fin lus à part. Une troisième valeur plus petite est une durée, pas une heure.
        var ordered: [(minutes: Int, line: OCRTextLine)] = [times[0]]
        for time in times.dropFirst() where time.minutes > ordered[ordered.count - 1].minutes { ordered.append(time) }
        if ordered.count == 1 {
            let end: Int = times[1].minutes + 1440
            if end - times[0].minutes <= 720 {
                ranges.append((ShiftTimeRange(startMinutes: times[0].minutes, endMinutes: end, crossesMidnight: true), times[0].line))
            }
            return (ranges, true, rest)
        }
        var index: Int = 0
        while index + 1 < ordered.count {
            ranges.append((ShiftTimeRange(startMinutes: ordered[index].minutes, endMinutes: ordered[index + 1].minutes,
                                          crossesMidnight: false), ordered[index].line))
            index += 2
        }
        return (ranges, true, rest)
    }

    static func overlaps(_ ranges: [ShiftTimeRange]) -> Bool {
        for i in ranges.indices {
            for j in 0..<i where ranges[i].startMinutes < ranges[j].endMinutes && ranges[j].startMinutes < ranges[i].endMinutes {
                return true
            }
        }
        return false
    }
}

// MARK: - Calendrier du mois

enum ScheduleMonthReader {
    private struct Cell {
        let number: Int
        let line: OCRTextLine
        let column: Int
        var monthShift: Int
    }

    static func read(_ lines: [OCRTextLine], options: ScheduleParseOptions) -> ScheduleParseResult? {
        let calendar: Calendar = options.calendar
        let near: Date = calendar.startOfDay(for: options.referenceDate)
        let height: Double = ScheduleTextParser.median(lines.map { $0.height })
        let numbered: [OCRTextLine] = lines.filter { ScheduleLineCleaner.dayNumber($0.text) != nil }
        let rows: [ScheduleTextParser.RowCluster] = ScheduleTextParser.clusterRows(numbered, tolerance: ScheduleTextParser.rowTolerance(height, share: 0.7, floor: 0.006)).filter { $0.lines.count >= 3 }
        guard rows.count >= 3, let firstRow = rows.first else { return nil }

        // En-tête des jours, juste au-dessus de la première rangée.
        let headers: [OCRTextLine] = lines.filter {
            $0.midY < firstRow.meanY && ScheduleTextParser.parseDayHeader($0.text) != nil
        }
        guard let header = ScheduleTextParser.clusterRows(headers, tolerance: ScheduleTextParser.rowTolerance(height, share: 0.7, floor: 0.006))
            .filter({ $0.lines.count >= 5 }).last else { return nil }
        let columns: [Double] = header.lines.map { $0.midX }.sorted()
        guard columns.count == 7, let firstText = header.lines.min(by: { $0.midX < $1.midX })?.text,
              let firstDay = ScheduleTextParser.parseDayHeader(firstText)?.weekdays.first else { return nil }
        let pitch: Double = (columns[6] - columns[0]) / 6

        var cells: [Cell] = []
        for row in rows {
            for line in row.lines.sorted(by: { $0.midX < $1.midX }) {
                guard let number = ScheduleLineCleaner.dayNumber(line.text),
                      let column = columns.indices.min(by: { abs(columns[$0] - line.midX) < abs(columns[$1] - line.midX) }),
                      abs(columns[column] - line.midX) <= pitch * 0.6 else { continue }
                cells.append(Cell(number: number, line: line, column: column, monthShift: 0))
            }
        }
        guard cells.count >= 10 else { return nil }
        var wraps: Int = 0
        for index in cells.indices.dropFirst() {
            if cells[index].number < cells[index - 1].number { wraps += 1 }
            cells[index].monthShift = wraps
        }
        // Avant le premier retour à 1 : fin du mois précédent si la page commence par des grands numéros.
        let base: Int = cells[0].number > 15 && wraps > 0 ? 1 : 0

        func date(_ cell: Cell, month: Date) -> Date? {
            guard let moved = calendar.date(byAdding: .month, value: cell.monthShift - base, to: month) else { return nil }
            var parts: DateComponents = calendar.dateComponents([.year, .month], from: moved)
            parts.day = cell.number
            guard let day = calendar.date(from: parts), calendar.component(.day, from: day) == cell.number else { return nil }
            return calendar.startOfDay(for: day)
        }
        func fits(_ month: Date) -> Bool {
            let good: Int = cells.filter { cell in
                guard let day = date(cell, month: month) else { return false }
                return ScheduleTextParser.weekdayIndex(day, calendar) == (firstDay + cell.column) % 7
            }.count
            return Double(good) >= Double(cells.count) * 0.8
        }
        let titled: Date? = ScheduleContext.monthTitle(lines, near: near, calendar: calendar)
        guard let middle = calendar.date(from: calendar.dateComponents([.year, .month], from: near)) else { return nil }
        var month: Date? = nil
        if let title = titled, let start = calendar.date(from: calendar.dateComponents([.year, .month], from: title)), fits(start) {
            month = start
        } else {
            for offset in [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6] {
                guard let candidate = calendar.date(byAdding: .month, value: offset, to: middle), fits(candidate) else { continue }
                month = candidate
                break
            }
        }
        guard let chosen = month else { return nil }
        let isGuessed: Bool = titled == nil

        var contents: [Int: [OCRTextLine]] = [:]
        let rowGap: Double = rows.count > 1 ? (rows[rows.count - 1].meanY - firstRow.meanY) / Double(rows.count - 1) : 0.1
        for line in lines where ScheduleLineCleaner.dayNumber(line.text) == nil && line.midY > header.meanY + height * 0.5 {
            var best: Int? = nil
            var bestGap: Double = rowGap * 0.95
            for index in cells.indices {
                let gap: Double = line.midY - cells[index].line.midY
                if abs(columns[cells[index].column] - line.midX) > pitch * 0.55 { continue }
                if gap < -height * 0.5 || gap >= bestGap { continue }
                bestGap = gap
                best = index
            }
            if let index = best { contents[index, default: []].append(line) }
        }
        var shifts: [ParsedShift] = []
        var rest: [ParsedRestDay] = []
        // Mois rempli de codes (« M », « S », « N ») : ceux qu'on connaît, et ceux qui reviennent au moins trois fois.
        let codes: [String: [ShiftTimeRange]] = options.codes.merging(options.legend) { (_, printed) in printed }
        var pending: [(day: Date, text: String, code: String)] = []
        for (index, group) in contents {
            guard let day = date(cells[index], month: chosen) else { continue }
            let sorted: [OCRTextLine] = group.sorted { $0.midY < $1.midY }
            let content = ScheduleContext.dayContent(sorted)
            for item in content.ranges {
                let base: Double = isGuessed ? min(0.7, item.line.confidence) : item.line.confidence
                shifts.append(ScheduleContext.shift(item.range, day: day, confidence: base,
                                                    reason: isGuessed ? "Le mois n'est pas sur la photo, vérifie le jour." : nil,
                                                    text: item.line.text))
            }
            if !content.ranges.isEmpty { continue }
            if let kind = content.rest {
                rest.append(ParsedRestDay(day: day, kind: kind))
            } else if sorted.count == 1, let line = sorted.first, let code = ShiftCodes.key(line.text) {
                if let ranges = codes[code] {
                    shifts += ranges.map { ScheduleContext.shift($0, day: day, confidence: line.confidence, reason: nil, text: line.text) }
                } else if code.count <= 3 {
                    pending.append((day, line.text, code))
                }
            }
        }
        let unreadable: [UnreadableCell] = pending.filter { (item) -> Bool in pending.filter { $0.code == item.code }.count >= 3 }
            .map { UnreadableCell(day: $0.day, rawText: $0.text) }
        if shifts.isEmpty && unreadable.isEmpty { return nil }
        return ScheduleContext.personal(shifts: shifts, rest: rest, unreadable: unreadable.sorted { $0.day < $1.day }, warnings: [], guessed: false,
                                        lines: lines, calendar: calendar)
    }
}

// MARK: - Liste (captures d'apps, mails, tableaux « jour, début, fin »)

enum ScheduleListReader {
    private struct Anchor {
        let day: Date
        let line: OCRTextLine
        let isGuessed: Bool
    }

    private struct DayPrefix {
        let weekday: Int?
        let day: Int?
        let month: Int?
        let year: Int?
        let relative: Int?
        let rest: String
    }

    /// Jour en début de ligne, et ce qui le suit : "Lundi 21 décembre", "Lun. 21 : 9h-17h", "21/12 09:00-17:00".
    private static func dayPrefix(_ text: String) -> DayPrefix? {
        let folded: String = ScheduleTextParser.fold(text)
        for (word, offset) in [("aujourd'hui", 0), ("aujourd\u{2019}hui", 0), ("demain", 1), ("today", 0), ("tomorrow", 1)] {
            if folded.hasPrefix(word) {
                let tail: String = String(folded.dropFirst(word.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,:-\u{2022}"))
                if let exact = dayPrefix(tail), exact.day != nil { return exact }
                return DayPrefix(weekday: nil, day: nil, month: nil, year: nil, relative: offset, rest: tail)
            }
        }
        var rest: String = folded
        var weekday: Int? = nil
        if let match = ScheduleLineCleaner.matches("^([a-z]{3,9})\\b[.,:]?\\s*", in: rest).first,
           let word = ScheduleLineCleaner.group(match, 1, in: rest), let found = ScheduleTextParser.weekday(ofWord: word) {
            weekday = found
            rest = (rest as NSString).substring(from: match.range.length)
        }
        if let match = ScheduleLineCleaner.matches("^(\\d{1,2})\\s?[/.]\\s?(\\d{1,2})(?:[/.](\\d{4}|\\d{2}))?(?![\\d:h])", in: rest).first,
           let day = Int(ScheduleLineCleaner.group(match, 1, in: rest) ?? ""), (1...31).contains(day),
           let month = Int(ScheduleLineCleaner.group(match, 2, in: rest) ?? ""), (1...12).contains(month) {
            var year: Int? = Int(ScheduleLineCleaner.group(match, 3, in: rest) ?? "")
            if let value = year, value < 100 { year = 2000 + value }
            return DayPrefix(weekday: weekday, day: day, month: month, year: year, relative: nil,
                             rest: trimmed((rest as NSString).substring(from: match.range.length)))
        }
        if let match = ScheduleLineCleaner.matches("^(\\d{1,2})(?:er)?\\s+([a-z]{3,9})\\b\\.?(?:\\s+(\\d{4}))?", in: rest).first,
           let day = Int(ScheduleLineCleaner.group(match, 1, in: rest) ?? ""), (1...31).contains(day),
           let month = ScheduleTextParser.monthNumber(ScheduleLineCleaner.group(match, 2, in: rest) ?? "") {
            return DayPrefix(weekday: weekday, day: day, month: month,
                             year: Int(ScheduleLineCleaner.group(match, 3, in: rest) ?? ""), relative: nil,
                             rest: trimmed((rest as NSString).substring(from: match.range.length)))
        }
        guard weekday != nil else { return nil }
        // "Lundi 21 - 09:00-17:00" a un numéro de jour, "Lundi 9 - 17" n'en a pas.
        if let match = ScheduleLineCleaner.matches("^(\\d{1,2})(?:er)?(?=\\s*$|\\s*[-:,\u{2013}\u{2022}]?\\s*(?:de\\s+)?\\d{1,2}(?:[:h]\\d{0,2})?\\s*(?:-|\u{2013}|a\\b)\\s*\\d|\\s+[a-z(])", in: rest).first,
           let day = Int(ScheduleLineCleaner.group(match, 1, in: rest) ?? ""), (1...31).contains(day),
           ScheduleLineCleaner.matches("^\\d{1,2}\\s+a\\s+\\d", in: rest).isEmpty {
            return DayPrefix(weekday: weekday, day: day, month: nil, year: nil, relative: nil,
                             rest: trimmed((rest as NSString).substring(from: match.range.length)))
        }
        return DayPrefix(weekday: weekday, day: nil, month: nil, year: nil, relative: nil, rest: trimmed(rest))
    }

    private static func trimmed(_ text: String) -> String {
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " ,:;-\u{2013}\u{2022}|"))
    }

    static func read(_ lines: [OCRTextLine], options: ScheduleParseOptions) -> ScheduleParseResult? {
        let calendar: Calendar = options.calendar
        let near: Date = calendar.startOfDay(for: options.referenceDate)
        let sorted: [OCRTextLine] = lines.sorted { $0.midY < $1.midY }

        var titleStart: Date? = nil
        for line in sorted {
            if let title = ScheduleTextParser.parseWeekTitle(line.text) {
                titleStart = ScheduleTextParser.resolveDay(day: title.day, month: title.startMonth, year: title.year,
                                                           near: near, calendar: calendar)
                break
            }
            if let week = ScheduleTextParser.numberedWeek(in: line.text, calendar: calendar) {
                titleStart = week
                break
            }
        }
        let monthTitle: Date? = ScheduleContext.monthTitle(sorted, near: near, calendar: calendar)
        let reference: Date = titleStart ?? monthTitle ?? near
        let toMonday: Int = 7 - ScheduleTextParser.weekdayIndex(near, calendar) + 7 * options.guessedWeekOffset
        let nextMonday: Date = calendar.date(byAdding: .day, value: toMonday, to: near) ?? near

        var anchors: [Anchor] = []
        var contents: [OCRTextLine] = []
        for line in sorted {
            if ScheduleTextParser.parseWeekTitle(line.text) != nil { continue }
            guard let prefix = dayPrefix(line.text) else {
                contents.append(line)
                continue
            }
            var date: Date? = nil
            var isGuessed: Bool = false
            if let offset = prefix.relative {
                date = calendar.date(byAdding: .day, value: offset, to: near)
                isGuessed = true
            } else if let day = prefix.day {
                if let weekday = prefix.weekday, prefix.year == nil {
                    date = ScheduleTextParser.searchDate(day: day, month: prefix.month, weekday: weekday, anchor: reference, calendar: calendar)
                }
                if date == nil {
                    let month: Int? = prefix.month ?? monthTitle.map { calendar.component(.month, from: $0) }
                    date = ScheduleTextParser.resolveDay(day: day, month: month, year: prefix.year, near: anchors.last?.day ?? reference,
                                                         calendar: calendar)
                    isGuessed = prefix.weekday != nil && prefix.month == nil
                }
            } else if let weekday = prefix.weekday {
                isGuessed = titleStart == nil
                date = ScheduleTextParser.firstDate(onOrAfter: titleStart ?? nextMonday, weekday: weekday, calendar: calendar)
            }
            guard let found = date else {
                contents.append(line)
                continue
            }
            anchors.append(Anchor(day: found, line: line, isGuessed: isGuessed))
            if !prefix.rest.isEmpty {
                contents.append(OCRTextLine(text: prefix.rest, minX: line.minX + line.width * 0.5, minY: line.minY,
                                            width: line.width * 0.5, height: line.height, confidence: line.confidence))
            }
        }
        if anchors.isEmpty { return nil }

        var blocks: [Int: [OCRTextLine]] = [:]
        for line in contents {
            var best: Int? = nil
            var rowGap: Double = Double.infinity
            for index in anchors.indices {
                let anchor: OCRTextLine = anchors[index].line
                // Même rangée : dans la hauteur du jour, ou à moins d'une ligne si la photo penche un peu.
                let isInside: Bool = line.midY >= anchor.minY && line.midY <= anchor.minY + anchor.height
                let gap: Double = isInside ? 0 : abs(line.midY - anchor.midY)
                if line.midX > anchor.midX && gap <= 0.9 * line.height && gap < rowGap {
                    rowGap = gap
                    best = index
                }
            }
            if best == nil { best = anchors.lastIndex(where: { $0.line.midY < line.midY }) }
            if let index = best { blocks[index, default: []].append(line) }
        }

        // Planning d'équipe par jour : ton nom est écrit à côté de tes heures.
        func isMine(_ line: OCRTextLine) -> Bool {
            return ScheduleTextParser.nameScore(rowName: line.text, variants: options.names) >= 0.8
        }
        let isTeam: Bool = blocks.values.contains { $0.contains(where: isMine) }
            && blocks.values.contains { ScheduleContext.overlaps(ScheduleContext.dayContent($0).ranges.map { $0.range }) }

        var shifts: [ParsedShift] = []
        var rest: [ParsedRestDay] = []
        var isGuessed: Bool = false
        var ambiguous: Int = 0
        for (index, group) in blocks {
            let anchor: Anchor = anchors[index]
            var own: [OCRTextLine] = group.sorted { a, b in
                abs(a.midY - b.midY) > a.height * 0.9 ? a.midY < b.midY : a.midX < b.midX
            }
            if isTeam {
                guard let name = own.first(where: isMine) else { continue }
                let timed: [OCRTextLine] = own.filter { !ScheduleContext.dayContent([$0]).ranges.isEmpty }
                let sameRow: [OCRTextLine] = timed.filter { abs($0.midY - name.midY) <= name.height * 0.9 }
                let below: [OCRTextLine] = timed.filter { $0.midY > name.midY && $0.midY - name.midY <= name.height * 2.5 }
                own = sameRow.isEmpty ? Array(below.prefix(1)) : sameRow
            }
            let content = ScheduleContext.dayContent(own)
            if ScheduleContext.overlaps(content.ranges.map { $0.range }) { ambiguous += 1; continue }
            for item in content.ranges {
                var confidence: Double = item.line.confidence
                var reason: String? = nil
                if anchor.isGuessed {
                    confidence = min(confidence, 0.5)
                    reason = "Les dates ne sont pas sur la photo, vérifie le jour."
                    isGuessed = true
                } else if content.isPaired {
                    confidence = min(confidence, 0.8)
                    reason = "Début et fin lus séparément, vérifie."
                }
                let shift: ParsedShift = ScheduleContext.shift(item.range, day: anchor.day, confidence: confidence,
                                                               reason: reason, text: item.line.text)
                if !shifts.contains(where: { $0.day == shift.day && $0.startMinutes == shift.startMinutes && $0.endMinutes == shift.endMinutes }) {
                    shifts.append(shift)
                }
            }
            if content.ranges.isEmpty, let kind = content.rest { rest.append(ParsedRestDay(day: anchor.day, kind: kind)) }
        }
        // Plusieurs personnes et pas de nom reconnu : on ne choisit pas à ta place.
        if shifts.isEmpty || ambiguous > 0 { return nil }
        var warnings: [String] = []
        if isGuessed && options.guessedWeekOffset == 0 { warnings.append("Je n'ai pas trouvé les dates sur la photo, j'ai pris la semaine du prochain lundi.") }
        return ScheduleContext.personal(shifts: shifts, rest: rest, unreadable: [], warnings: warnings, guessed: isGuessed,
                                        lines: lines, calendar: calendar)
    }
}
