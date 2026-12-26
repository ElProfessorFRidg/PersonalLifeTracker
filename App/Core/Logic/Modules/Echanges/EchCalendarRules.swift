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

    /// Un rendez-vous transformé en période bloquée. Une fin avant le début passe minuit ; au-delà de 24 h, journées entières.
    static func block(start: Date, end: Date, isAllDay: Bool, calendar: Calendar) -> HorBlock {
        let first: Date = calendar.startOfDay(for: start)
        var result: HorBlock = HorBlock(startDay: first, endDay: first)
        if !isAllDay && end.timeIntervalSince(start) < 86_400 {
            let a: DateComponents = calendar.dateComponents([.hour, .minute], from: start)
            let b: DateComponents = calendar.dateComponents([.hour, .minute], from: end)
            result.startMinute = (a.hour ?? 0) * 60 + (a.minute ?? 0)
            result.endMinute = (b.hour ?? 0) * 60 + (b.minute ?? 0)
        } else {
            result.endDay = max(first, calendar.startOfDay(for: end.addingTimeInterval(-1)))
        }
        return result
    }

    /// Même période, mêmes heures : déjà bloquée.
    static func isBlocked(_ block: HorBlock, in blocks: [HorBlock]) -> Bool {
        return blocks.contains {
            $0.startDay == block.startDay && $0.endDay == block.endDay && $0.startMinute == block.startMinute
                && $0.endMinute == block.endMinute && $0.weekdays.isEmpty
        }
    }

    static func intervals(_ state: EchCalendarState, hard: Bool) -> [EchBusy] {
        return state.busy.filter { $0.isHard == hard }.map { EchBusy(start: $0.start, end: $0.end) }
    }
}
