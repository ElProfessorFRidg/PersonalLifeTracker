import Foundation

/// Des heures payées au taux normal alors que ta convention prévoit plusieurs cas : il ne manque que ton choix. Pur.
enum OpenRates {
    /// `days` : les jours travaillés du mois. Rien si la convention ne propose rien, ou si t'as déjà choisi.
    static func waiting(days: [Date], rules: ConventionRules, pack: ConventionPack, calendar: Calendar) -> [PackChoice.Rule] {
        var found: [PackChoice.Rule] = []
        if rules.sunday == nil, !pack.choices(for: .sunday).isEmpty, days.contains(where: { calendar.component(.weekday, from: $0) == 1 }) { found.append(.sunday) }
        // Sans choix, seul le 1er mai est majoré.
        let isOpen: Bool = rules.publicHoliday.map { $0.scope == PackHolidayRule.scopeMayFirstOnly } ?? true
        if isOpen, !pack.choices(for: .publicHoliday).isEmpty, days.contains(where: { isHoliday($0, calendar: calendar) }) { found.append(.publicHoliday) }
        return found
    }

    /// « Rien en plus » : un vrai choix, il ne se redemande pas.
    static func nothing(_ rule: PackChoice.Rule, in rules: ConventionRules) -> ConventionRules {
        var out: ConventionRules = rules
        switch rule {
        case .sunday: out.sunday = PackPercentRule(percent: 0, source: "Choisi par toi")
        case .publicHoliday: out.publicHoliday = PackHolidayRule(scope: PackHolidayRule.scopeAll, percent: 0, source: "Choisi par toi")
        case .night, .minimumRate: break
        }
        return out
    }

    private static func isHoliday(_ day: Date, calendar: Calendar) -> Bool {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        guard let year = c.year, let month = c.month, let number = c.day, !(month == 5 && number == 1) else { return false }
        return FrenchHolidays.isHoliday(year: year, month: month, day: number, scope: PackHolidayRule.scopeAll, calendar: calendar)
    }
}
