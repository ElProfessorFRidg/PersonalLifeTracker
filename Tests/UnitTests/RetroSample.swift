import Foundation
@testable import PersonalLifeTracker

/// Une année inventée, assez riche pour avoir toutes les pages.
enum RetroSample {
    static func year(_ calendar: Calendar) -> Retro? {
        return RetroRules.make(.year, interval: FactPeriods.year(makeDate(calendar, 2026, 1, 1, 0, 0), calendar: calendar), facts: facts(calendar), gross: "≈\u{00A0}6\u{00A0}204\u{00A0}€",
                               now: makeDate(calendar, 2026, 12, 24, 9, 0), calendar: calendar)
    }

    /// Un mois de cette année-là, de 1 à 12.
    static func month(_ month: Int, _ calendar: Calendar) -> Retro? {
        return RetroRules.make(.month, interval: FactPeriods.month(makeDate(calendar, 2026, month, 1, 0, 0), calendar: calendar), facts: facts(calendar), gross: "≈\u{00A0}512\u{00A0}€",
                               now: makeDate(calendar, 2026, 12, 24, 9, 0), calendar: calendar)
    }

    /// Un été de saison, du 15 juin au 30 août.
    static func job(_ calendar: Calendar) -> Retro? {
        return RetroRules.make(contract: season(calendar), facts: facts(calendar), gross: "≈\u{00A0}3\u{00A0}412\u{00A0}€", now: makeDate(calendar, 2026, 8, 31, 9, 0), calendar: calendar)
    }

    static func season(_ calendar: Calendar) -> ContractFact {
        return ContractFact(kind: .saisonnier, start: makeDate(calendar, 2026, 6, 15, 0, 0), end: makeDate(calendar, 2026, 8, 30, 0, 0), weeklyHours: 24, hourlyGross: 12.31)
    }

    static func facts(_ calendar: Calendar) -> AppFacts {
        func at(_ day: Date, _ hour: Int, _ minute: Int) -> Date { return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day }
        let start: Date = makeDate(calendar, 2026, 1, 1, 0, 0)
        // Heures par jour travaillé, mois par mois : l'été est chargé, la fin d'année calme.
        let lengths: [Int] = [4, 4, 5, 4, 5, 7, 8, 8, 5, 4, 4, 3]
        var sessions: [SessionFact] = []
        for offset in 0..<355 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let month: Int = calendar.component(.month, from: day)
            let weekday: Int = calendar.component(.weekday, from: day)
            let isAway: Bool = offset >= 226 && offset < 240
            if weekday >= 2 && weekday <= 5 && month != 7 && month != 8 {
                sessions.append(SessionFact(activity: .education, start: at(day, 8, 0), end: at(day, 12, 0), placeName: "Lycée"))
            }
            if !isAway && (weekday == 7 || weekday == 1 || weekday == 4 || (weekday == 6 && offset % 3 == 0)) {
                let isDinner: Bool = weekday == 6
                let from: Date = at(day, isDinner ? 18 : 13, offset % 4 * 5)
                sessions.append(SessionFact(start: from, end: from.addingTimeInterval(Double(lengths[month - 1] * 60 + offset % 5 * 7) * 60),
                                            placeName: isDinner ? "Restaurant du port" : "Épicerie du centre"))
            }
            if weekday == 3 && offset % 2 == 0 {
                sessions.append(SessionFact(activity: .shopping, start: at(day, 17, 0), end: at(day, 18, 10), placeName: "Marché"))
            }
        }
        return AppFacts(sessions: sessions.sorted { $0.start < $1.start }, base: .exact)
    }
}
