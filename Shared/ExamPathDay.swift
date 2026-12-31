import Foundation

/// Un jour du chemin jusqu'aux épreuves.
enum ExamPathDay: String, Equatable, Codable {
    /// Case vide pour caler le premier jour sur sa ligne (lundi en haut).
    case none = "-"
    case free = "f"
    case holiday = "h"
    case work = "w"
    case exam = "e"
}

extension WidgetSnapshot {
    /// Le chemin jusqu'à la dernière épreuve. Écrit une fois, il raccourcit tout seul chaque nuit.
    struct Exam: Codable, Equatable {
        var name: String
        /// Le premier jour de `path`.
        var firstDay: Date
        /// Une lettre par jour (`ExamPathDay`), sans case vide.
        var path: String

        /// Ce qu'il reste ce jour-là. Vide une fois les épreuves passées.
        func days(at now: Date, calendar: Calendar) -> [ExamPathDay] {
            let gone: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: firstDay), to: calendar.startOfDay(for: now)).day ?? 0
            return path.dropFirst(max(0, gone)).compactMap { ExamPathDay(rawValue: String($0)) }
        }

        /// Jours avant la prochaine épreuve, 0 le jour même.
        static func left(_ days: [ExamPathDay]) -> Int? { return days.firstIndex(of: .exam) }
    }
}
