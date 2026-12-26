import Foundation

struct UntilPaydayData: Codable, Equatable {
    /// Ce qu'il y avait sur ton compte.
    var cents: Int? = nil
    var at: Date? = nil
    /// Ce que tu veux garder quoi qu'il arrive.
    var keep: Int = 0

    private static let file: JSONFileStore<UntilPaydayData> = JSONFileStore<UntilPaydayData>(fileName: "module_until_payday.json")

    static func load() -> UntilPaydayData { return file.load(defaultValue: UntilPaydayData()) }
    func save() { UntilPaydayData.file.save(self) }
}

/// « Je tiens jusqu'à la paie ? » : ton solde, moins ce qui part tout seul, divisé par les jours qui restent. Pur.
enum UntilPayday {
    static let moduleID: String = "until_payday"

    struct Day: Equatable, Identifiable {
        let date: Date
        /// Les abonnements qui partent ce jour-là.
        let leaving: [Subscription]
        /// Faux : le compte est déjà à sec.
        let isHeld: Bool
        var id: Date { return date }
    }

    struct Plan: Equatable {
        /// Sur le compte maintenant, d'après ton dernier solde.
        let balance: Int
        /// Ce qui part tout seul avant la paie.
        let leaving: Int
        let keep: Int
        /// D'aujourd'hui à la veille de la paie.
        let days: [Day]
        let payday: Date

        /// Négatif : il manque des sous.
        var free: Int { return balance - leaving - keep }
        var perDay: Int { return max(0, free) / max(1, days.count) }
        /// Le dernier jour où le compte tient. Nil : jusqu'au bout.
        var lastHeld: Day? { return days.contains { !$0.isHeld } ? days.last { $0.isHeld } : nil }
    }

    /// La prochaine paie, après aujourd'hui.
    static func payday(rule: ArgentPayDayRule, now: Date, calendar: Calendar) -> Date {
        let tomorrow: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return ArgentPayDay.next(after: tomorrow, rule: rule, calendar: calendar).date
    }

    /// Une paie est tombée depuis : le solde noté ne vaut plus rien.
    static func isStale(_ data: UntilPaydayData, rule: ArgentPayDayRule, now: Date, calendar: Calendar) -> Bool {
        guard let at = data.at else { return true }
        return payday(rule: rule, now: at, calendar: calendar) <= calendar.startOfDay(for: now)
    }

    static func plan(_ data: UntilPaydayData, rule: ArgentPayDayRule, subscriptions: SubscriptionsData, expenses: [ArgentExpense], now: Date, calendar: Calendar) -> Plan? {
        guard let cents = data.cents, let at = data.at, !isStale(data, rule: rule, now: now, calendar: calendar) else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let end: Date = payday(rule: rule, now: now, calendar: calendar)
        func after(_ date: Date) -> Date { return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date }
        // Le jour où tu notes ton solde, ce qui part est déjà parti.
        var gone: Int = expenses.filter { $0.date > at && $0.date <= now }.reduce(0) { $0 + $1.ownCents }
        var cursor: Date = after(at)
        while cursor <= today {
            gone += leaving(on: cursor, subscriptions, calendar: calendar).reduce(0) { $0 + $1.cents }
            cursor = after(cursor)
        }
        let balance: Int = cents - gone
        var days: [Day] = []
        var left: Int = balance
        cursor = today
        while cursor < end, days.count < 62 {
            // Aujourd'hui est déjà compté.
            let items: [Subscription] = cursor == today ? [] : leaving(on: cursor, subscriptions, calendar: calendar)
            left -= items.reduce(0) { $0 + $1.cents }
            let next: Date = after(cursor)
            days.append(Day(date: cursor, leaving: items, isHeld: left >= 0))
            cursor = next
        }
        let total: Int = days.reduce(0) { (sum: Int, day: Day) in sum + day.leaving.reduce(0) { $0 + $1.cents } }
        return Plan(balance: balance, leaving: total, keep: data.keep, days: days, payday: end)
    }

    private static func leaving(on day: Date, _ data: SubscriptionsData, calendar: Calendar) -> [Subscription] {
        return Subscriptions.open(data).filter { (item: Subscription) -> Bool in item.cents > 0 && item.anchor != nil && Subscriptions.next(item, now: day, calendar: calendar) == day }
    }

    /// Un achat, retiré du solde du moment.
    static func spent(_ cents: Int, plan: Plan, data: UntilPaydayData, now: Date) -> UntilPaydayData {
        var next: UntilPaydayData = data
        next.cents = plan.balance - cents
        next.at = now
        return next
    }

    // MARK: Lire

    /// « Il me reste 140 € sur mon compte », « j'ai 80 € en banque », « solde 210,50 ».
    static func read(_ line: String) -> Int? {
        if line.contains("?") || line.count > 90 { return nil }
        let text: String = " " + DonneesText.fold(line).replacingOccurrences(of: "\u{2019}", with: " ").replacingOccurrences(of: "'", with: " ") + " "
        let words: Set<String> = Set(DonneesText.words(line))
        let isAccount: Bool = !words.isDisjoint(with: ["compte", "banque", "solde", "bancaire"])
        let isMoney: Bool = text.contains("€") || !words.isDisjoint(with: ["euro", "euros", "balles"])
        guard isAccount || isMoney && text.contains(" il me reste "), words.isDisjoint(with: ["heure", "heures", "h", "jours", "conge", "conges", "cote", "epargne", "dois", "doit", "recu", "paie", "salaire", "objectif", "par"]) else { return nil }
        guard isAccount && words.contains("solde") || text.contains(" il me reste ") || text.contains(" j ai ") || text.contains(" compte est a ") || text.contains(" compte a ") else { return nil }
        let found: [[String]] = DonneesText.matches("(?<![\\d.,])(\\d{1,3}(?: \\d{3})|\\d{1,6})(?:[.,](\\d{1,2}))? ?(?:€|euros?|balles)?(\\d{2})?(?![\\d])", in: text)
        guard found.count == 1, let one = found.first, one.count > 3, let whole = Int(one[1].replacingOccurrences(of: " ", with: "")) else { return nil }
        let part: String = one[2].isEmpty ? one[3] : one[2]
        let cents: Int = part.isEmpty ? 0 : (part.count == 1 ? (Int(part) ?? 0) * 10 : Int(part) ?? 0)
        return whole * 100 + cents
    }

    // MARK: Dire

    /// « 8,40 € par jour », « Il manque 23 € ».
    static func title(_ plan: Plan, money: (Int) -> String) -> String {
        return plan.free < 0 ? "Il manque \(money(-plan.free))" : "\(money(plan.perDay)) par jour"
    }

    static func answer(_ words: [String], plan: Plan?, calendar: Calendar, money: (Int) -> String) -> String? {
        let text: String = " " + words.joined(separator: " ") + " "
        let asks: Bool = [" jusqu a la paie ", " jusqu a la paye ", " jusqu a ma paie ", " jusqu a ma paye ", " jusqu a la prochaine paie "].contains { text.contains($0) } && DonneesText.hasStem(words, ["tien", "tenir", "reste", "combien", "assez", "depens"])
            || text.contains(" je peux depenser ") || words.contains("combien") && !Set(words).isDisjoint(with: ["compte", "solde", "banque"])
        guard asks, !words.contains("heures"), !words.contains("jours") || text.contains(" depenser ") else { return nil }
        guard let plan = plan else { return "Dis-moi « il me reste 140 € sur mon compte »." }
        let date: String = DonneesText.day(plan.payday, calendar: calendar)
        if plan.free < 0 { return "Ça coince : il manque \(money(-plan.free)) avant la paie, \(date)." }
        return "\(money(plan.perDay)) par jour jusqu'à la paie, \(date)."
    }

    /// Sans montant : l'Accueil peut se lire par-dessus l'épaule.
    static func nudge(_ plan: Plan?, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let plan = plan, plan.free < 0 else { return nil }
        return ModuleNudge(id: "until_payday-\(Int(plan.payday.timeIntervalSince1970))", moduleID: moduleID, priority: 56, symbol: "figure.walk",
                           title: "Juste jusqu'à la paie", message: "Elle tombe \(DonneesText.day(plan.payday, calendar: calendar)).")
    }
}
