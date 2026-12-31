import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Une feuille d'un classeur Excel : ses cases, telles qu'on les voit.
struct SpreadsheetSheet: Equatable {
    struct Cell: Equatable {
        let text: String
        let row: Int
        let column: Int
        /// Case fusionnée : dernière rangée et dernière colonne couvertes.
        var lastRow: Int
        var lastColumn: Int
    }

    let name: String
    var cells: [Cell] = []

    /// Les cases comme si on avait lu une photo parfaite de la feuille : même lecteur de planning ensuite.
    var lines: [OCRTextLine] {
        guard let columns = cells.map({ $0.lastColumn }).max(), let rows = cells.map({ $0.lastRow }).max(),
              let left = cells.map({ $0.column }).min(), let top = cells.map({ $0.row }).min() else { return [] }
        let w: Double = 0.96 / Double(columns - left + 1)
        let h: Double = 0.96 / Double(rows - top + 1)
        return cells.flatMap { (cell: Cell) -> [OCRTextLine] in
            let parts: [String] = cell.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let x: Double = 0.02 + Double(cell.column - left) * w
            let y: Double = 0.02 + Double(cell.row - top) * h
            let width: Double = Double(cell.lastColumn - cell.column + 1) * w
            let height: Double = Double(cell.lastRow - cell.row + 1) * h
            let slice: Double = height / Double(max(1, parts.count))
            let tall: Double = min(slice, h) * 0.6
            return parts.enumerated().map { (index: Int, text: String) -> OCRTextLine in
                return OCRTextLine(text: text, minX: x + width * 0.1, minY: y + slice * (Double(index) + 0.5) - tall / 2, width: width * 0.8, height: tall)
            }
        }
    }

    /// Les mêmes cases en lignes « a;b;c », pour un tableau qui est une liste.
    var csv: String {
        let rows: [Int: [Cell]] = Dictionary(grouping: cells, by: { $0.row })
        return rows.keys.sorted().map { (row: Int) -> String in
            return (rows[row] ?? []).sorted { $0.column < $1.column }
                .map { $0.text.replacingOccurrences(of: "(\\d),(\\d)", with: "$1.$2", options: .regularExpression)
                    .replacingOccurrences(of: "[;,\t\n]", with: " ", options: .regularExpression) }.joined(separator: ";")
        }.joined(separator: "\n")
    }
}

/// Classeur .xlsx (Excel, Google Sheets, LibreOffice) lu sans dépendance. Pur.
enum SpreadsheetReader {
    static let rowLimit: Int = 600
    static let columnLimit: Int = 80

    static func sheets(_ data: Data) -> [SpreadsheetSheet] {
        guard let zip = ZipArchiveReader(data), let workbook = zip.data("xl/workbook.xml").flatMap({ XMLTree.parse($0) }) else { return [] }
        var targets: [String: String] = [:]
        for item in zip.data("xl/_rels/workbook.xml.rels").flatMap({ XMLTree.parse($0) })?.all("Relationship") ?? [] {
            if let id = item.attributes["Id"], let target = item.attributes["Target"] { targets[id] = target }
        }
        let strings: [String] = (zip.data("xl/sharedStrings.xml").flatMap { XMLTree.parse($0) }?.all("si") ?? []).map { text($0) }
        let formats: [Format] = self.formats(zip.data("xl/styles.xml").flatMap { XMLTree.parse($0) })
        let flag: String? = workbook.all("workbookPr").first?.attributes["date1904"]
        let is1904: Bool = flag == "1" || flag == "true"
        var result: [SpreadsheetSheet] = []
        for item in workbook.all("sheet") where (item.attributes["state"] ?? "visible") == "visible" {
            guard let target = item.attributes["r:id"].flatMap({ targets[$0] }) else { continue }
            let path: String = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            guard let root = zip.data(path).flatMap({ XMLTree.parse($0) }) else { continue }
            var sheet: SpreadsheetSheet = SpreadsheetSheet(name: item.attributes["name"] ?? "")
            sheet.cells = cells(root, strings: strings, formats: formats, is1904: is1904)
            if !sheet.cells.isEmpty { result.append(sheet) }
        }
        return result
    }

    // MARK: Cases

    private static func cells(_ root: XMLTree, strings: [String], formats: [Format], is1904: Bool) -> [SpreadsheetSheet.Cell] {
        var spans: [String: (row: Int, column: Int)] = [:]
        for merge in root.all("mergeCell") {
            let ends: [String] = (merge.attributes["ref"] ?? "").components(separatedBy: ":")
            if ends.count == 2, let last = position(ends[1]) { spans[ends[0]] = last }
        }
        var list: [SpreadsheetSheet.Cell] = []
        var row: Int = 0
        for line in root.all("row") {
            row = line.attributes["r"].flatMap { Int($0) } ?? row + 1
            if row > rowLimit { break }
            if line.attributes["hidden"] == "1" { continue }
            var column: Int = 0
            for c in line.children where c.name == "c" {
                column = c.attributes["r"].flatMap { position($0)?.column } ?? column + 1
                if column > columnLimit { break }
                guard let shown = value(c, strings: strings, formats: formats, is1904: is1904) else { continue }
                let end = c.attributes["r"].flatMap { spans[$0] }
                list.append(SpreadsheetSheet.Cell(text: shown, row: row, column: column, lastRow: min(end?.row ?? row, rowLimit),
                                                  lastColumn: min(end?.column ?? column, columnLimit)))
            }
        }
        return list
    }

    /// « AB12 » : colonne 28, rangée 12.
    private static func position(_ reference: String) -> (row: Int, column: Int)? {
        var column: Int = 0
        var digits: String = ""
        for ch in reference.unicodeScalars where ch != "$" {
            if ch.value >= 65 && ch.value <= 90 { column = column * 26 + Int(ch.value) - 64 } else { digits.unicodeScalars.append(ch) }
        }
        guard column > 0, column < 20_000, let row = Int(digits), row > 0 else { return nil }
        return (row, column)
    }

    private static func text(_ node: XMLTree) -> String {
        // Les annotations phonétiques (rPh) ne sont pas affichées.
        return node.children.filter { $0.name != "rPh" }.map { $0.name == "t" ? $0.text : text($0) }.joined()
    }

    private static func value(_ c: XMLTree, strings: [String], formats: [Format], is1904: Bool) -> String? {
        let raw: String = c.children.first(where: { $0.name == "v" })?.text ?? ""
        switch c.attributes["t"] ?? "n" {
        case "s":
            guard let index = Int(raw), strings.indices.contains(index) else { return nil }
            return clean(strings[index])
        case "inlineStr":
            return c.children.first(where: { $0.name == "is" }).flatMap { clean(text($0)) }
        case "str", "d":
            return clean(raw)
        case "b", "e":
            return nil
        default:
            guard let number = Double(raw), number.isFinite, abs(number) < 10_000_000 else { return nil }
            let style: Int = Int(c.attributes["s"] ?? "") ?? 0
            return show(number, format: formats.indices.contains(style) ? formats[style] : .plain, is1904: is1904)
        }
    }

    private static func clean(_ text: String) -> String? {
        let t: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    // MARK: Formats

    enum Format: Equatable {
        case plain, date, month, time, dateTime, duration
    }

    private static func formats(_ styles: XMLTree?) -> [Format] {
        guard let styles = styles else { return [] }
        var custom: [Int: String] = [:]
        for item in styles.all("numFmt") {
            if let id = item.attributes["numFmtId"].flatMap({ Int($0) }) { custom[id] = item.attributes["formatCode"] ?? "" }
        }
        return (styles.all("cellXfs").first?.children ?? []).filter { $0.name == "xf" }.map { (xf: XMLTree) -> Format in
            let id: Int = Int(xf.attributes["numFmtId"] ?? "") ?? 0
            if let code = custom[id] { return format(code) }
            switch id {
            case 14, 15, 16, 27...31, 36, 50...58: return .date
            case 17: return .month
            case 18...21, 32...35, 45, 47: return .time
            case 22: return .dateTime
            case 46: return .duration
            default: return .plain
            }
        }
    }

    static func format(_ code: String) -> Format {
        var bare: String = ""
        var isQuoted: Bool = false
        var isEscaped: Bool = false
        for ch in code.lowercased() {
            if isEscaped { isEscaped = false; continue }
            if ch == "\\" || ch == "_" || ch == "*" { isEscaped = true; continue }
            if ch == "\"" { isQuoted.toggle(); continue }
            if !isQuoted { bare.append(ch) }
        }
        if bare.contains("[h]") || bare.contains("[hh]") { return .duration }
        // « [$-40C]jj/mm » : la langue, pas un format.
        bare = bare.replacingOccurrences(of: "\\[[^\\]]*\\]", with: "", options: .regularExpression)
        if bare.contains("general") || bare.contains("standard") { return .plain }
        let hasHour: Bool = bare.contains("h")
        let hasDay: Bool = bare.contains("d") || bare.contains("j")
        if hasDay { return hasHour ? .dateTime : .date }
        if hasHour { return .time }
        return bare.contains("m") && (bare.contains("y") || bare.contains("a") || bare.contains("mmm")) ? .month : .plain
    }

    private static let calendar: Calendar = {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }()

    private static func show(_ number: Double, format: Format, is1904: Bool) -> String? {
        let minutes: Int = Int((number * 1440).rounded())
        switch format {
        case .plain:
            let rounded: Double = (number * 10_000).rounded() / 10_000
            return rounded == rounded.rounded() ? "\(Int(rounded))" : "\(rounded)".replacingOccurrences(of: ".", with: ",")
        case .duration:
            return two(minutes / 60) + ":" + two(abs(minutes % 60))
        case .time:
            let part: Int = ((minutes % 1440) + 1440) % 1440
            // Une case d'heure vide mise en forme vaut souvent 0 : minuit se lit alors quand même, comme à l'écran.
            return two(part / 60) + ":" + two(part % 60)
        case .date, .month, .dateTime:
            var base: DateComponents = DateComponents()
            base.year = is1904 ? 1904 : 1899
            base.month = is1904 ? 1 : 12
            base.day = is1904 ? 1 : 30
            guard number >= 1, let origin = calendar.date(from: base),
                  let day = calendar.date(byAdding: .day, value: Int(number.rounded(.down)), to: origin) else { return nil }
            let c: DateComponents = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            if format == .month { return "\(DonneesText.months[(c.month ?? 1) - 1]) \(c.year ?? 0)" }
            let name: String = DonneesText.weekdays[(c.weekday ?? 1) - 1]
            let date: String = "\(name) \(two(c.day ?? 0))/\(two(c.month ?? 0))/\(c.year ?? 0)"
            let part: Int = minutes % 1440
            return format == .dateTime && part > 0 ? date + " " + two(part / 60) + ":" + two(part % 60) : date
        }
    }

    private static func two(_ n: Int) -> String { return n < 10 && n >= 0 ? "0\(n)" : "\(n)" }
}

/// Petit arbre XML : nom, attributs, enfants, texte.
final class XMLTree {
    let name: String
    let attributes: [String: String]
    fileprivate(set) var children: [XMLTree] = []
    fileprivate(set) var text: String = ""

    fileprivate init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    static func parse(_ data: Data) -> XMLTree? {
        let builder: XMLTreeBuilder = XMLTreeBuilder()
        let parser: XMLParser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        return parser.parse() ? builder.root : nil
    }

    /// Tous les éléments de ce nom, dans l'ordre du fichier.
    func all(_ wanted: String) -> [XMLTree] {
        return children.flatMap { (child: XMLTree) -> [XMLTree] in (child.name == wanted ? [child] : []) + child.all(wanted) }
    }
}

private final class XMLTreeBuilder: NSObject, XMLParserDelegate {
    var root: XMLTree?
    private var stack: [XMLTree] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        // Certains outils écrivent « x:row » : le préfixe ne change rien au sens.
        let name: String = elementName.components(separatedBy: ":").last ?? elementName
        let node: XMLTree = XMLTree(name: name, attributes: attributeDict)
        if let parent = stack.last { parent.children.append(node) } else { root = node }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if !stack.isEmpty { stack.removeLast() }
    }
}
