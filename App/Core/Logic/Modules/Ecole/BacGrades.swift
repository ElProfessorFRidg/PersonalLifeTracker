import Foundation

/// Ma note au bac : les notes connues, la mention visée, et ce qu'il faut sur le reste.
/// Une note s'écrit en centièmes : 13,27 vaut 1327. Aucun arrondi ne se cache dans le calcul.
struct BacGrades: Codable, Equatable {
    enum Track: String, Codable, CaseIterable {
        case general, techno

        var title: String { return self == .general ? "Général" : "Techno" }
    }

    struct Option: Codable, Equatable {
        var id: String = UUID().uuidString
        /// 2 pour une année suivie, 4 pour les deux.
        var weight: Int
    }

    /// Nil : à lire dans l'examen choisi.
    var track: Track? = nil
    var target: Int = 1200
    var notes: [String: Int] = [:]
    /// Le vrai nom d'une spécialité.
    var names: [String: String] = [:]
    var options: [Option] = []

    static func load() -> BacGrades {
        let file: JSONFileStore<BacGrades> = ArgentStore.file("bac_grade")
        return file.load(defaultValue: BacGrades())
    }

    func save() {
        let file: JSONFileStore<BacGrades> = ArgentStore.file("bac_grade")
        file.save(self)
    }
}

/// Une ligne du relevé de notes.
struct BacLine: Identifiable, Equatable {
    enum Part: String, CaseIterable {
        case first, second, finals, options

        var title: String {
            switch self {
            case .first: return "Première"
            case .second: return "Terminale, bulletins"
            case .finals: return "Terminale, épreuves"
            case .options: return "Options"
            }
        }
    }

    let id: String
    let title: String
    let weight: Int
    let part: Part
}

/// Session 2027 : 100 coefficients, 40 de contrôle continu et 60 d'épreuves.
/// Source : education.gouv.fr et éduscol, lus le 25 décembre 2026.
enum BacRules {
    static let sourceURL: String = "https://www.education.gouv.fr/reussir-au-lycee/comment-calculer-votre-note-au-baccalaureat-325511"
    static let targets: [Int] = [1000, 1200, 1400, 1600, 1800]
    static let maximum: Int = 2000

    /// Spécialités de la voie générale, à choisir dans un menu.
    static let specialties: [String] = [
        "Maths", "Physique-chimie", "SVT", "SES", "HGGSP", "NSI", "HLP", "LLCER", "Sciences de l'ingénieur", "Arts",
        "Sport (EPPCS)", "Littérature et Antiquité", "Biologie-écologie"
    ]

    static func lines(_ grades: BacGrades, track: BacGrades.Track) -> [BacLine] {
        let science: String = track == .general ? "Enseignement scientifique" : "Maths"
        func named(_ id: String, _ usual: String) -> String { return grades.names[id] ?? usual }
        var lines: [BacLine] = [
            BacLine(id: "french_written", title: "Français, écrit", weight: 5, part: .first),
            BacLine(id: "french_oral", title: "Français, oral", weight: 5, part: .first),
            BacLine(id: "maths_exam", title: "Maths, épreuve", weight: 2, part: .first),
            BacLine(id: "specialty_first", title: named("specialty_first", "Spécialité arrêtée"), weight: 8, part: .first),
            BacLine(id: "history_1", title: "Histoire-géo", weight: 3, part: .first),
            BacLine(id: "language_a_1", title: "Langue A", weight: 3, part: .first),
            BacLine(id: "language_b_1", title: "Langue B", weight: 3, part: .first),
            BacLine(id: "science_1", title: science, weight: 3, part: .first),
            BacLine(id: "civics_1", title: "EMC", weight: 1, part: .first),
            BacLine(id: "history_2", title: "Histoire-géo", weight: 3, part: .second),
            BacLine(id: "language_a_2", title: "Langue A", weight: 3, part: .second),
            BacLine(id: "language_b_2", title: "Langue B", weight: 3, part: .second),
            BacLine(id: "science_2", title: science, weight: 3, part: .second),
            BacLine(id: "sport", title: "Sport", weight: 6, part: .second),
            BacLine(id: "civics_2", title: "EMC", weight: 1, part: .second),
            BacLine(id: "specialty_1", title: named("specialty_1", "Spécialité 1"), weight: 16, part: .finals),
            BacLine(id: "specialty_2", title: named("specialty_2", "Spécialité 2"), weight: 16, part: .finals),
            BacLine(id: "philosophy", title: "Philosophie", weight: track == .general ? 8 : 4, part: .finals),
            BacLine(id: "oral", title: "Grand oral", weight: track == .general ? 8 : 12, part: .finals)
        ]
        lines += grades.options.map { BacLine(id: $0.id, title: $0.weight == 4 ? "Option, 2 ans" : "Option, 1 an", weight: $0.weight, part: .options) }
        return lines
    }

    struct Result: Equatable {
        /// Moyenne des notes connues, en centièmes, jamais arrondie vers le haut. Nil sans note.
        let average: Int?
        /// Moyenne à avoir sur ce qui manque, au dixième supérieur. Négatif : déjà assuré. Nil : tout est noté.
        let needed: Int?
        /// Points déjà acquis sur 20, en centièmes : les notes manquantes comptent zéro.
        let secured: Int
        let known: Int
        let count: Int

        var isComplete: Bool { return needed == nil }
        var isOutOfReach: Bool { return (needed ?? 0) > BacRules.maximum }
        var isSecured: Bool { return (needed ?? 1) <= 0 }
    }

    static func result(_ lines: [BacLine], notes: [String: Int], target: Int) -> Result {
        let known: [(note: Int, weight: Int)] = lines.compactMap { (line: BacLine) in notes[line.id].map { ($0, line.weight) } }
        let points: Int = known.reduce(0) { $0 + $1.note * $1.weight }
        let weight: Int = known.reduce(0) { $0 + $1.weight }
        let total: Int = max(1, lines.reduce(0) { $0 + $1.weight })
        let left: Int = total - weight
        var needed: Int? = nil
        if left > 0 {
            let missing: Int = target * total - points
            // Au dixième supérieur : viser la note affichée suffit toujours.
            needed = missing <= 0 ? 0 : ((missing + left * 10 - 1) / (left * 10)) * 10
        }
        return Result(average: weight == 0 ? nil : points / weight, needed: needed, secured: points / total, known: known.count, count: lines.count)
    }

    /// Mention d'une moyenne, au premier groupe seulement.
    static func mention(_ average: Int) -> String {
        switch average {
        case 1800...: return "Félicitations du jury"
        case 1600...: return "Mention très bien"
        case 1400...: return "Mention bien"
        case 1200...: return "Mention assez bien"
        case 1000...: return "Bac en poche"
        case 800...: return "Rattrapage"
        default: return "Sous le rattrapage"
        }
    }

    static func targetTitle(_ target: Int) -> String {
        switch target {
        case 1800: return "Félicitations"
        case 1600: return "Très bien"
        case 1400: return "Bien"
        case 1200: return "Assez bien"
        default: return "Le bac"
        }
    }

    /// « 14 », « 13,5 », « 13,27 ».
    static func text(_ note: Int) -> String {
        if note % 100 == 0 { return "\(note / 100)" }
        if note % 10 == 0 { return "\(note / 100),\(note % 100 / 10)" }
        return "\(note / 100)," + String(format: "%02d", note % 100)
    }

    /// « 13,5 » vers 1350. Nil si ce n'est pas une note sur 20.
    static func note(_ text: String) -> Int? {
        let parts: [String] = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".", with: ",").components(separatedBy: ",")
        guard (1...2).contains(parts.count), let whole = Int(parts[0]), (0...20).contains(whole) else { return nil }
        var cents: Int = 0
        if parts.count == 2, !parts[1].isEmpty {
            guard parts[1].count <= 2, let decimals = Int(parts[1]), decimals >= 0 else { return nil }
            cents = parts[1].count == 1 ? decimals * 10 : decimals
        }
        let note: Int = whole * 100 + cents
        return note <= maximum ? note : nil
    }

    /// Terminale générale ou techno, pas le bac pro ni les épreuves de première.
    static func isBac(_ period: ExamPeriod?) -> Bool { return filled(BacGrades(), from: period).track != nil }

    /// L'examen choisi dit déjà la voie, et les spécialités du bac techno.
    static func filled(_ grades: BacGrades, from period: ExamPeriod?) -> BacGrades {
        guard let title = period?.title, let techno = OfficialExams.all.first(where: { $0.id == "techno" }) else { return grades }
        var result: BacGrades = grades
        if let series = techno.series.first(where: { $0.title == title }) {
            if result.track == nil { result.track = .techno }
            if result.track == .techno {
                let papers: [String] = series.papers.dropFirst().map { $0.title }
                for (id, name) in zip(["specialty_1", "specialty_2"], papers) where result.names[id] == nil { result.names[id] = name }
            }
        } else if title == "Bac général", result.track == nil {
            result.track = .general
        }
        return result
    }
}
