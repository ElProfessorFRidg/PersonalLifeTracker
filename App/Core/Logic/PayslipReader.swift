import Foundation

/// Ce qu'une photo de fiche de paie donne. Une ligne introuvable reste vide, rien n'est deviné.
struct PayslipReading: Equatable {
    var slip: ArgentPayslip = ArgentPayslip()
    /// Mois de fin de période écrit sur la fiche.
    var year: Int? = nil
    var month: Int? = nil

    var isEmpty: Bool { return slip.isEmpty }

    /// Un brut et un net sur la même feuille : c'est une fiche de paie.
    var isPayslip: Bool { return slip.grossCents != nil && slip.netCents != nil }

    /// Taux horaire brut crédible : ni une cotisation, ni un montant mal lu.
    var hourlyRate: Double? { return slip.rate.flatMap { $0 >= 5 && $0 <= 100 ? $0 : nil } }

    /// Heures du contrat par semaine, d'après le salaire de base mensualisé (heures x 52 / 12). Nil si le mois n'était pas complet :
    /// le calcul ne retombe alors pas sur une demi-heure.
    var weeklyHours: Double? {
        guard let rate = hourlyRate, let base = slip.baseCents, base > 0 else { return nil }
        let weekly: Double = Double(base) / 100 / rate * 12 / 52
        let rounded: Double = (weekly * 2).rounded() / 2
        return rounded >= 1 && rounded <= 48 && abs(weekly - rounded) < 0.03 ? rounded : nil
    }
}

/// Fiche de paie lue ligne par ligne : libellé à gauche, base, taux et montant à droite. Pur : Foundation seulement.
enum PayslipReader {
    private struct Row {
        /// Libellé sans accents ni majuscules.
        let label: String
        let numbers: [Double]
        let minX: Double
        let maxX: Double
        let midY: Double
        let height: Double
    }

    static func read(_ lines: [OCRTextLine]) -> PayslipReading {
        let rows: [Row] = withoutTotals(self.rows(lines))
        var reading: PayslipReading = PayslipReading()
        if let period = period(rows.map { $0.label }) {
            reading.year = period.year
            reading.month = period.month
        }
        readHours(rows, into: &reading.slip)
        reading.slip.majorationCents = sum(rows, where: { isAny($0, ["majoration", "maj.", "dimanche", "ferie", "nuit"]) && !isAny($0, ["heures compl", "heures suppl", "conge", "absence"]) })
        reading.slip.premiumCents = sum(rows, where: { $0.hasPrefix("prime") || $0.contains(" prime ") })
        reading.slip.grossCents = rows.first(where: { (row: Row) -> Bool in
            return (isAny(row.label, ["salaire brut", "total brut", "brut total", "remuneration brute", "brut du mois", "brut mensuel", "brut soumis"]) || row.label.hasPrefix("brut"))
                && !isAny(row.label, ["cumul", "abatt"])
                && !row.numbers.isEmpty
        }).flatMap { $0.numbers.max() }.map { cents($0) }
        reading.slip.netCents = net(rows)
        return reading
    }

    // MARK: Lignes du tableau

    /// Le texte de la page, ligne par ligne, de gauche à droite.
    static func plainText(_ lines: [OCRTextLine]) -> String {
        return grouped(lines).map { $0.map { $0.text }.joined(separator: " ") }.joined(separator: "\n")
    }

    private static func grouped(_ lines: [OCRTextLine]) -> [[OCRTextLine]] {
        var groups: [[OCRTextLine]] = []
        for line in lines.sorted(by: { $0.minY + $0.height / 2 < $1.minY + $1.height / 2 }) {
            let middle: Double = line.minY + line.height / 2
            if let last = groups.last?.last, abs(middle - (last.minY + last.height / 2)) < min(line.height, last.height) * 0.6 {
                groups[groups.count - 1].append(line)
            } else {
                groups.append([line])
            }
        }
        return groups.map { $0.sorted { $0.minX < $1.minX } }
    }

    private static func rows(_ lines: [OCRTextLine]) -> [Row] {
        return grouped(lines).map { (sorted: [OCRTextLine]) -> Row in
            // Deux espaces entre deux colonnes : « 86,67 » et « 12,02 » ne se collent pas.
            let text: String = sorted.map { $0.text }.joined(separator: "  ")
            return Row(label: folded(text), numbers: numbers(text), minX: sorted.first?.minX ?? 0,
                       maxX: sorted.map { $0.minX + $0.width }.max() ?? 0,
                       midY: sorted.map { $0.minY + $0.height / 2 }.reduce(0, +) / Double(sorted.count),
                       height: sorted.map { $0.height }.max() ?? 0)
        }
    }

    /// Une colonne « Cumul » à droite : son montant sort des lignes de brut et de net, sinon l'année passe pour le mois.
    private static func withoutTotals(_ rows: [Row]) -> [Row] {
        guard let head = rows.firstIndex(where: { (row: Row) -> Bool in
            row.numbers.isEmpty && row.label.contains("cumul") && isAny(row.label, ["mois", "montant", "salarial", "gain", "a payer", "base"])
        }) else { return rows }
        return rows.enumerated().map { (index: Int, row: Row) -> Row in
            guard index > head, row.numbers.count >= 2, isAny(row.label, ["brut", "net "]), let last = row.numbers.last, let before = row.numbers.dropLast().last, last >= before else { return row }
            return Row(label: row.label, numbers: Array(row.numbers.dropLast()), minX: row.minX, maxX: row.maxX, midY: row.midY, height: row.height)
        }
    }

    private static func folded(_ text: String) -> String {
        return text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "’", with: "'")
    }

    /// Nombres à virgule de la ligne, avec leurs milliers : « 1 041,77 », « 1.041,77 », « 12,0200 ».
    static func numbers(_ text: String) -> [Double] {
        // « 1,986.88 » d'un logiciel anglais, puis les écritures françaises.
        let pattern: String = "(?<![\\d/,.])-?\\d{1,3}(?:,\\d{3})+\\.\\d{2}(?!\\d)|(?<![\\d/,.])-?\\d{1,3}(?:[ .\\u{00A0}\\u{202F}]\\d{3})*[,.]\\d{2,4}(?![\\d/,])|(?<![\\d/,.])-?\\d{4,6}[,.]\\d{2}(?!\\d)"
            .replacingOccurrences(of: "\\u{00A0}", with: "\u{00A0}").replacingOccurrences(of: "\\u{202F}", with: "\u{202F}")
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { (m: NSTextCheckingResult) -> Double? in
            guard let range = Range(m.range, in: text) else { return nil }
            let raw: String = String(text[range])
            guard let mark = raw.lastIndex(where: { $0 == "," || $0 == "." }) else { return nil }
            let whole: String = raw[..<mark].filter { $0.isNumber || $0 == "-" }
            return Double(whole + "." + raw[raw.index(after: mark)...])
        }
    }

    private static func cents(_ value: Double) -> Int { return Int((value * 100).rounded()) }

    private static func isAny(_ label: String, _ words: [String]) -> Bool {
        return words.contains(where: { label.contains($0) })
    }

    // MARK: Heures

    /// Base, taux et montant quand ils se vérifient entre eux : heures × taux = montant.
    private static func product(_ numbers: [Double]) -> (hours: Double, rate: Double, amount: Double)? {
        for i in numbers.indices {
            for j in numbers.indices where j > i {
                for k in numbers.indices where k > j {
                    let expected: Double = numbers[i] * numbers[j]
                    if abs(expected) > 1 && abs(expected - numbers[k]) <= max(0.06, abs(expected) * 0.002) { return (numbers[i], numbers[j], numbers[k]) }
                }
            }
        }
        return nil
    }

    /// Mêmes nombres, avec les heures rondes sans virgule (« 80 »). Réservé aux lignes qui se vérifient par le calcul.
    private static func looseProduct(_ row: Row) -> (hours: Double, rate: Double, amount: Double)? {
        if let found = product(row.numbers) { return found }
        guard row.numbers.count >= 2, let regex = try? NSRegularExpression(pattern: "(?<![\\d/,.%])(\\d{1,3})(?![\\d/,.%])(?=\\s)") else { return nil }
        for m in regex.matches(in: row.label, range: NSRange(row.label.startIndex..., in: row.label)) {
            guard let range = Range(m.range(at: 1), in: row.label), let hours = Double(row.label[range]), hours >= 1, hours <= 250 else { continue }
            if let found = product([hours] + row.numbers), found.hours == hours { return found }
        }
        return nil
    }

    /// Ligne des heures sans libellé connu : la première, avant le brut, dont le calcul tombe juste avec un taux horaire crédible.
    private static func guessedBase(_ rows: [Row]) -> Row? {
        let others: [String] = ["majoration", "maj.", "dimanche", "ferie", "nuit", "compl", "suppl", "absence", "conge", "prime", "indemn", "cotis", "securite",
                                "retraite", "csg", "avantage", "%"]
        let end: Int = rows.firstIndex { isAny($0.label, ["brut"]) } ?? rows.count
        return rows[..<end].first { (row: Row) -> Bool in
            guard !isAny(row.label, others), let found = looseProduct(row) else { return false }
            return found.rate >= 8 && found.rate <= 60 && found.hours >= 1 && found.hours <= 250
        }
    }

    private static func readHours(_ rows: [Row], into slip: inout ArgentPayslip) {
        let baseWords: [String] = ["salaire de base", "salaire base", "salaire mensuel", "salaire horaire", "heures normales", "heures mensualisees", "heures de base", "horaire de base", "sal. base", "sal base",
                                   "appointements", "traitement de base", "heures travaillees", "h. normales"]
        guard let base = rows.first(where: { isAny($0.label, baseWords) && !$0.numbers.isEmpty }) ?? guessedBase(rows) else { return }
        guard let found = looseProduct(base) else {
            // Un seul montant : le salaire de base, sans les heures.
            if base.numbers.count == 1 { slip.baseCents = cents(base.numbers[0]) }
            return
        }
        slip.rate = found.rate
        var amount: Double = found.amount
        var hours: Double = found.hours
        // Intérim : « Heures normales S49 », puis « S50 ». Une ligne par semaine, au même taux.
        func letters(_ label: String) -> String { return label.filter { $0.isLetter } }
        for row in rows where row.midY != base.midY && letters(row.label) == letters(base.label) {
            guard let week = looseProduct(row), abs(week.rate - found.rate) < 0.001 else { continue }
            hours += week.hours
            amount += week.amount
        }
        slip.baseCents = cents(amount)
        // « Heures majorées 110 % » : des heures en plus, sauf si elles disent dimanche, férié ou nuit.
        for row in rows where isAny(row.label, ["heures major", "h. major"]) && !isAny(row.label, ["compl", "suppl", "dimanche", "ferie", "nuit"]) {
            if let extra = looseProduct(row), extra.rate > found.rate { hours += extra.hours }
        }
        for row in rows where isAny(row.label, ["heures compl", "heures suppl", "h. compl", "h. suppl", "hres compl", "hres suppl", "hc major", "h.c.", "hc 1", "hc 2", "hc a"]) {
            hours += looseProduct(row)?.hours ?? 0
        }
        for row in rows where row.label.contains("absence") && !row.label.contains("conge") {
            // Le montant retiré est souvent le seul négatif de la ligne.
            hours -= product(row.numbers.map { abs($0) })?.hours ?? 0
        }
        if hours >= 0 && hours <= 744 { slip.paidMinutes = Int((hours * 60).rounded()) }
    }

    private static func sum(_ rows: [Row], where isWanted: (String) -> Bool) -> Int? {
        let amounts: [Double] = rows.filter { isWanted($0.label) }.compactMap { (row: Row) -> Double? in
            if let found = product(row.numbers) { return found.amount }
            return row.numbers.count == 1 ? row.numbers[0] : nil
        }
        return amounts.isEmpty ? nil : cents(amounts.reduce(0, +))
    }

    // MARK: Net

    /// « Net à payer avant impôt », sinon le net payé auquel on rend l'impôt prélevé.
    private static func net(_ rows: [Row]) -> Int? {
        if let value = value(rows, ["net a payer avant impot", "net paye avant impot", "net avant impot", "net a payer avant prelevement"]) { return cents(value) }
        guard let paid = value(rows, ["net a payer", "net paye", "net verse", "net a verser"]) else { return nil }
        let tax: Double = rows.first(where: { isAny($0.label, ["preleve a la source", "prelevement a la source"]) && !$0.numbers.isEmpty })?.numbers.last ?? 0
        return cents(paid + abs(tax))
    }

    /// Le montant est sur la ligne, ou juste dessous dans un encadré.
    private static func value(_ rows: [Row], _ words: [String]) -> Double? {
        for (i, row) in rows.enumerated() where isAny(row.label, words) && !isAny(row.label, ["cumul", "social", "imposable", "fiscal"]) {
            if let value = row.numbers.last { return value }
            for next in rows[(i + 1)...] where next.midY - row.midY < row.height * 4 {
                let touches: Bool = next.minX < row.maxX && next.maxX > row.minX
                if touches, next.numbers.count == 1, next.label.filter({ $0.isLetter }).count < 4 { return next.numbers[0] }
            }
            // Seul sur la ligne d'après, même décalé.
            if i + 1 < rows.count, rows[i + 1].midY - row.midY < row.height * 3, rows[i + 1].numbers.count == 1, !rows[i + 1].label.contains(where: { $0.isLetter }) { return rows[i + 1].numbers[0] }
        }
        return nil
    }

    // MARK: Période

    private static let months: [String] = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]

    private static func period(_ labels: [String]) -> (year: Int, month: Int)? {
        for label in labels {
            if let m = groups("(?:du\\s*)?\\d{1,2}[/.-]\\d{1,2}[/.-]\\d{2,4}\\s*(?:au|a|-)\\s*\\d{1,2}[/.-](\\d{1,2})[/.-](\\d{2,4})", label),
               let month = Int(m[1]), let year = Int(m[2]), (1...12).contains(month) {
                return (year < 100 ? 2000 + year : year, month)
            }
        }
        for label in labels where isAny(label, ["periode", "bulletin", "mois", "paie"]) {
            if let m = groups("\\b(" + months.joined(separator: "|") + ")\\s+(20\\d{2})\\b", label),
               let index = months.firstIndex(of: m[1]), let year = Int(m[2]) { return (year, index + 1) }
        }
        for label in labels where isAny(label, ["periode", "bulletin", "mois", "paie", "paye"]) {
            if let m = groups("(?<![\\d/.-])(\\d{1,2})[/.-](20\\d{2})\\b", label), let month = Int(m[1]), let year = Int(m[2]), (1...12).contains(month) { return (year, month) }
        }
        // « Novembre 2026 » seul sur sa ligne. Deux mois différents : on ne choisit pas.
        let alone: [(year: Int, month: Int)] = labels.compactMap { (label: String) -> (year: Int, month: Int)? in
            guard let m = groups("^\\s*(" + months.joined(separator: "|") + ")\\s+(20\\d{2})\\s*$", label),
                  let index = months.firstIndex(of: m[1]), let year = Int(m[2]) else { return nil }
            return (year, index + 1)
        }
        guard let first = alone.first, alone.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    private static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { (i: Int) -> String in
            guard let r = Range(m.range(at: i), in: text) else { return "" }
            return String(text[r])
        }
    }
}
