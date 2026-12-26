import Foundation

/// Délai de prévenance d'un temps partiel (section 129). Valeurs vérifiées par recherche web le 2026-12-22,
/// sur des sources secondaires (le texte officiel n'a pas pu être ouvert) : « à vérifier » reste affiché.
enum HorNoticeLaw {
    /// À défaut d'accord collectif : 7 jours ouvrés (C. trav. L3123-31).
    static let defaultWorkingDays: Int = 7
    /// Un accord collectif peut réduire, sans descendre sous 3 jours ouvrés (C. trav. L3123-24).
    static let floorWorkingDays: Int = 3
    static let sourceURL: String = "https://www.justice.fr/fiche/employeur-modifier-horaires-salarie-temps-partiel"
    static let checkedOn: String = "22 décembre 2026"
    /// Durée légale hebdomadaire : en dessous, le contrat est à temps partiel (C. trav. L3121-27).
    static let fullTimeWeeklyHours: Double = 35
}

enum HorNoticeRules {
    /// Lundi de Pâques et autres fériés de métropole (hors Alsace-Moselle).
    static func isHoliday(_ date: Date, calendar: Calendar) -> Bool {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else { return false }
        let fixed: [Int] = [101, 501, 508, 714, 815, 1101, 1111, 1225]
        if fixed.contains(m * 100 + d) { return true }
        guard let easter = easterSunday(y, calendar: calendar) else { return false }
        for offset in [1, 39, 50] {
            if let other = calendar.date(byAdding: .day, value: offset, to: easter), calendar.isDate(other, inSameDayAs: date) { return true }
        }
        return false
    }

    static func easterSunday(_ year: Int, calendar: Calendar) -> Date? {
        let a: Int = year % 19
        let b: Int = year / 100
        let c: Int = year % 100
        let g: Int = (b - (b + 8) / 25 + 1) / 3
        let h: Int = (19 * a + b - b / 4 - g + 15) % 30
        let l: Int = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
        let m: Int = (a + 11 * h + 22 * l) / 451
        let n: Int = h + l - 7 * m + 114
        return calendar.date(from: DateComponents(year: year, month: n / 31, day: n % 31 + 1))
    }

    /// Jours ouvrés (lundi à vendredi, hors fériés) pleins entre la réception et le jour du créneau, les deux exclus.
    static func workingDays(received: Date, shiftStart: Date, calendar: Calendar) -> Int {
        var day: Date = calendar.startOfDay(for: received)
        let end: Date = calendar.startOfDay(for: shiftStart)
        var count: Int = 0
        var steps: Int = 0
        while steps < 400 {
            steps += 1
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next < end else { break }
            day = next
            if HorBlockedRules.weekdayIndex(day, calendar: calendar) < 5 && !isHoliday(day, calendar: calendar) { count += 1 }
        }
        return count
    }

    /// Lundis des semaines qui ont au moins un créneau, dans l'ordre, 4 au plus.
    static func weeks(_ shifts: [ShiftFact], calendar: Calendar) -> [Date] {
        let mondays: Set<Date> = Set(shifts.map { PlanningRules.weekStart(for: $0.start, calendar: calendar) })
        return Array(mondays.sorted().prefix(4))
    }

    /// Clé stable d'une semaine : la date de son lundi, « 2026-11-16 ».
    static func weekKey(_ monday: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: monday)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func draft(shiftStart: Date, days: Int, calendar: Calendar) -> String {
        let when: String = DonneesText.dayTitle(shiftStart, calendar: calendar)
        let unit: String = days > 1 ? "jours ouvrés" : "jour ouvré"
        return "Bonjour, j'ai reçu mon créneau du \(when) avec \(days) \(unit) de préavis. Est-ce qu'on peut en parler ? Merci."
    }
}
