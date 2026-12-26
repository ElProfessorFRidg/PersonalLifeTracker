import Foundation

/// Une journée sur une ligne, où un créneau s'étire par ses bouts ou se déplace d'un bloc. Pur.
struct DayRuler: Equatable {
    enum Grip: Equatable { case start, end, whole }

    /// Ce que la ligne montre : la journée, élargie si le créneau en sort.
    let axis: DateInterval

    static let step: Double = 5 * 60
    static let shortest: Double = 15 * 60
    /// Un bord voisin attire à moins de huit minutes.
    static let magnet: Double = 8 * 60

    /// `others` : ce qui occupe déjà la journée.
    init(day: Date, block: DateInterval, others: [DateInterval], calendar: Calendar) {
        let midnight: Date = calendar.startOfDay(for: day)
        let next: Date = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight.addingTimeInterval(86_400)
        func hour(_ h: Double) -> Date { return midnight.addingTimeInterval(h * 3600) }
        let shown: [DateInterval] = [block] + others.filter { $0.end > midnight && $0.start < next }
        let first: Date = max(midnight, (shown.map { $0.start }.min() ?? block.start).addingTimeInterval(-1800))
        let last: Date = (shown.map { $0.end }.max() ?? block.end).addingTimeInterval(1800)
        let from: Date = min(hour(7), first)
        axis = DateInterval(start: from, end: max(from.addingTimeInterval(3600), max(hour(22), last)))
    }

    /// De 0 à gauche à 1 à droite.
    func position(_ date: Date) -> Double {
        return min(1, max(0, date.timeIntervalSince(axis.start) / axis.duration))
    }

    /// Les heures écrites sous la ligne : quatre ou cinq, jamais collées au bord.
    func hours(calendar: Calendar) -> [Date] {
        let every: Int = axis.duration > 20 * 3600 ? 6 : (axis.duration > 10 * 3600 ? 4 : 2)
        let midnight: Date = calendar.startOfDay(for: axis.start)
        return stride(from: 0, through: 48, by: every).map { midnight.addingTimeInterval(Double($0) * 3600) }
            .filter { position($0) > 0.03 && position($0) < 0.97 && $0 > axis.start && $0 < axis.end }
    }

    /// Le créneau après un glissement de `distance` sur une ligne de `width`. `latest` : pas de session dans le futur.
    func moved(_ grip: Grip, from block: DateInterval, distance: Double, width: Double, marks: [Date], latest: Date?) -> DateInterval {
        guard width > 0 else { return block }
        let shift: Double = distance / width * axis.duration
        let top: Date = min(axis.end, latest ?? axis.end)
        switch grip {
        case .start:
            let start: Date = snapped(block.start.addingTimeInterval(shift), marks)
            return DateInterval(start: min(block.end.addingTimeInterval(-DayRuler.shortest), max(axis.start, start)), end: block.end)
        case .end:
            let end: Date = snapped(block.end.addingTimeInterval(shift), marks)
            return DateInterval(start: block.start, end: max(block.start.addingTimeInterval(DayRuler.shortest), min(top, end)))
        case .whole:
            var start: Date = snapped(block.start.addingTimeInterval(shift), marks)
            // La fin aussi s'aimante : le créneau se cale avant ce qui suit.
            let end: Date = block.end.addingTimeInterval(shift)
            if let mark = near(end, marks), near(block.start.addingTimeInterval(shift), marks) == nil { start = mark.addingTimeInterval(-block.duration) }
            start = max(axis.start, min(start, top.addingTimeInterval(-block.duration)))
            return DateInterval(start: start, duration: block.duration)
        }
    }

    private func near(_ date: Date, _ marks: [Date]) -> Date? {
        return marks.filter { abs($0.timeIntervalSince(date)) <= DayRuler.magnet }.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
    }

    private func snapped(_ date: Date, _ marks: [Date]) -> Date {
        if let mark = near(date, marks) { return mark }
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / DayRuler.step).rounded() * DayRuler.step)
    }
}
