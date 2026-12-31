import Foundation

/// « Neuf heures trente », « vingt et une heures », « quinze euros » : les nombres dits en lettres deviennent des chiffres. Pur.
/// Seulement devant une unité : « un de ces quatre » et « deux trois heures » ne bougent pas.
enum SpokenNumbers {
    private static let small: [String: Int] = ["deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7, "huit": 8, "neuf": 9, "dix": 10, "onze": 11, "douze": 12, "treize": 13,
                                               "quatorze": 14, "quinze": 15, "seize": 16]
    private static let tens: [String: Int] = ["vingt": 20, "trente": 30, "quarante": 40, "cinquante": 50, "soixante": 60]
    private static let units: Set<String> = ["heure", "heures", "minute", "minutes", "min", "euro", "euros", "balles", "€"]

    private struct Run {
        let range: Range<Int>
        let value: Int
    }

    static func digits(_ text: String) -> String {
        return quarters(numbers(text))
    }

    /// « 9 h et demie », « midi et quart », « 21 h moins le quart » : 9h30, 12h15, 20h45.
    private static func quarters(_ text: String) -> String {
        let folded: String = DonneesText.fold(text)
        guard folded.contains(" et demi") || folded.contains(" et quart") || folded.contains(" moins ") else { return text }
        let pattern: String = "(?i)(?<![\\p{L}\\d])(?:(\\d{1,2}) ?h(?:eures?)?|(midi)|(minuit)) (et demie?|et quart|moins (?:le |un )?quart|moins cinq|moins dix|moins vingt)(?![\\p{L}-]| ?(?:min|euro|€))"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var read: String = text
        for found in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(found.range, in: text), let kind = Range(found.range(at: 4), in: text).map({ DonneesText.fold(String(text[$0])) }) else { continue }
            let hour: Int = Range(found.range(at: 1), in: text).flatMap { Int(text[$0]) } ?? (found.range(at: 2).location != NSNotFound ? 12 : 0)
            let shifts: [(end: String, minutes: Int)] = [("demi", 30), ("demie", 30), ("et quart", 15), ("quart", -15), ("cinq", -5), ("dix", -10), ("vingt", -20)]
            guard hour <= 24, let shift = shifts.first(where: { kind.hasSuffix($0.end) }) else { continue }
            let total: Int = (hour * 60 + shift.minutes + 1440) % 1440
            read.replaceSubrange(whole, with: "\(total / 60)h" + String(format: "%02d", total % 60))
        }
        return read
    }

    private static func numbers(_ text: String) -> String {
        let folded: String = DonneesText.fold(text)
        guard ["heure", "minute", "min", "euro", "balles", "€", " sur "].contains(where: { folded.contains($0) }) else { return text }
        // « 12 euros 50 » : les centimes rejoignent leur montant, sinon « 50 de l'heure » se lit seul.
        let read: String = text.components(separatedBy: "\n").map { line($0) }.joined(separator: "\n")
            .replacingOccurrences(of: "(?i)\\b(\\d{1,5}) ?(euros?|€) ([0-9]{2})(?: centimes?)?\\b(?! ?(?:euro|€|h\\b|heure|min|jour|fois|%|/|:|,))", with: "$1,$3 $2", options: .regularExpression)
        guard folded.contains("une heure") else { return read }
        // « De 19 heures à une heure », « une heure du matin » : l'horloge. « Une heure de pause » reste une durée.
        return read.replacingOccurrences(of: "(?i)(\\d ?h(?:eures?)?(?: ?\\d{2})? (?:à|a|jusqu['\u{2019}]à) )une heure\\b", with: "$11 heure", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\bune heure (?=du mat)", with: "1 heure ", options: .regularExpression)
    }

    /// « De 10 heures à 19 heures 30 » : « de 10h à 19h30 », la forme que tout le reste lit.
    static func short(_ text: String) -> String {
        guard text.range(of: "\\d heure", options: [.regularExpression, .caseInsensitive]) != nil else { return text }
        // « Il manque 3 heures » reste une durée dite en mots : seules les heures d'horloge raccourcissent.
        let minutes: String = " ([0-5]\\d)(?![\\d,.€]| ?(?:min|euro|h\\b|heure))"
        return text.replacingOccurrences(of: "(?i)\\b(\\d{1,2}) heures?\(minutes)\\b", with: "$1h$2", options: .regularExpression)
            .replacingOccurrences(of: "(?i)(?<=\\b(?:à|a|de|dès|vers|entre|et) )(\\d{1,2}) heures?\\b", with: "$1h", options: .regularExpression)
    }

    private static func line(_ text: String) -> String {
        var parts: [String] = text.components(separatedBy: " ")
        let plain: [String] = parts.map { DonneesText.fold($0) }
        let runs: [Run] = self.runs(plain)
        if runs.isEmpty { return text }
        // De la fin vers le début : « de dix à dix-huit heures » prend son unité à droite.
        var taken: Set<Int> = []
        for run in runs.reversed() {
            let next: Int = run.range.upperBound
            guard !ends(plain[next - 1]) else {
                if isMinutes(run, after: plain) { taken.insert(run.range.lowerBound) }
                continue
            }
            // « Deux trois heures » : à peu près, pas trois.
            let start: Int = run.range.lowerBound
            if start > 0, !ends(plain[start - 1]), runs.contains(where: { $0.range.upperBound == start }) { continue }
            let isCounted: Bool = next < plain.count && units.contains(bare(plain[next]))
            // « Douze sur vingt » : une note.
            let isGrade: Bool = next + 1 < plain.count && plain[next] == "sur" && (["vingt", "dix", "20", "10"].contains(bare(plain[next + 1])))
                || start > 1 && plain[start - 1] == "sur" && (run.value == 20 || run.value == 10) && value([plain[start - 2][...]]) != nil
            let isOpening: Bool = next + 1 < plain.count && ["a", "et"].contains(plain[next]) && taken.contains(next + 1)
            if isCounted || isGrade || isOpening || isMinutes(run, after: plain) { taken.insert(run.range.lowerBound) }
        }
        for run in runs.reversed() where taken.contains(run.range.lowerBound) {
            let last: String = parts[run.range.upperBound - 1]
            let tail: String = String(last.reversed().prefix { ",.;:!?)".contains($0) }.reversed())
            let isLate: Bool = isMinutes(run, after: plain) && run.value < 10
            parts.replaceSubrange(run.range, with: [(isLate ? "0" : "") + String(run.value) + tail])
        }
        return parts.joined(separator: " ")
    }

    /// « Neuf heures trente », « trois euros cinquante » : ce qui suit l'unité.
    private static func isMinutes(_ run: Run, after plain: [String]) -> Bool {
        let start: Int = run.range.lowerBound
        guard start >= 2, ["heure", "heures", "euro", "euros"].contains(plain[start - 1]), (5...59).contains(run.value) else { return false }
        let before: String = plain[start - 2]
        return before.last?.isNumber ?? false || before == "une" || value([before[...]]) != nil || before.contains("-") && value(before.split(separator: "-")) != nil
    }

    private static func bare(_ word: String) -> String { return word.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?()")) }
    private static func ends(_ word: String) -> Bool { return word.last.map { ",.;:!?)".contains($0) } ?? false }

    /// Les suites de mots qui font un nombre, les plus longues d'abord.
    private static func runs(_ plain: [String]) -> [Run] {
        var found: [Run] = []
        var index: Int = 0
        while index < plain.count {
            var best: Run? = nil
            for end in stride(from: min(plain.count, index + 6), to: index, by: -1) {
                let words: [String] = Array(plain[index..<end])
                if words.dropLast().contains(where: { ends($0) }) { continue }
                let pieces: [Substring] = words.flatMap { bare($0).split(separator: "-") }
                if let number = value(pieces) { best = Run(range: index..<end, value: number); break }
            }
            if let run = best { found.append(run); index = run.range.upperBound } else { index += 1 }
        }
        return found
    }

    /// Nil dès que la suite ne se dit pas : « deux trois », « et », « une » seule.
    private static func value(_ words: [Substring]) -> Int? {
        guard let first = words.first, first != "et", words.last != "et" else { return nil }
        var total: Int = 0
        var hundred: Int = 0
        var room: Int = 1000
        for (index, piece) in words.enumerated() {
            let word: String = String(piece)
            let before: String = index > 0 ? String(words[index - 1]) : ""
            if word == "et" {
                guard tens[before] != nil, ["un", "une", "onze"].contains(String(words[index + 1])) else { return nil }
            } else if word == "un" || word == "une" {
                // « Vingt et une », « quatre-vingt-un ».
                guard index > 0, room == 10 || room == 20, before == "et" || hundred % 100 == 80 else { return nil }
                hundred += 1
                room = 0
            } else if word == "vingt" || word == "vingts", before == "quatre", hundred % 100 == 4 {
                hundred += 76
                room = 20
            } else if word == "cent" || word == "cents" {
                guard hundred <= 9, index == 0 || hundred > 1 else { return nil }
                hundred = max(hundred, 1) * 100
                room = 100
            } else if word == "mille" {
                guard total == 0 else { return nil }
                total = max(hundred, 1) * 1000
                hundred = 0
                room = 1000
            } else if let ten = tens[word] {
                guard room >= 100 else { return nil }
                hundred += ten
                room = ten == 60 ? 20 : 10
            } else if let unit = small[word] {
                // « Dix-sept » : sept se pose encore sur dix.
                let isAfterTen: Bool = before == "dix" && (7...9).contains(unit)
                guard isAfterTen || room > unit || room >= 100 else { return nil }
                hundred += unit
                room = 0
            } else {
                return nil
            }
        }
        let all: Int = total + hundred
        return all > 0 ? all : nil
    }
}
