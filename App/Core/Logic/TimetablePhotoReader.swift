import Foundation

/// Un cours lu sur une photo. `isSure` : ses bords ou ses heures écrites ont été trouvés, pas devinés.
struct TimetablePhotoCourse: Equatable, Identifiable {
    var course: SchoolCourse
    var isSure: Bool
    var id: UUID { return course.id }
}

/// Emploi du temps lu sur une photo ou une capture (Pronote, EcoleDirecte, feuille du lycée) :
/// grille avec les jours en haut ou à gauche, ou liste d'une journée. Pur : Foundation seulement.
/// Les positions des textes et l'image sont dans le même repère : 0 à 1, origine en haut à gauche.
enum TimetablePhotoReader {
    private struct Box {
        var minX: Double
        var minY: Double
        var maxX: Double
        var maxY: Double

        init(_ line: OCRTextLine) {
            minX = line.minX
            minY = line.minY
            maxX = line.minX + line.width
            maxY = line.minY + line.height
        }

        var midX: Double { return (minX + maxX) / 2 }
        var midY: Double { return (minY + maxY) / 2 }

        mutating func add(_ other: Box) {
            minX = min(minX, other.minX)
            minY = min(minY, other.minY)
            maxX = max(maxX, other.maxX)
            maxY = max(maxY, other.maxY)
        }
    }

    private struct Item {
        let text: String
        let box: Box
    }

    private struct Header {
        let day: Int
        let x: Double
        let y: Double
        let height: Double
    }

    /// Un point de la règle des heures : position sur l'image, minutes depuis minuit.
    private struct Mark {
        let position: Double
        let minutes: Int
    }

    private struct Cell {
        var items: [Item]
        var extent: ClosedRange<Double>?
    }

    static func read(lines: [OCRTextLine], pixels: PixelGrid? = nil) -> [TimetablePhotoCourse] {
        let items: [Item] = lines.compactMap { (line: OCRTextLine) -> Item? in
            let text: String = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty || line.width <= 0 || line.height <= 0 ? nil : Item(text: text, box: Box(line))
        }
        let headers: [Header] = items.flatMap { self.headers($0) }
        let columns: [Header] = aligned(headers, by: { $0.y })
        let rows: [Header] = aligned(headers, by: { $0.x })
        let pageWeek: String = items.compactMap { letterOfPage($0.text) }.first ?? "all"
        var found: [TimetablePhotoCourse] = []
        if columns.count >= 2 && columns.count >= rows.count {
            found = grid(items, days: columns, isVertical: true, pixels: pixels)
        } else if rows.count >= 2 {
            found = grid(items, days: rows, isVertical: false, pixels: pixels)
            if found.isEmpty { found = stackedDays(items, days: rows) }
        } else if let only = headers.first {
            found = list(items.filter { $0.box.minY > only.y }, day: only.day)
        }
        var seen: Set<String> = []
        return found.compactMap { (item: TimetablePhotoCourse) -> TimetablePhotoCourse? in
            var next: TimetablePhotoCourse = item
            if next.course.week == "all" { next.course.week = pageWeek }
            let c: SchoolCourse = next.course
            guard SchoolTimetableRules.isValid(subject: c.subject, startMinutes: c.startMinutes, endMinutes: c.endMinutes),
                  seen.insert("\(c.weekday)|\(c.startMinutes)|\(c.endMinutes)|\(c.subject)|\(c.week)").inserted else { return nil }
            return next
        }.sorted {
            ($0.course.weekday, $0.course.startMinutes, $0.course.subject) < ($1.course.weekday, $1.course.startMinutes, $1.course.subject)
        }
    }

    private static let schoolWords: [String] = [
        "mathematiq", "maths", "francais", "anglais", "espagnol", "allemand", "italien", "histoire", "physique", "chimie", "svt",
        "philosophie", "technologie", "eps", "nsi", "latin", "arts plastiques", "musique", "enseignement scientifique", "2i2d", "etlv", "emc"
    ]

    /// Matières qu'aucun rayon de magasin ne porte : deux suffisent.
    private static let clearWords: Set<String> = [
        "mathematiq", "maths", "francais", "anglais", "espagnol", "allemand", "histoire", "physique", "svt", "philosophie", "eps", "nsi", "enseignement scientifique"
    ]

    /// Des jours et au moins trois matières : c'est un emploi du temps, pas un planning de taf.
    static func looksLikeTimetable(_ lines: [OCRTextLine]) -> Bool {
        let words: String = lines.map { " " + folded($0.text) + " " }.joined()
        let subjects: [String] = schoolWords.filter { (word: String) -> Bool in
            // Un sigle court doit être un mot entier : « eps » n'est pas « repos ».
            return words.contains(word.count < 5 ? " " + word + " " : word)
        }
        // « CM Analyse », « TD Algo » : à la fac, le type de cours suffit.
        let lectures: Int = lines.filter { match("^(?:CM|TD|TP|CTD)\\b", $0.text.trimmingCharacters(in: .whitespaces)) != nil }.count
        return (max(subjects.count, lectures) >= 3 || subjects.filter { clearWords.contains($0) }.count >= 2)
            && lines.contains { !headers(Item(text: $0.text, box: Box($0))).isEmpty }
    }

    // MARK: Jours

    private static let dayNames: [String: Int] = [
        "lundi": 1, "lun": 1, "mardi": 2, "mar": 2, "mercredi": 3, "mer": 3, "jeudi": 4, "jeu": 4,
        "vendredi": 5, "ven": 5, "samedi": 6, "sam": 6
    ]

    private static let monthWords: Set<String> = [
        "janvier", "janv", "jan", "fevrier", "fevr", "fev", "mars", "avril", "avr", "mai", "juin", "juillet", "juil",
        "aout", "septembre", "sept", "sep", "octobre", "oct", "novembre", "nov", "decembre", "dec", "le", "er", "aujourd", "hui"
    ]

    static func folded(_ text: String) -> String {
        return text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    /// Une ligne n'est un titre de jour que si le reste n'est qu'une date. Plusieurs jours peuvent être lus d'un coup.
    private static func headers(_ item: Item) -> [Header] {
        let characters: [Character] = Array(folded(item.text))
        var words: [(text: String, start: Int)] = []
        var index: Int = 0
        while index < characters.count {
            guard characters[index].isLetter else { index += 1; continue }
            let start: Int = index
            while index < characters.count && characters[index].isLetter { index += 1 }
            words.append((String(characters[start..<index]), start))
        }
        let days = words.filter { dayNames[$0.text] != nil }
        if days.isEmpty || words.contains(where: { dayNames[$0.text] == nil && !monthWords.contains($0.text) }) { return [] }
        let box: Box = item.box
        let height: Double = box.maxY - box.minY
        if days.count == 1 { return [Header(day: dayNames[days[0].text] ?? 1, x: box.midX, y: box.midY, height: height)] }
        let perCharacter: Double = (box.maxX - box.minX) / Double(characters.count)
        return days.map { (word: (text: String, start: Int)) -> Header in
            let middle: Double = Double(word.start) + Double(word.text.count) / 2
            return Header(day: dayNames[word.text] ?? 1, x: box.minX + middle * perCharacter, y: box.midY, height: height)
        }
    }

    /// Le plus grand groupe de jours différents posés sur une même ligne (ou une même colonne).
    private static func aligned(_ headers: [Header], by position: (Header) -> Double) -> [Header] {
        var best: [Header] = []
        for reference in headers {
            var days: Set<Int> = []
            let group: [Header] = headers.filter { (h: Header) -> Bool in
                return abs(position(h) - position(reference)) < max(0.03, reference.height * 1.6) && days.insert(h.day).inserted
            }
            if group.count > best.count { best = group }
        }
        return best.sorted { $0.day < $1.day }
    }

    // MARK: Heures

    /// Minutes d'une heure seule : « 8h », « 08h00 », « 8:55 ».
    static func clock(_ text: String) -> Int? {
        guard let m = match("^\\s*(\\d{1,2})\\s*[hH:.]\\s*(\\d{2})?\\s*$", text), let hour = Int(m[1]) else { return nil }
        let minute: Int = Int(m[2]) ?? 0
        if m[2].isEmpty && !folded(text).contains("h") { return nil }
        return (6...22).contains(hour) && minute < 60 ? hour * 60 + minute : nil
    }

    /// Heures de début et de fin écrites quelque part dans le texte, et le texte sans elles.
    static func range(_ text: String) -> (start: Int, end: Int, rest: String)? {
        let pattern: String = "(?:de\\s*)?(\\d{1,2})\\s*[hH:]\\s*(\\d{2})?\\s*(?:-|–|—|à|a|>|→|/)\\s*(\\d{1,2})\\s*[hH:]\\s*(\\d{2})?"
        guard let m = match(pattern, text), let h1 = Int(m[1]), let h2 = Int(m[3]) else { return nil }
        let start: Int = h1 * 60 + (Int(m[2]) ?? 0)
        let end: Int = h2 * 60 + (Int(m[4]) ?? 0)
        guard (6...22).contains(h1), h2 <= 23, end > start else { return nil }
        let rest: String = text.replacingOccurrences(of: m[0], with: " ").trimmingCharacters(in: CharacterSet(charactersIn: " :-–,·|"))
        return (start, end, rest)
    }

    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { (i: Int) -> String in
            guard let r = Range(m.range(at: i), in: text) else { return "" }
            return String(text[r])
        }
    }

    /// La règle des heures, sans les lectures qui ne suivent pas les autres.
    private static func ruler(_ items: [Item], isVertical: Bool) -> [Mark] {
        func position(_ item: Item) -> Double { return isVertical ? item.box.midY : item.box.midX }
        var marks: [Mark] = items.compactMap { (item: Item) -> Mark? in clock(item.text).map { Mark(position: position(item), minutes: $0) } }
        let slots = items.compactMap { (item: Item) -> (center: Double, start: Int, end: Int)? in
            guard let r = range(item.text), r.rest.isEmpty else { return nil }
            return (position(item), r.start, r.end)
        }.sorted { $0.center < $1.center }
        // « 8h - 9h » au milieu de sa ligne : les bords sont à mi-chemin des voisines.
        if slots.count >= 2 && slots.count >= marks.count {
            marks = []
            for (i, slot) in slots.enumerated() {
                let before: Double = i > 0 ? (slot.center - slots[i - 1].center) / 2 : (slots[1].center - slot.center) / 2
                let after: Double = i + 1 < slots.count ? (slots[i + 1].center - slot.center) / 2 : before
                marks.append(Mark(position: slot.center - before, minutes: slot.start))
                marks.append(Mark(position: slot.center + after, minutes: slot.end))
            }
        }
        marks.sort { ($0.position, $0.minutes) < ($1.position, $1.minutes) }
        var slopes: [Double] = []
        for i in marks.indices {
            for j in marks.indices where j > i && marks[j].position - marks[i].position > 0.01 {
                slopes.append(Double(marks[j].minutes - marks[i].minutes) / (marks[j].position - marks[i].position))
            }
        }
        guard let slope = median(slopes), slope > 0 else { return [] }
        let base: Double = median(marks.map { Double($0.minutes) - slope * $0.position }) ?? 0
        var kept: [Mark] = []
        for mark in marks where abs(Double(mark.minutes) - slope * mark.position - base) < 45 {
            if let last = kept.last, mark.minutes < last.minutes { continue }
            kept.append(mark)
        }
        return Set(kept.map { $0.minutes }).count >= 2 ? kept : []
    }

    private static func median(_ values: [Double]) -> Double? {
        if values.isEmpty { return nil }
        let sorted: [Double] = values.sorted()
        return sorted[sorted.count / 2]
    }

    private static func minutes(at position: Double, _ marks: [Mark]) -> Double {
        var low: Mark = marks[0]
        var high: Mark = marks[marks.count - 1]
        for mark in marks {
            if mark.position <= position { low = mark } else { high = mark; break }
        }
        // Hors de la règle, on prolonge avec la pente de tout l'ensemble.
        if low.position >= high.position || position < marks[0].position || position > marks[marks.count - 1].position {
            let first: Mark = marks[0]
            let last: Mark = marks[marks.count - 1]
            let slope: Double = Double(last.minutes - first.minutes) / max(0.001, last.position - first.position)
            let near: Mark = position < first.position ? first : last
            return Double(near.minutes) + slope * (position - near.position)
        }
        let share: Double = (position - low.position) / (high.position - low.position)
        return Double(low.minutes) + share * Double(high.minutes - low.minutes)
    }

    /// Une heure de la règle à moins de 10 min gagne, sinon le quart d'heure tout proche, sinon 5 min.
    private static func snapped(_ value: Double, _ marks: [Mark]) -> Int {
        if let near = marks.map({ $0.minutes }).min(by: { abs(Double($0) - value) < abs(Double($1) - value) }), abs(Double(near) - value) <= 10 {
            return near
        }
        let quarter: Int = Int((value / 15).rounded()) * 15
        return abs(Double(quarter) - value) <= 4 ? quarter : Int((value / 5).rounded()) * 5
    }

    // MARK: Grille

    /// `isVertical` : les heures descendent, les jours sont des colonnes. Sinon, les jours sont des lignes.
    private static func grid(_ items: [Item], days: [Header], isVertical: Bool, pixels: PixelGrid?) -> [TimetablePhotoCourse] {
        func across(_ box: Box) -> Double { return isVertical ? box.midX : box.midY }
        func along(_ box: Box) -> Double { return isVertical ? box.midY : box.midX }
        guard let first = days.first, let last = days.last, last.day > first.day else { return [] }
        let start: Double = isVertical ? first.x : first.y
        let size: Double = ((isVertical ? last.x : last.y) - start) / Double(last.day - first.day)
        if size < 0.02 { return [] }
        let headerEdge: Double = days.map { isVertical ? $0.y + $0.height / 2 : $0.x }.max() ?? 0

        // Un jour mal lu en haut se retrouve par sa place ; le samedi ne s'invente pas.
        let known: ClosedRange<Int> = 1...max(5, last.day)
        let outside: [Item] = items.filter { (item: Item) -> Bool in
            let offset: Double = (across(item.box) - start) / size
            return offset < -0.4 || offset > Double(known.upperBound - first.day) + 0.4
                || (offset > Double(last.day - first.day) + 0.4 && clock(item.text) != nil)
        }
        let marks: [Mark] = ruler(outside, isVertical: isVertical)
        if marks.isEmpty && !isVertical { return [] }
        var cells: [(day: Int, cell: Cell)] = []
        for day in known {
            let inside: [Item] = items.filter { (item: Item) -> Bool in
                let offset: Double = (across(item.box) - start) / size + Double(first.day - day)
                return abs(offset) <= 0.5 && along(item.box) > headerEdge && headers(item).isEmpty
                    && !outside.contains(where: { $0.box.minX == item.box.minX && $0.box.minY == item.box.minY })
            }
            cells += split(inside, isVertical: isVertical, columnSize: size, pixels: pixels).map { (day, $0) }
        }
        if marks.isEmpty && !cells.contains(where: { $0.cell.items.contains(where: { range($0.text) != nil }) }) { return [] }
        let offset: Double = labelOffset(cells.compactMap { $0.cell.extent?.lowerBound }, marks)
        return cells.compactMap { course($0.cell, day: $0.day, marks: marks, offset: offset, isVertical: isVertical) }
    }

    /// Les heures sont parfois écrites un peu sous leur trait : le même décalage se voit sur toutes les cases.
    private static func labelOffset(_ tops: [Double], _ marks: [Mark]) -> Double {
        if marks.isEmpty { return 0 }
        let gaps: [Double] = tops.compactMap { (top: Double) -> Double? in
            let value: Double = minutes(at: top, marks)
            guard let near = marks.map({ Double($0.minutes) }).min(by: { abs($0 - value) < abs($1 - value) }) else { return nil }
            return abs(near - value) < 20 ? value - near : nil
        }
        return gaps.count >= 3 ? (median(gaps) ?? 0) : 0
    }

    /// Regroupe les lignes d'une même case, avec ses bords quand l'image les montre.
    private static func split(_ items: [Item], isVertical: Bool, columnSize: Double, pixels: PixelGrid?) -> [Cell] {
        var groups: [[Item]] = []
        for item in items.sorted(by: { ($0.box.minY, $0.box.minX) < ($1.box.minY, $1.box.minX) }) {
            let height: Double = item.box.maxY - item.box.minY
            let index: Int? = groups.lastIndex { (group: [Item]) -> Bool in
                guard var box = group.first?.box else { return false }
                for other in group { box.add(other.box) }
                let overlap: Double = min(box.maxX, item.box.maxX) - max(box.minX, item.box.minX)
                return item.box.minY - box.maxY < height * 0.9 && overlap > 0
            }
            if let index = index { groups[index].append(item) } else { groups.append([item]) }
        }
        var cells: [Cell] = []
        for group in groups {
            guard let pixels = pixels, var box = group.first?.box else {
                cells.append(Cell(items: group, extent: nil))
                continue
            }
            for other in group { box.add(other.box) }
            // Des lignes qui se touchent peuvent venir de deux cases : la case la plus souvent vue prend ses lignes, puis la suivante.
            var candidates: [ClosedRange<Double>] = group.flatMap { edges(of: $0.box, group: box, isVertical: isVertical, pixels: pixels) }
            var rest: [Item] = group
            while !rest.isEmpty {
                guard let extent = mostSeen(candidates) else {
                    cells.append(Cell(items: rest, extent: nil))
                    break
                }
                let inside: (Item) -> Bool = { extent.contains(isVertical ? $0.box.midY : $0.box.midX) }
                let taken: [Item] = rest.filter(inside)
                rest.removeAll(where: inside)
                candidates.removeAll { $0 == extent || ($0.lowerBound < extent.upperBound - 0.004 && $0.upperBound > extent.lowerBound + 0.004) }
                if !taken.isEmpty { cells.append(Cell(items: taken, extent: extent)) }
            }
        }
        return merged(cells, isVertical: isVertical, columnSize: columnSize)
    }

    /// Deux blocs de texte éloignés dans la même case n'en font qu'un.
    private static func merged(_ cells: [Cell], isVertical: Bool, columnSize: Double) -> [Cell] {
        var result: [Cell] = []
        for cell in cells {
            let same: Int? = result.firstIndex { (other: Cell) -> Bool in
                guard let a = other.extent, let b = cell.extent, let first = other.items.first?.box, let second = cell.items.first?.box else { return false }
                let isAligned: Bool = isVertical ? min(first.maxX, second.maxX) > max(first.minX, second.minX) : abs(first.midY - second.midY) < columnSize / 2
                return isAligned && abs(a.lowerBound - b.lowerBound) < 0.006 && abs(a.upperBound - b.upperBound) < 0.006
            }
            if let same = same { result[same].items += cell.items } else { result.append(cell) }
        }
        return result
    }

    /// Le résultat le plus fréquent, le plus court en cas d'égalité.
    private static func mostSeen(_ found: [ClosedRange<Double>]) -> ClosedRange<Double>? {
        var best: ClosedRange<Double>? = nil
        var bestVotes: Int = 0
        for range in found {
            var votes: Int = 0
            for other in found {
                if abs(other.lowerBound - range.lowerBound) < 0.004 && abs(other.upperBound - range.upperBound) < 0.004 { votes += 1 }
            }
            let size: Double = range.upperBound - range.lowerBound
            let bestSize: Double = best.map { $0.upperBound - $0.lowerBound } ?? 0
            if votes > bestVotes || (votes == bestVotes && size < bestSize) {
                best = range
                bestVotes = votes
            }
        }
        return best
    }

    /// Bords de la case d'une ligne, cherchés à côté du texte pour ne pas buter sur une lettre.
    /// Plusieurs essais de chaque côté, un grain de l'image peut en tromper un.
    private static func edges(of box: Box, group: Box, isVertical: Bool, pixels: PixelGrid) -> [ClosedRange<Double>] {
        let height: Double = box.maxY - box.minY
        let pixel: Double = 1 / Double(isVertical ? pixels.width : pixels.height)
        let unit: Double = isVertical ? height * Double(pixels.height) / Double(pixels.width) : height
        let cross: Double = isVertical ? box.midY : box.midX
        let low: Double = isVertical ? box.minY : box.minX
        let high: Double = isVertical ? box.maxY : box.maxX
        var found: [ClosedRange<Double>] = []
        for direction in [-1.0, 1.0] {
            let edge: Double = direction < 0 ? (isVertical ? group.minX : group.minY) : (isVertical ? group.maxX : group.maxY)
            let near: Double = edge + direction * 1.5 * pixel
            // On ne sort pas de la case : la voisine a d'autres bords.
            guard let room = pixels.extent(x: isVertical ? near : cross, y: isVertical ? cross : near, isVertical: !isVertical) else { continue }
            let limit: Double = direction < 0 ? room.lowerBound + 2 * pixel : room.upperBound - 2 * pixel
            for share in [0.2, 0.5, 0.9, 1.4] {
                let wanted: Double = edge + direction * share * unit
                let position: Double = direction < 0 ? min(near, max(wanted, limit)) : max(near, min(wanted, limit))
                guard let r = pixels.extent(x: isVertical ? position : cross, y: isVertical ? cross : position, isVertical: isVertical) else { continue }
                let tolerance: Double = height * 0.3
                if r.lowerBound <= low + tolerance && r.upperBound >= high - tolerance && r.upperBound - r.lowerBound < 0.7 { found.append(r) }
            }
        }
        return found
    }

    private static func course(_ cell: Cell, day: Int, marks: [Mark], offset: Double, isVertical: Bool) -> TimetablePhotoCourse? {
        guard let content = self.content(cell.items.map { $0.text }) else { return nil }
        var start: Int = 0
        var end: Int = 0
        var isSure: Bool = true
        if let written = content.range {
            start = written.start
            end = written.end
        } else if marks.isEmpty {
            return nil
        } else if let extent = cell.extent {
            start = snapped(minutes(at: extent.lowerBound, marks) - offset, marks)
            end = snapped(minutes(at: extent.upperBound, marks) - offset, marks)
        } else {
            guard var box = cell.items.first?.box else { return nil }
            for item in cell.items { box.add(item.box) }
            let top: Double = minutes(at: isVertical ? box.minY : box.minX, marks) + 10
            let bottom: Double = minutes(at: isVertical ? box.maxY : box.maxX, marks) - 10
            start = marks.last(where: { Double($0.minutes) <= top })?.minutes ?? snapped(top, marks)
            end = marks.first(where: { Double($0.minutes) >= max(bottom, Double(start) + 25) })?.minutes ?? start + 60
            isSure = false
        }
        if end - start < 20 || end - start > 5 * 60 { return nil }
        return TimetablePhotoCourse(course: SchoolCourse(subject: content.subject, weekday: day, startMinutes: start, endMinutes: end,
                                                         week: content.week, room: content.room), isSure: isSure)
    }

    // MARK: Liste d'une journée

    private static func stackedDays(_ items: [Item], days: [Header]) -> [TimetablePhotoCourse] {
        let sorted: [Header] = days.sorted { $0.y < $1.y }
        return sorted.enumerated().flatMap { (i: Int, header: Header) -> [TimetablePhotoCourse] in
            let bottom: Double = i + 1 < sorted.count ? sorted[i + 1].y - sorted[i + 1].height / 2 : 1.1
            return list(items.filter { $0.box.midY > header.y && $0.box.midY < bottom && headers($0).isEmpty }, day: header.day)
        }
    }

    /// Heures à gauche, cours à droite. Le texte sous une heure lui appartient jusqu'à l'heure d'après.
    private static func list(_ items: [Item], day: Int) -> [TimetablePhotoCourse] {
        let sorted: [Item] = items.sorted { $0.box.midY < $1.box.midY }
        var starts: [(y: Double, start: Int, end: Int?, rest: String)] = sorted.compactMap { (item: Item) in
            guard let r = range(item.text) else { return nil }
            return (item.box.minY, r.start, r.end, r.rest)
        }
        if starts.isEmpty {
            let clocks: [Item] = sorted.filter { clock($0.text) != nil && $0.box.minX < 0.3 }
            starts = clocks.compactMap { (item: Item) in clock(item.text).map { (item.box.minY, $0, nil, "") } }
        }
        return starts.enumerated().compactMap { (i: Int, slot: (y: Double, start: Int, end: Int?, rest: String)) -> TimetablePhotoCourse? in
            let next: Double = i + 1 < starts.count ? starts[i + 1].y : 1.1
            guard let end = slot.end ?? (i + 1 < starts.count ? starts[i + 1].start : nil), end - slot.start >= 20, end - slot.start <= 5 * 60 else { return nil }
            let texts: [String] = sorted.filter { (item: Item) -> Bool in
                let margin: Double = (item.box.maxY - item.box.minY) * 0.4
                return item.box.minY >= slot.y - margin && item.box.minY < next - margin && clock(item.text) == nil && range(item.text) == nil
            }.map { $0.text }
            guard let content = self.content((slot.rest.isEmpty ? [] : [slot.rest]) + texts) else { return nil }
            return TimetablePhotoCourse(course: SchoolCourse(subject: content.subject, weekday: day, startMinutes: slot.start,
                                                             endMinutes: end, week: content.week, room: content.room), isSure: true)
        }
    }

    // MARK: Texte d'une case

    private static let notCourses: [String] = [
        "pas de cours", "dejeuner", "repas", "demi-pension", "demi pension", "cantine", "permanence", "recreation", "pause", "ferie", "vacances", "conseil de classe"
    ]
    /// Étiquettes d'une semaine précise : le cours, lui, reste dans la semaine type.
    private static let statuses: [String] = [
        "cours annule", "annule", "prof. absent", "prof absent", "professeur absent", "changement de salle", "salle modifiee", "cours modifie", "cours maintenu", "devoir surveille", "evaluation"
    ]
    private static let exceptional: [String] = ["exceptionnel", "cours deplace", "remplacement", "rattrapage"]

    private static func content(_ texts: [String]) -> (subject: String, week: String, range: (start: Int, end: Int)?, room: String?)? {
        var room: String?
        var week: String = "all"
        var written: (start: Int, end: Int)?
        var useful: [String] = []
        for text in joinedLetters(texts) {
            var rest: String = text
            if let r = range(rest) {
                written = written ?? (r.start, r.end)
                rest = r.rest
            }
            if let found = cellWeek(rest) {
                week = found.week
                rest = found.rest
            }
            let plain: String = folded(rest).trimmingCharacters(in: .whitespaces)
            if exceptional.contains(where: { plain.hasPrefix($0) }) { return nil }
            if statuses.contains(where: { plain.hasPrefix($0) }) || clock(rest) != nil { continue }
            if let found = self.room(rest) {
                room = room ?? found.room
                rest = found.rest
            }
            if rest.filter({ $0.isLetter }).count >= 2 { useful.append(rest) }
        }
        guard var subject = useful.first else { return nil }
        // « PHYSIQUE- / CHIMIE » : la matière continue sur la ligne suivante.
        if let last = subject.last, "-&/".contains(last), useful.count > 1 { subject += (last == "-" ? "" : " ") + useful[1] }
        if let cut = subject.firstIndex(where: { "[<(".contains($0) }), cut > subject.startIndex { subject = String(subject[..<cut]) }
        subject = subject.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-–|•"))
        let plain: String = folded(subject)
        if subject.filter({ $0.isLetter }).count < 2 || notCourses.contains(where: { plain.hasPrefix($0) }) { return nil }
        return (tidy(subject), week, written, room)
    }

    /// « Salle B204 », « Amphi A », « M. LEROY - C12 » ou « B204 » seul : la salle, et le texte sans elle.
    static func room(_ text: String) -> (room: String, rest: String)? {
        let named: String = "(?i)(?<![\\p{L}\\d])(?:salles?|amphith[eé][aâ]tre|amphi|labo(?:ratoire)?|atelier|gymnase|b[aâ]timent|b[aâ]t\\.?)\\s*:?\\s*(?:n[°o]\\s*)?[\\p{L}\\d][\\p{L}\\d.-]{0,7}(?:\\s+\\d{1,3}\\b)?\\s*$"
        let code: String = "(?:^|[\\s(\\[/–-])(?!(?:LV|TP|TD|CM|GR|TS|TG|HG)\\s?\\d)([A-Z]{1,2}[ .-]?\\d{2,4}[A-Za-z]?|\\d{3}[A-Za-z]?)\\s*[)\\]]?\\s*$"
        let found: String
        let value: String
        if let m = match(named, text) {
            found = m[0]
            // « Salle 104 » : le mot n'apprend rien. « Amphi A » et « Labo 2 » se gardent en entier.
            value = m[0].replacingOccurrences(of: "(?i)^\\s*salles?\\s*:?\\s*(?:n[°o]\\s*)?", with: "", options: .regularExpression)
        } else if folded(text).trimmingCharacters(in: .whitespaces) == "gymnase" {
            return ("Gymnase", "")
        } else if let m = match(code, text) {
            found = m[0]
            value = m[1]
        } else {
            return nil
        }
        let rest: String = String(text.dropLast(found.count)).trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-–|•([/"))
        let clean: String = value.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-()[]"))
        return clean.isEmpty ? nil : (clean.prefix(1).uppercased() + clean.dropFirst(), rest)
    }

    /// « Bât » puis « C » à la ligne : la lettre est celle du bâtiment ou de la salle, pas d'une semaine.
    private static func joinedLetters(_ texts: [String]) -> [String] {
        var result: [String] = []
        for text in texts {
            if match("^\\s*[A-Da-d]\\s*$", text) != nil, let last = result.last,
               match("(?i)(?<![\\p{L}\\d])(?:salle|amphi|labo|atelier|b[aâ]timent|b[aâ]t\\.?|groupe|gr\\.?)\\s*$", last) != nil {
                result[result.count - 1] = last + " " + text.trimmingCharacters(in: .whitespaces)
            } else {
                result.append(text)
            }
        }
        return result
    }

    private static func cellWeek(_ text: String) -> (week: String, rest: String)? {
        // « semaine d'accueil » n'est pas la D, « S. D. » (des initiales) non plus.
        let pattern: String = "(?i)\\(?\\b(?:(?:semaine|sem\\.?)\\s*([A-D])\\b(?!['’])|s\\.\\s*([A-D])\\b(?![.'’]))\\)?|^\\s*\\(?([A-D])\\)?\\s*$|\\bQ([12])\\b"
        guard let m = match(pattern, text) else { return nil }
        let letter: String = (m[1] + m[2] + m[3]).uppercased()
        let week: String = letter.isEmpty ? (m[4] == "1" ? "A" : "B") : letter
        return (week, text.replacingOccurrences(of: m[0], with: " ").trimmingCharacters(in: .whitespaces))
    }

    /// « Emploi du temps, semaine A » en titre : toute la page est cette semaine-là.
    private static func letterOfPage(_ text: String) -> String? {
        guard let m = match("(?i)\\bsemaine\\s*([A-D])\\b(?!['’])", text), folded(text).contains("emploi") || text.count <= 12 else { return nil }
        return m[1].uppercased()
    }

    private static let subjects: [String: String] = [
        "mathematiques": "Mathématiques", "maths": "Maths", "francais": "Français", "education physique et sportive": "EPS",
        "ed.physique & sport": "EPS", "ed. physique & sport": "EPS", "eps": "EPS", "e.p.s": "EPS", "svt": "SVT", "ses": "SES",
        "histoire-geographie": "Histoire-géographie", "histoire-geo": "Histoire-géo", "histoire geo": "Histoire-géo", "histoire-geographie-emc": "Histoire-géographie", "philosophie": "Philosophie",
        "enseignement scientifique": "Enseignement scientifique", "sciences economiques et sociales": "SES",
        "numerique sciences informatiques": "NSI", "nsi": "NSI", "snt": "SNT", "2i2d": "2I2D", "etlv": "ETLV", "it": "IT", "i2d": "I2D", "emc": "EMC"
    ]

    /// « PHYSIQUE-CHIMIE » devient « Physique-chimie ». Les sigles et ce qui est déjà bien écrit restent.
    static func tidy(_ subject: String) -> String {
        if let known = subjects[folded(subject)] { return known }
        guard subject == subject.uppercased(), subject.contains(where: { $0.isLetter }) else { return subject }
        let words: [String] = subject.components(separatedBy: " ").enumerated().map { (i: Int, word: String) -> String in
            // LV1, STI2D, 2I2D : un sigle garde ses capitales.
            if word.contains(where: { $0.isNumber }) { return word }
            return i == 0 ? word.prefix(1) + word.dropFirst().lowercased() : word.lowercased()
        }
        return words.joined(separator: " ")
    }
}
