import Foundation

extension SpreadsheetSheet {
    /// Un .csv vu comme une feuille : l'équipe en rangées et les jours en colonnes se lisent alors comme dans Excel.
    init(csv text: String) {
        self.init(name: "")
        let separator: Character = [";", "\t", ","].max { (a: Character, b: Character) -> Bool in
            return text.prefix(4_000).filter { $0 == a }.count < text.prefix(4_000).filter { $0 == b }.count
        } ?? ";"
        var row: Int = 1
        var column: Int = 1
        var field: String = ""
        var isQuoted: Bool = false
        func close() {
            let value: String = field.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty && column <= SpreadsheetReader.columnLimit {
                cells.append(Cell(text: value, row: row, column: column, lastRow: row, lastColumn: column))
            }
            field = ""
        }
        for ch in text {
            if ch == "\"" {
                isQuoted.toggle()
            } else if !isQuoted && ch == separator {
                close()
                column += 1
            } else if !isQuoted && ch.isNewline {
                close()
                row += 1
                column = 1
                if row > SpreadsheetReader.rowLimit { return }
            } else {
                field.append(ch)
            }
        }
        close()
    }

    private static let startWords: Set<String> = ["debut", "arrivee", "entree", "de", "deb", "prise", "embauche", "start"]
    private static let endWords: Set<String> = ["fin", "depart", "sortie", "a", "debauche", "end"]

    static func isHourWord(_ text: String) -> Bool {
        let word: String = DonneesText.fold(text).trimmingCharacters(in: CharacterSet(charactersIn: " .:"))
        return startWords.contains(word) || endWords.contains(word)
    }

    /// « Début » et « Fin » dans deux colonnes pour chaque jour : une seule case « 13:00-20:00 » sous son jour, comme sur un tableau simple.
    var joiningHours: SpreadsheetSheet {
        let rows: [Int: [Cell]] = Dictionary(grouping: cells, by: { $0.row })
        for row in rows.keys.sorted() {
            var words: [(column: Int, isStart: Bool)] = []
            for cell in (rows[row] ?? []).sorted(by: { $0.column < $1.column }) {
                let word: String = DonneesText.fold(cell.text).trimmingCharacters(in: CharacterSet(charactersIn: " .:"))
                if SpreadsheetSheet.startWords.contains(word) {
                    words.append((cell.column, true))
                } else if SpreadsheetSheet.endWords.contains(word) {
                    words.append((cell.column, false))
                }
            }
            var ends: [Int: Int] = [:]
            for (word, next) in zip(words, words.dropFirst()) where word.isStart && !next.isStart { ends[word.column] = next.column }
            if ends.count >= 2 { return joining(ends, wordsRow: row) }
        }
        return self
    }

    private func joining(_ ends: [Int: Int], wordsRow: Int) -> SpreadsheetSheet {
        var result: SpreadsheetSheet = SpreadsheetSheet(name: name)
        let days: [Cell] = cells.filter { $0.row < wordsRow && ScheduleTextParser.parseDayHeader($0.text) != nil }
        let headerRow: Int? = days.map { $0.row }.max()
        let headers: [Int] = days.filter { $0.row == headerRow }.map { $0.column }.sorted()
        let width: Int = zip(headers, headers.dropFirst()).map { $0.1 - $0.0 }.min() ?? 2
        let endColumns: Set<Int> = Set(ends.values)
        // Fins par rangée et colonne, retirées une fois jointes à leur début. Seule, une fin reste à relire.
        var closing: [Int: [Int: String]] = [:]
        for cell in cells where cell.row > wordsRow && endColumns.contains(cell.column) { closing[cell.row, default: [:]][cell.column] = cell.text }
        for cell in cells where cell.row != wordsRow {
            var kept: Cell = cell
            if cell.row == headerRow && headers.contains(cell.column) {
                kept.lastColumn = max(cell.lastColumn, cell.column + width - 1)
            } else if cell.row > wordsRow, let end = ends[cell.column] {
                kept.lastColumn = max(cell.lastColumn, end)
                if let closed = closing[cell.row]?[end], ScheduleTextParser.typedClock(cell.text) != nil, ScheduleTextParser.typedClock(closed) != nil {
                    kept = Cell(text: cell.text + "-" + closed, row: cell.row, column: cell.column, lastRow: cell.lastRow, lastColumn: end)
                    closing[cell.row]?[end] = nil
                }
            } else if cell.row > wordsRow && endColumns.contains(cell.column) && closing[cell.row]?[cell.column] == nil {
                continue
            }
            result.cells.append(kept)
        }
        return result
    }
}

/// Ce qu'une feuille dit de ton planning : un tableau (équipe ou semaine), ou une liste de créneaux. Pur.
enum SpreadsheetPlanning {
    enum Reading {
        case table(ScheduleParseResult)
        case list(EchICSReader.Result)
    }

    /// Les cases vues par le lecteur de photo.
    static func lines(_ sheet: SpreadsheetSheet, now: Date, calendar: Calendar) -> [OCRTextLine] { return sheet.prepared(now: now, calendar: calendar).lines }

    static func read(_ sheet: SpreadsheetSheet, names: [String], now: Date, calendar: Calendar, codes: [String: [ShiftTimeRange]] = [:]) -> Reading {
        var options: ScheduleParseOptions = ScheduleParseOptions(names: names, referenceDate: now, calendar: calendar)
        options.codes = codes
        let table: ScheduleParseResult = ScheduleReader.read(lines: lines(sheet, now: now, calendar: calendar), options: options)
        var list: EchICSReader.Result = EchCSVReader.read(sheet.csv, calendar: calendar, now: now, names: names)
        // Une liste garde souvent toute l'année : cette semaine et la suite suffisent, s'il y en a.
        let from: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let next: [EchImported] = list.events.filter { $0.end > from }
        if !next.isEmpty { list.events = next }
        // Une ligne par créneau : la liste retrouve aussi les noms, le tableau non.
        if !list.people.isEmpty || list.isMine { return .list(list) }
        if table.rowNames.count >= 2 || table.shifts.count >= list.events.count { return .table(table) }
        return .list(list)
    }

    /// Plusieurs personnes en rangées : il faut choisir sa ligne.
    static func isTeamTable(_ sheet: SpreadsheetSheet, names: [String], now: Date, calendar: Calendar) -> Bool {
        if case .table(let table) = read(sheet, names: names, now: now, calendar: calendar) { return table.rowNames.count >= 2 }
        return false
    }

    /// Feuilles à relire, de la plus proche à la plus lointaine : celles qui parlent d'aujourd'hui ou de la suite.
    /// Un classeur garde souvent toute l'année : les semaines passées ne servent que s'il n'y a rien d'autre.
    static func useful(_ sheets: [SpreadsheetSheet], names: [String], now: Date, calendar: Calendar) -> [SpreadsheetSheet] {
        let today: Date = calendar.startOfDay(for: now)
        var dated: [(sheet: SpreadsheetSheet, start: Date, end: Date)] = []
        for sheet in sheets.prefix(80) {
            switch read(sheet, names: names, now: now, calendar: calendar) {
            case .table(let table):
                if table.failure == .noText || table.failure == .noHeader { continue }
                let days: [Date] = table.shifts.map { $0.day } + table.restDays.map { $0.day } + table.unreadable.map { $0.day }
                let week: Date? = table.weekStart
                guard let start = days.min() ?? week else { continue }
                let last: Date = days.max() ?? start
                dated.append((sheet, start, max(last, week.flatMap { calendar.date(byAdding: .day, value: 6, to: $0) } ?? last)))
            case .list(let list):
                if let start = list.events.map({ $0.start }).min(), let end = list.events.map({ $0.end }).max() {
                    dated.append((sheet, start, end))
                } else if !list.people.isEmpty {
                    dated.append((sheet, today, today))
                }
            }
        }
        let next = dated.filter { $0.end >= today }
        return (next.isEmpty ? dated.sorted { $0.start > $1.start } : next.sorted { $0.start < $1.start }).map { $0.sheet }
    }
}
