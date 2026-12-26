import Foundation

extension WidgetSnapshot {
    /// Une chose à faire. Le jour reste une date : « demain » se calcule au moment d'afficher.
    struct TodoLine: Codable, Equatable {
        var id: String
        var text: String
        var day: Date? = nil
        var minutes: Int? = nil
        /// « En arrivant au taf ».
        var cue: String? = nil

        func isLate(at now: Date, calendar: Calendar) -> Bool {
            return day.map { calendar.startOfDay(for: $0) < calendar.startOfDay(for: now) } ?? false
        }

        /// « Aujourd'hui 14:00 », « En retard », « En sortant du taf ». Nil : un jour.
        func when(at now: Date, calendar: Calendar) -> String? {
            if let cue = cue { return cue }
            guard let day = day else { return nil }
            if isLate(at: now, calendar: calendar) { return "En retard" }
            let name: String = WidgetTexts.day(day, now: now, calendar: calendar)
            guard let minutes = minutes, let date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else { return name }
            return "\(name) \(Formatting.clock(date, calendar: calendar))"
        }
    }
}
