import Foundation

/// Mise en forme de l'écran Congés (vue seulement, aucune règle métier).
enum CongesFormat {
    /// Employeur dont un contrat couvre ce jour, sinon le premier qui a un contrat.
    static func employer(on day: Date, in employers: [Employer], calendar: Calendar) -> Employer? {
        let d: Date = calendar.startOfDay(for: day)
        return employers.first(where: { (e: Employer) -> Bool in
            e.contracts.contains(where: { (c: Contract) -> Bool in
                calendar.startOfDay(for: c.startDate) <= d && (c.endDate.map { calendar.startOfDay(for: $0) >= d } ?? true)
            })
        }) ?? employers.first(where: { !$0.contracts.isEmpty }) ?? employers.first
    }

    private static func frFormatter(_ pattern: String) -> DateFormatter {
        return Formatting.formatter(pattern, calendar: Calendar.current)
    }

    private static let numberFormatter: NumberFormatter = {
        let f: NumberFormatter = NumberFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        f.usesGroupingSeparator = false
        return f
    }()

    /// "12,5" ou "12", sans unité.
    static func number(_ value: Double) -> String {
        return numberFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// "12,5 jours", "1 jour", "0 jour".
    static func days(_ value: Double) -> String {
        let unit: String = abs(value) < 2 ? "jour" : "jours"
        return "\(number(value)) \(unit)"
    }

    /// "9 nov. 2026", "1er janv. 2027"
    static func date(_ date: Date) -> String {
        return DonneesText.ordinal(frFormatter("d MMM yyyy").string(from: date))
    }

    /// "31 mai 2027"
    static func longDate(_ date: Date) -> String {
        return DonneesText.ordinal(frFormatter("d MMMM yyyy").string(from: date))
    }

    /// "9 au 11 nov. 2026", "28 déc. 2026 au 2 janv. 2027", ou "9 nov. 2026" pour un seul jour.
    static func range(start: Date, end: Date, calendar: Calendar) -> String {
        if calendar.isDate(start, inSameDayAs: end) { return date(start) }
        let sameYear: Bool = calendar.component(.year, from: start) == calendar.component(.year, from: end)
        let sameMonth: Bool = sameYear && calendar.component(.month, from: start) == calendar.component(.month, from: end)
        let pattern: String = sameMonth ? "d" : (sameYear ? "d MMM" : "d MMM yyyy")
        let first: String = frFormatter(pattern).string(from: start)
        let last: String = frFormatter("d MMM yyyy").string(from: end)
        return DonneesText.ordinal("\(first) au \(last)")
    }

    static let monthNames: [String] = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre"
    ]

    static func monthName(_ month: Int) -> String {
        if month >= 1 && month <= 12 { return monthNames[month - 1] }
        return ""
    }

    /// Lit "2,5" ou "2.5". nil si vide ou illisible.
    static func parseDecimal(_ text: String) -> Double? {
        let trimmed: String = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }
}
