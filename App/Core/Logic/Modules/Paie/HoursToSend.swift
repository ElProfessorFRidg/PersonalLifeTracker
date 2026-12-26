import Foundation

/// Les heures à envoyer : le mois, ou la période de paie quand elle est réglée. Pur.
enum HoursToSend {
    /// Quelques jours après la clôture, on parle encore de la période finie.
    static let grace: Int = 4

    /// Celle qui se finit, ou celle qui vient de finir.
    static func interval(now: Date, closingDay: Int, calendar: Calendar) -> DateInterval {
        let current: DateInterval = ArgentPeriod.interval(containing: now, closingDay: closingDay, calendar: calendar)
        let since: Int = calendar.dateComponents([.day], from: current.start, to: calendar.startOfDay(for: now)).day ?? 0
        return since < grace ? ArgentPeriod.interval(containing: now, closingDay: closingDay, offset: -1, calendar: calendar) : current
    }

    /// Les deux derniers jours, et le premier d'après.
    static func isTime(now: Date, closingDay: Int, calendar: Calendar) -> Bool {
        let current: DateInterval = ArgentPeriod.interval(containing: now, closingDay: closingDay, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        return today == current.start || ArgentPeriod.daysBeforeClosing(current, now: now, calendar: calendar) <= 1
    }

    /// « du 21 au 20 », nil quand c'est un mois entier.
    static func span(_ interval: DateInterval, calendar: Calendar) -> String? {
        let last: Date = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        let from: Int = calendar.component(.day, from: interval.start)
        return from == 1 ? nil : "du \(from) au \(calendar.component(.day, from: last))"
    }

    // MARK: Ce qui se dit

    /// « Ma paie va du 21 au 20 », « la paie s'arrête le 20 » : le jour de clôture, 0 pour le dernier du mois. Nil pour autre chose.
    static func closingDay(_ text: String) -> Int? {
        let words: [String] = DonneesText.words(text)
        let said: String = words.joined(separator: " ")
        guard !text.contains("?"), !words.contains("combien"), words.count <= 14, DonneesText.months.allSatisfy({ !words.contains(DonneesText.fold($0)) }) else { return nil }
        let pay: String = "(?:paie|paye|payee|salaire|periode|heures|compte|comptee|comptees|comptes)"
        if let found = DonneesText.matches("\\b\(pay)\\b.* du (\\d{1,2})(?:er)? au (\\d{1,2})$", in: said).first, let from = Int(found[1]), let to = Int(found[2]), (1...31).contains(from), (1...31).contains(to) {
            if from == 1, to >= 28 { return 0 }
            return from == to + 1 ? to : nil
        }
        if let found = DonneesText.matches("^(?:la |ma )?(?:paie|paye|periode de paie|periode de paye) (?:s arrete|se cloture|se ferme|est arretee|cloture|finit) (?:toujours )?(?:le|au) (\\d{1,2})(?: du mois| de chaque mois)?$", in: said).first, let to = Int(found[1]), (1...31).contains(to) {
            return to == 31 ? 0 : to
        }
        return nil
    }

    static func closingTitle(_ day: Int) -> String {
        return day == 0 ? "Paie du 1er à la fin du mois" : "Paie du \(day + 1) au \(day)"
    }
}
