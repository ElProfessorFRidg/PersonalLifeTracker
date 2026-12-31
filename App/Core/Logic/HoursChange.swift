import Foundation

/// « Mon contrat passe à 20h à partir de lundi » : un avenant. Les semaines d'avant gardent leurs heures. Pur.
struct HoursChange: Equatable {
    let weeklyHours: Double
    /// Le premier jour aux nouvelles heures. Le début du contrat, ou avant : il est corrigé en entier.
    let from: Date

    static let fullTime: Double = 35
    /// Un contrat tout neuf : l'heure notée était sans doute fausse, il n'y a pas d'avant.
    private static let freshDays: Int = 14

    func isWhole(_ contract: ContractFact, calendar: Calendar) -> Bool { return from <= calendar.startOfDay(for: contract.start) }

    /// Depuis quand, si rien n'est dit : le lundi de cette semaine, comme les heures se comptent.
    static func proposedStart(contractStart: Date, now: Date, calendar: Calendar) -> Date {
        let start: Date = calendar.startOfDay(for: contractStart)
        let days: Int = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day ?? 0
        return days < freshDays ? start : PlanningRules.weekStart(for: now, calendar: calendar)
    }

    /// « 15 h 30 », « 20 h ».
    static func text(_ hours: Double) -> String { return ContractHoursText.hours(Int((hours * 60).rounded())) }

    // MARK: Lire

    private static let subject: String = "(?:mon |le |un |ce )?(?:nouveau )?(?:contrat|cdd|cdi|avenant)"

    /// Nil dès qu'un doute reste : « je passe à 18h » est une heure de la journée.
    static func read(_ query: String, contract: ContractFact?, now: Date, calendar: Calendar) -> HoursChange? {
        guard let contract = contract, !query.contains("?") else { return nil }
        let text: String = DonneesText.fold(query).replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
        let amount: String = "(?:(\\d{1,2})(?: ?h(?:eures?)? ?(\\d{2})?)?|(temps plein|plein temps|temps complet))( par semaine| ?/ ?semaine| la semaine(?! prochaine)| hebdo| semaine)?"
        let intros: [(pattern: String, isSure: Bool)] = [
            ("\(subject) (?:passe|repasse|est passe|va passer|passera|monte|descend|augmente|est maintenant|est|c'est|fait)(?: maintenant)?", true),
            ("(?:j'ai (?:signe |eu )?|signe )?(?:un |mon )?(?:avenant|contrat)", true),
            ("mes heures (?:de contrat |du contrat )?(?:passent|repassent|sont passees|vont passer|montent|descendent)", true),
            ("(?:je |j')(?:passe|repasse|suis passee?|vais passer|vais repasser|passerai|suis maintenant|suis)", false),
            ("(?:on m'a|ils m'ont|mon patron m'a|ma patronne m'a|mon chef m'a|ma cheffe m'a) (?:augmentee?|passee?|misee?|mis|montee?|baissee?|descendue?)", false)
        ]
        for intro in intros {
            let pattern: String = "^\(intro.pattern)(?: de (\\d{1,2}) ?(?:h|heures)?)?(?: a| en| de| pour)? \(amount)(?: (.{3,40}))?$"
            guard let found = DonneesText.matches(pattern, in: text).first, found.count > 6 else { continue }
            let isFull: Bool = !found[4].isEmpty
            guard let value = isFull ? fullTime : Double(found[2]).map({ $0 + (Double(found[3]) ?? 0) / 60 }), (1...60).contains(value) else { return nil }
            var rest: String = found[6].trimmingCharacters(in: .whitespaces)
            // « Je passe à 20h chez Léa » : au-delà de 23, ou dit « par semaine », c'est une durée.
            if !intro.isSure && !isFull && found[5].isEmpty && value < 24 && !isStart(rest) { return nil }
            if rest == "maintenant" || rest == "desormais" { rest = "" }
            let isPast: Bool = rest.hasPrefix("depuis") || text.contains("suis passe") || text.contains("est passe") || text.contains("sont passees") || text.contains("m'a ") || text.contains("m'ont ")
            let day: Date?
            if rest.isEmpty { day = contract.weeklyHours > 0 ? proposedStart(contractStart: contract.start, now: now, calendar: calendar) : contract.start } else {
                day = start(rest, isPast: isPast, now: now, calendar: calendar)
            }
            guard let from = day.map({ calendar.startOfDay(for: $0) }), contract.end.map({ from <= $0 }) ?? true else { return nil }
            return HoursChange(weeklyHours: value, from: max(from, calendar.startOfDay(for: contract.start)))
        }
        return nil
    }

    /// « Ma période d'essai finit le 15 février », « j'ai deux mois d'essai » : son dernier jour.
    static func trialEnd(_ query: String, contract: ContractFact?, now: Date, calendar: Calendar) -> Date? {
        guard let contract = contract, !query.contains("?") else { return nil }
        let text: String = DonneesText.fold(query).replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
        let first: Date = calendar.startOfDay(for: contract.start)
        let numbers: [String] = ["un", "deux", "trois", "quatre", "cinq", "six", "sept", "huit"]
        let length: String = "(\\d{1,3}|une?|\(numbers.dropFirst().joined(separator: "|"))) (jours?|semaines?|mois)"
        let trial: String = "(?:(?:ma |la )?periode d'essai|(?:mon |l')essai)"
        for pattern in ["^\(trial) (?:de |dure |est de |c'est |: ?)\(length)$", "^(?:j'ai |je suis en |on m'a mis )?\(length) (?:de periode )?d'essai$"] {
            guard let found = DonneesText.matches(pattern, in: text).first, let count = Int(found[1]) ?? (found[1] == "une" ? 1 : numbers.firstIndex(of: found[1]).map { $0 + 1 }) else { continue }
            let unit: Calendar.Component = found[2] == "mois" ? .month : .day
            let end: Date? = calendar.date(byAdding: unit, value: found[2].hasPrefix("semaine") ? count * 7 : count, to: first).flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
            return end.flatMap { isTrial($0, contract: contract, calendar: calendar) ? $0 : nil }
        }
        guard let found = DonneesText.matches("^(?:fin de |je suis en |en )?\(trial) (?:(?:se |s')?(?:finit|termine|arrete|finira|terminera)|va jusqu'(?:au)?|jusqu'(?:au)?|prend fin|:)? ?(?:au )?(.{3,30})$", in: text).first,
              let end = start(found[1], isPast: false, now: now, calendar: calendar), isTrial(end, contract: contract, calendar: calendar) else { return nil }
        return end
    }

    /// Huit mois au plus, renouvellement compris, et jamais après la fin du contrat.
    private static func isTrial(_ end: Date, contract: ContractFact, calendar: Calendar) -> Bool {
        guard let limit = calendar.date(byAdding: .month, value: 8, to: calendar.startOfDay(for: contract.start)) else { return false }
        return end >= calendar.startOfDay(for: contract.start) && end <= limit && (contract.end.map { end <= $0 } ?? true)
    }

    private static func isStart(_ rest: String) -> Bool {
        return !DonneesText.matches("^(?:a partir|des |depuis|en (?:\(monthNames)))", in: rest).isEmpty
    }

    private static let monthNames: String = DonneesText.months.map { DonneesText.fold($0) }.joined(separator: "|")

    /// « à partir du 1er février », « dès lundi », « en mars », « le mois prochain », « depuis septembre ».
    static func start(_ said: String, isPast: Bool, now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let text: String = said.replacingOccurrences(of: "^(?:a partir (?:de |du |d')?|des |depuis |a compter (?:de |du |d'))(?:le |la )?", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^(?:le|la|en|au|debut|au debut de|cette) ", with: "", options: .regularExpression)
        switch text {
        case "aujourd'hui", "maintenant", "ce jour": return today
        case "demain": return calendar.date(byAdding: .day, value: 1, to: today)
        case "semaine prochaine": return calendar.date(byAdding: .day, value: 7, to: monday)
        case "semaine", "cette semaine", "debut de semaine": return monday
        case "mois prochain": return calendar.date(byAdding: .month, value: 1, to: ArgentPeriod.monthStart(now, calendar: calendar))
        case "ce mois", "ce mois-ci", "debut du mois": return ArgentPeriod.monthStart(now, calendar: calendar)
        case "rentree": return nearest(day: 1, month: 9, year: nil, isPast: isPast, today: today, calendar: calendar)
        default: break
        }
        if let found = DonneesText.matches("^(\(DonneesText.weekdays.joined(separator: "|")))( prochain| dernier)?$", in: text).first, let index = DonneesText.weekdays.firstIndex(of: found[1]) {
            let ahead: Int = (index + 1 - calendar.component(.weekday, from: today) + 7) % 7
            let isBack: Bool = found[2] == " dernier" || (isPast && found[2].isEmpty)
            return calendar.date(byAdding: .day, value: isBack ? (ahead == 0 ? (found[2].isEmpty ? 0 : -7) : ahead - 7) : (ahead == 0 && !found[2].isEmpty ? 7 : ahead), to: today)
        }
        if let found = DonneesText.matches("^(\(monthNames))(?: (\\d{4}))?$", in: text).first, let index = DonneesText.months.firstIndex(where: { DonneesText.fold($0) == found[1] }) {
            return nearest(day: 1, month: index + 1, year: Int(found[2]), isPast: isPast, today: today, calendar: calendar)
        }
        let dated: String = "^(?:(?:\(DonneesText.weekdays.joined(separator: "|"))) )?(\\d{1,2})(?:er)?(?:/(\\d{1,2})| (\(monthNames)))(?:[/ ](\\d{2,4}))?$"
        guard let date = DonneesText.matches(dated, in: text).first, let day = Int(date[1]) else { return nil }
        guard let month = Int(date[2]) ?? DonneesText.months.firstIndex(where: { DonneesText.fold($0) == date[3] }).map({ $0 + 1 }) else { return nil }
        return nearest(day: day, month: month, year: Int(date[4]).map { $0 < 100 ? 2000 + $0 : $0 }, isPast: isPast, today: today, calendar: calendar)
    }

    /// Sans année : la dernière fois si c'est déjà fait, sinon la prochaine. Passé de peu, c'est celle-là.
    private static func nearest(day: Int, month: Int, year: Int?, isPast: Bool, today: Date, calendar: Calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        func on(_ year: Int) -> Date? {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)), calendar.component(.day, from: date) == day else { return nil }
            return date
        }
        if let year = year { return on(year) }
        let now: Int = calendar.component(.year, from: today)
        let all: [Date] = [now - 1, now, now + 1].compactMap { on($0) }
        if isPast { return all.last { $0 <= today } }
        return all.first { $0 > today.addingTimeInterval(-45 * 86_400) }
    }
}
