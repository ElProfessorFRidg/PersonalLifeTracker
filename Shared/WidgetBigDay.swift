import Foundation

extension WidgetSnapshot {
    /// Un jour attendu : le widget compte lui-même, il reste juste sans ouvrir l'app.
    struct BigDay: Codable, Equatable {
        var name: String
        var symbol: String
        var date: Date

        func left(at now: Date, calendar: Calendar) -> Int {
            return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        }
    }

    /// Ceux qui ne sont pas passés, le plus proche d'abord.
    func bigDays(at now: Date, calendar: Calendar) -> [BigDay] {
        return (bigDays ?? []).filter { $0.left(at: now, calendar: calendar) >= 0 }.sorted { $0.date < $1.date }
    }
}
