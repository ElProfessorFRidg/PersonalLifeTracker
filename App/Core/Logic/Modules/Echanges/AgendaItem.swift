import Foundation

/// Un rendez-vous à dessiner. `clash` : le créneau de taf qu'il chevauche.
struct AgendaItem: Identifiable, Equatable {
    let id: Int
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let clash: String?
    /// nil : les périodes bloquées ne servent pas ici.
    let isBlocked: Bool?

    /// Le premier créneau de taf touché. Une journée entière (anniversaire, vacances) ne compte pas.
    static func clash(start: Date, end: Date, isAllDay: Bool, shifts: [ShiftFact]) -> ShiftFact? {
        if isAllDay { return nil }
        return shifts.filter { $0.activity == .work && $0.start < end && start < $0.end }.min { $0.start < $1.start }
    }

    static func days(_ items: [AgendaItem], calendar: Calendar) -> [AgendaDay] {
        return Dictionary(grouping: items) { calendar.startOfDay(for: $0.start) }
            .map { (day: Date, all: [AgendaItem]) in AgendaDay(day: day, items: all.sorted { $0.start < $1.start }) }
            .sorted { $0.day < $1.day }
    }
}

struct AgendaDay: Identifiable, Equatable {
    let day: Date
    let items: [AgendaItem]
    var id: Date { return day }
}
