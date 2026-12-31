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

    /// Le planning avec chaque journée de cours en un seul bloc, du premier au dernier cours : la fin prévue est celle de la journée,
    /// pas celle du premier cours. Les révisions réservées et ce qui précède `from` restent tels quels.
    static func planned(_ shifts: [ShiftFact], classes: [ClassSlot], from: Date, calendar: Calendar) -> [ShiftFact] {
        var result: [ShiftFact] = shifts.filter { $0.activity != .education || $0.note == EcoleClasses.revisionNote || $0.start < from }
        var days: [Date: ShiftFact] = [:]
        for c in classes where c.end > c.start && c.start >= from {
            let day: Date = calendar.startOfDay(for: c.start)
            if var known = days[day] {
                known.start = min(known.start, c.start)
                known.end = max(known.end, c.end)
                days[day] = known
            } else {
                days[day] = ShiftFact(id: dayID(day), start: c.start, end: c.end, activity: .education, placeID: c.placeUID)
            }
        }
        result += Array(days.values)
        return result.sorted { (a: ShiftFact, b: ShiftFact) -> Bool in return a.start < b.start }
    }

    /// Toujours le même identifiant pour le même jour : « C'est normal » reste répondu.
    private static func dayID(_ day: Date) -> UUID {
        let seconds: UInt64 = UInt64(bitPattern: Int64(day.timeIntervalSince1970))
        let b: [UInt8] = (0..<8).map { UInt8(truncatingIfNeeded: seconds >> UInt64($0 * 8)) }
        return UUID(uuid: (0xC0, 0x55, 0, 0, 0, 0, 0, 0, b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]))
    }

    static func shifts(_ classes: [ClassSlot]) -> [ShiftFact] {
        return classes.map { ShiftFact(start: $0.start, end: $0.end, activity: .education, placeID: $0.placeUID) }
    }
}
