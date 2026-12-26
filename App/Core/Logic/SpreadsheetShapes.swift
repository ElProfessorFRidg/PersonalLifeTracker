import Foundation

/// Tableaux d'équipe rangés autrement : dates sans le nom du jour, « Lundi début » en une case, gens en colonnes. Pur.
extension SpreadsheetSheet {
    /// La même feuille dans la forme que le lecteur connaît : les gens en rangées, les jours en colonnes.
    func prepared(now: Date, calendar: Calendar) -> SpreadsheetSheet {
        return namingDays(now: now, calendar: calendar).splittingHeaders.peopleInRows.joiningHalves.joiningHours
    }

    private func replacing(_ change: (Cell) -> String?) -> SpreadsheetSheet {
        var result: SpreadsheetSheet = self
        result.cells = cells.map { (cell: Cell) -> Cell in
            return change(cell).map { Cell(text: $0, row: cell.row, column: cell.column, lastRow: cell.lastRow, lastColumn: cell.lastColumn) } ?? cell
        }
        return result
    }

    /// « 18/01/2027 » ou « 18/01 » en tête devient « lundi 18/01 ». Au moins deux jours qui se suivent, sinon ce sont peut-être des heures.
    private func namingDays(now: Date, calendar: Calendar) -> SpreadsheetSheet {
        func day(_ cell: Cell) -> Date? {
            guard cell.text.count <= 10, cell.text.contains(where: { "/-.".contains($0) }) else { return nil }
            return EchCSVReader.parseDay(cell.text, calendar: calendar, now: now)
        }
        func follows(_ line: [Cell]) -> Bool {
            let days: [Date] = line.compactMap { day($0) }
            return zip(days, days.dropFirst()).contains { calendar.dateComponents([.day], from: $0.0, to: $0.1).day == 1 }
        }
        let rows: [Int: [Cell]] = Dictionary(grouping: cells, by: { $0.row })
        let columns: [Int: [Cell]] = Dictionary(grouping: cells, by: { $0.column })
        let first: Int? = rows.keys.sorted().first { follows((rows[$0] ?? []).sorted { $0.column < $1.column }) }
        let side: Int? = first == nil ? columns.keys.min().flatMap { (one: Int) -> Int? in follows((columns[one] ?? []).sorted { $0.row < $1.row }) ? one : nil } : nil
        if first == nil && side == nil { return self }
        return replacing { (cell: Cell) -> String? in
            guard cell.row == first || cell.column == side, let found = day(cell) else { return nil }
            let name: String = DonneesText.weekdays[calendar.component(.weekday, from: found) - 1]
            return "\(name) \(calendar.component(.day, from: found))/\(calendar.component(.month, from: found))"
        }
    }

    /// « Lundi début », « Lundi fin » : le jour au-dessus, « Début » et « Fin » sur une rangée à part.
    private var splittingHeaders: SpreadsheetSheet {
        func parts(_ text: String) -> (day: String, word: String)? {
            let words: [String] = text.split(separator: " ").map { String($0) }
            guard words.count >= 2, let last = words.last, SpreadsheetSheet.isHourWord(last) else { return nil }
            let day: String = words.dropLast().filter { !["-", ":", "–"].contains($0) }.joined(separator: " ")
            return ScheduleTextParser.parseDayHeader(day) == nil ? nil : (day, last)
        }
        let rows: [Int: [Cell]] = Dictionary(grouping: cells, by: { $0.row })
        guard let header = rows.keys.sorted().first(where: { (rows[$0] ?? []).filter { parts($0.text) != nil }.count >= 4 }) else { return self }
        var result: SpreadsheetSheet = SpreadsheetSheet(name: name)
        var named: Set<String> = []
        for cell in cells.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }) {
            if cell.row == header, let found = parts(cell.text) {
                if named.insert(DonneesText.fold(found.day)).inserted {
                    result.cells.append(Cell(text: found.day, row: header, column: cell.column, lastRow: header, lastColumn: cell.column + 1))
                }
                result.cells.append(Cell(text: found.word, row: header + 1, column: cell.column, lastRow: header + 1, lastColumn: cell.column))
            } else {
                let shift: Int = cell.row > header ? 1 : 0
                result.cells.append(Cell(text: cell.text, row: cell.row + shift, column: cell.column, lastRow: cell.lastRow + shift, lastColumn: cell.lastColumn))
            }
        }
        return result
    }

    /// Les jours en rangées et les gens en colonnes : la feuille est tournée.
    private var peopleInRows: SpreadsheetSheet {
        guard let side = cells.map({ $0.column }).min() else { return self }
        let days: [Cell] = cells.filter { $0.column == side && ScheduleTextParser.parseDayHeader($0.text) != nil }
        guard days.count >= 2, let firstDay = days.map({ $0.row }).min() else { return self }
        // Les noms sont juste au-dessus du premier jour.
        guard let header = cells.filter({ $0.row < firstDay }).map({ $0.row }).max() else { return self }
        let people: [Cell] = cells.filter { $0.row == header && $0.column > side }
        let dayRows: Set<Int> = Set(days.map { $0.row })
        guard people.count >= 2, people.allSatisfy({ SpreadsheetSheet.isPerson($0.text) }) else { return self }
        // Des horaires sous deux personnes au moins : sinon ce sont d'autres colonnes, « Poste », « Lieu ».
        let timed: Set<Int> = Set(cells.filter { dayRows.contains($0.row) && !ScheduleTextParser.parseRanges(in: $0.text).isEmpty }.map { $0.column })
        guard people.filter({ timed.contains($0.column) }).count >= 2 else { return self }
        var result: SpreadsheetSheet = SpreadsheetSheet(name: name)
        result.cells = cells.filter { $0.row >= header }.map { (cell: Cell) -> Cell in
            Cell(text: cell.text, row: cell.column, column: cell.row, lastRow: cell.lastColumn, lastColumn: cell.lastRow)
        }
        return result
    }

    private static let halves: Set<String> = ["matin", "matinee", "am", "midi", "apres-midi", "apres midi", "aprem", "pm", "soir", "soiree"]

    /// « Matin » et « Après-midi » sous chaque jour : le jour couvre ses deux colonnes, même sans fusion dans le fichier.
    private var joiningHalves: SpreadsheetSheet {
        let labels: [Cell] = cells.filter { SpreadsheetSheet.halves.contains(DonneesText.fold($0.text).trimmingCharacters(in: .whitespaces)) }
        guard let row = Dictionary(grouping: labels, by: { $0.row }).filter({ $0.value.count >= 4 }).keys.min(),
              cells.filter({ $0.row == row }).allSatisfy({ labels.contains($0) }) else { return self }
        let above: [Cell] = cells.filter { $0.row < row && ScheduleTextParser.parseDayHeader($0.text) != nil }
        guard let header = above.map({ $0.row }).max() else { return self }
        let days: [Int] = above.filter { $0.row == header }.map { $0.column }.sorted()
        let last: Int = labels.filter { $0.row == row }.map { $0.column }.max() ?? 0
        guard days.count >= 2 else { return self }
        var result: SpreadsheetSheet = SpreadsheetSheet(name: name)
        for cell in cells where cell.row != row {
            var kept: Cell = cell
            if cell.row == header, days.contains(cell.column) {
                kept.lastColumn = max(cell.lastColumn, (days.first { $0 > cell.column }.map { $0 - 1 }) ?? last)
            }
            result.cells.append(kept)
        }
        return result
    }

    /// Un nom : des lettres, sans être un jour, une heure ni un titre de colonne.
    private static func isPerson(_ text: String) -> Bool {
        let folded: String = DonneesText.fold(text).trimmingCharacters(in: .whitespaces)
        return folded.count >= 2 && folded.count <= 30 && folded.contains(where: { $0.isLetter }) && !folded.contains(where: { $0.isNumber })
            && ScheduleTextParser.parseDayHeader(text) == nil && !isHourWord(text) && !EchCSVReader.isTitle(folded)
    }
}
