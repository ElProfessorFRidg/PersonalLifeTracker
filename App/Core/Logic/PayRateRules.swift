import Foundation

/// Taux d'un contrat dans le temps, les mêmes pour tous les écrans. Foundation seulement.
enum PayRateRules {
    /// Taux du plus ancien au plus récent. Celui écrit dans le contrat vaut depuis son début, jusqu'au premier taux daté :
    /// ajouter un taux aujourd'hui ne laisse jamais les heures d'avant sans montant.
    static func entries(dated: [PayRateEntry], contractRate: Double?, contractStart: Date, calendar: Calendar) -> [PayRateEntry] {
        var list: [PayRateEntry] = dated.sorted { $0.effectiveDate < $1.effectiveDate }
        guard let rate = contractRate, rate > 0 else { return list }
        let start: Date = calendar.startOfDay(for: contractStart)
        if let first = list.first, calendar.startOfDay(for: first.effectiveDate) <= start { return list }
        list.insert(PayRateEntry(effectiveDate: start, hourlyGross: PayMath.decimal(rate)), at: 0)
        return list
    }

    /// Taux à montrer aujourd'hui : celui en vigueur, sinon le prochain.
    static func current(_ entries: [PayRateEntry], on day: Date, calendar: Calendar) -> PayRateEntry? {
        let today: Date = calendar.startOfDay(for: day)
        let sorted: [PayRateEntry] = entries.sorted { $0.effectiveDate < $1.effectiveDate }
        return sorted.last(where: { calendar.startOfDay(for: $0.effectiveDate) <= today }) ?? sorted.first
    }

    /// Date proposée pour un nouveau taux : le début du contrat pour le premier, aujourd'hui ensuite.
    static func proposedDate(hasRate: Bool, contractStart: Date, today: Date, calendar: Calendar) -> Date {
        let start: Date = calendar.startOfDay(for: contractStart)
        return hasRate ? max(start, calendar.startOfDay(for: today)) : start
    }

    /// « Je suis au SMIC » : chaque valeur officielle connue de l'app, à sa date, depuis le début du contrat.
    /// Rien avant la première valeur connue : l'app n'en invente pas.
    /// `override` : le SMIC saisi à la main dans l'app, seul et dès le début.
    static func smicEntries(contractStart: Date, override: Double? = nil, calendar: Calendar) -> [PayRateEntry] {
        let start: Date = calendar.startOfDay(for: contractStart)
        if let own = override, own > 0 { return [PayRateEntry(effectiveDate: start, hourlyGross: PayMath.decimal(own))] }
        let known: [(date: Date, cents: Int)] = SmicReference.history.compactMap { (item: (from: Int, cents: Int)) -> (date: Date, cents: Int)? in
            let parts: DateComponents = DateComponents(year: item.from / 10_000, month: item.from / 100 % 100, day: item.from % 100)
            guard let date = calendar.date(from: parts) else { return nil }
            return (calendar.startOfDay(for: date), item.cents)
        }
        var list: [PayRateEntry] = []
        for (index, item) in known.enumerated() {
            if index + 1 < known.count && known[index + 1].date <= start { continue }
            list.append(PayRateEntry(effectiveDate: max(start, item.date), hourlyGross: Decimal(item.cents) / 100))
        }
        return list
    }
}

extension ContractRules {
    /// Contrat suivi par défaut dans toute l'app : celui en cours, sinon le dernier commencé, sinon le prochain.
    static func followedIndex(in spans: [ContractSpan], at date: Date, calendar: Calendar) -> Int? {
        if let active = activeIndex(in: spans, at: date, calendar: calendar) { return active }
        let today: Date = calendar.startOfDay(for: date)
        let all: [(offset: Int, element: ContractSpan)] = Array(spans.enumerated())
        let started = all.filter { calendar.startOfDay(for: $0.element.start) <= today }
        if let last = started.max(by: { $0.element.start < $1.element.start }) { return last.offset }
        return all.min(by: { $0.element.start < $1.element.start })?.offset
    }
}
