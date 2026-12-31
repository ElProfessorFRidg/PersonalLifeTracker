import Foundation

/// Une année civile à plat : vacances, fériés et aujourd'hui, en fractions de la largeur. Douze mois de même largeur. Pur.
struct YearRibbon: Equatable {
    let breaks: [ClosedRange<Double>]
    let holidays: [Double]
    /// Nil hors de l'année affichée.
    let today: Double?

    static func make(year: Int, breaks: [BreakSpan], holidays: [Date], now: Date, calendar: Calendar) -> YearRibbon {
        let spans: [ClosedRange<Double>] = breaks.compactMap { (span: BreakSpan) -> ClosedRange<Double>? in
            // La fin des vacances est comprise : le trait va jusqu'au lendemain.
            let after: Date = calendar.date(byAdding: .day, value: 1, to: span.end) ?? span.end
            let from: Double = position(span.start, year: year, calendar: calendar)
            let to: Double = position(after, year: year, calendar: calendar)
            return to > from ? from...to : nil
        }
        let isYear: Bool = calendar.component(.year, from: now) == year
        return YearRibbon(breaks: spans, holidays: holidays.map { position($0, year: year, calendar: calendar, isCentered: true) },
                          today: isYear ? position(now, year: year, calendar: calendar, isCentered: true) : nil)
    }

    /// 0 le 1er janvier, 1 le 31 décembre au soir. Une date d'une autre année va au bord.
    private static func position(_ date: Date, year: Int, calendar: Calendar, isCentered: Bool = false) -> Double {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        guard let own = c.year, let month = c.month, let day = c.day else { return 0 }
        if own != year { return own < year ? 0 : 1 }
        let length: Int = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        return (Double(month - 1) + (Double(day - 1) + (isCentered ? 0.5 : 0)) / Double(length)) / 12
    }
}
