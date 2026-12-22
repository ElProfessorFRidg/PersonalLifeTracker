import Foundation

/// Événement lu dans le calendrier, sans son titre.
struct EchEventTime: Equatable {
    var calendarID: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var isBirthday: Bool
}

struct EchCalendarBusy: Codable, Equatable {
    var calendarID: String
    var start: Date
    var end: Date
    var isHard: Bool
}

/// Réglages et cache : uniquement des plages horaires et des identifiants de calendrier, jamais de titres.
struct EchCalendarState: Codable, Equatable {
    var excluded: [String] = []
    var soft: [String] = []
    var includesAllDay: Bool = false
    var busy: [EchCalendarBusy] = []
}

enum EchCalendarRules {
    static func busy(_ events: [EchEventTime], state: EchCalendarState) -> [EchCalendarBusy] {
        return events.filter { (e: EchEventTime) -> Bool in
            if e.isBirthday || state.excluded.contains(e.calendarID) { return false }
            return (state.includesAllDay || !e.isAllDay) && e.end > e.start
        }.map { EchCalendarBusy(calendarID: $0.calendarID, start: $0.start, end: $0.end, isHard: !state.soft.contains($0.calendarID)) }
    }

    static func intervals(_ state: EchCalendarState, hard: Bool) -> [EchBusy] {
        return state.busy.filter { $0.isHard == hard }.map { EchBusy(start: $0.start, end: $0.end) }
    }
}
