import Foundation

/// Les cours d'une journée vus comme un créneau, pour comparer une arrivée et un départ du lycée à l'emploi du temps. Pur.
enum ClassDayRules {
    /// Du cours le plus proche de l'arrivée au cours le plus proche du départ. Sortir après le dernier cours du matin suit donc l'emploi du temps.
    /// `leaving` nil : présence en cours, la fin est celle du dernier cours du jour.
    static func slot(arrival: Date, leaving: Date?, placeID: UUID?, classes: [ClassSlot], calendar: Calendar) -> ShiftFact? {
        let day: [ClassSlot] = classes.filter { (c: ClassSlot) -> Bool in
            let samePlace: Bool = c.placeUID == nil || placeID == nil || c.placeUID == placeID
            return samePlace && calendar.isDate(c.start, inSameDayAs: arrival)
        }
        let first: ClassSlot? = day
            .filter { arrival >= $0.start.addingTimeInterval(-DetectionPlanning.earlyArrival) && arrival < $0.end }
            .min(by: { abs($0.start.timeIntervalSince(arrival)) < abs($1.start.timeIntervalSince(arrival)) })
        guard let start = first?.start else { return nil }
        let ends: [Date] = day.filter { $0.start >= start }.map { $0.end }
        let end: Date? = leaving.map { (date: Date) -> Date? in
            return ends.min(by: { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) })
        } ?? ends.max()
        guard let last = end else { return nil }
        return ShiftFact(start: start, end: last, activity: .education, placeID: placeID)
    }

    static func shifts(_ classes: [ClassSlot]) -> [ShiftFact] {
        return classes.map { ShiftFact(start: $0.start, end: $0.end, activity: .education, placeID: $0.placeUID) }
    }
}
