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

/// Un taux posé depuis un mois affiché.
struct PayRateChange: Equatable {
    /// Taux posés, chacun à sa date.
    let rates: [PayRateEntry]
    /// Le taux d'avant, remis le mois suivant.
    let restored: PayRateEntry?
    /// Les taux déjà datés de cette période sont remplacés. `end` nil : tous ceux d'après.
    let start: Date
    let end: Date?
}

/// Un taux et la période où il s'applique.
struct PayRatePeriod: Equatable {
    let entry: PayRateEntry
    /// Dernier jour. Nil : toujours en vigueur.
    let end: Date?
    let isSmic: Bool
    /// SMIC passé au-dessus de ce taux pendant la période.
    let higherSmic: Decimal?
}

extension PayRateRules {
    enum Span { case month, onward }

    /// Change le taux depuis le mois affiché. `rate` nil : le SMIC de l'époque, puis chaque nouvelle valeur à sa date.
    /// `.onward` s'arrête au prochain taux déjà enregistré après ce mois : une augmentation notée plus tard reste.
    static func change(month: Date, span: Span, rate: Decimal?, existing: [PayRateEntry], contractStart: Date,
                       override: Double = 0, calendar: Calendar) -> PayRateChange {
        let first: Date = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? calendar.startOfDay(for: month)
        let next: Date = calendar.date(byAdding: .month, value: 1, to: first) ?? first
        let contract: Date = calendar.startOfDay(for: contractStart)
        let start: Date = contract > first && contract < next ? contract : first
        let sorted: [PayRateEntry] = existing.sorted { $0.effectiveDate < $1.effectiveDate }
        let following: Date? = sorted.map { calendar.startOfDay(for: $0.effectiveDate) }.first(where: { $0 >= next })
        let end: Date? = span == .month ? next : following

        var rates: [PayRateEntry] = []
        if let rate = rate {
            rates = [PayRateEntry(effectiveDate: start, hourlyGross: rate)]
        } else {
            let own: Double? = start >= SmicReference.effectiveDate(calendar: calendar) ? override : nil
            rates = smicEntries(contractStart: start, override: own, calendar: calendar).filter { $0.effectiveDate < (end ?? Date.distantFuture) }
        }
        var restored: PayRateEntry? = nil
        if span == .month, following != next, let before = sorted.last(where: { $0.effectiveDate < next }), before.hourlyGross != rates.last?.hourlyGross {
            restored = PayRateEntry(effectiveDate: next, hourlyGross: before.hourlyGross)
        }
        return PayRateChange(rates: rates, restored: restored, start: start, end: end)
    }

    /// Mois suivant un taux déjà enregistré après `month`. Nil : le changement vaut jusqu'à aujourd'hui et après.
    static func nextChange(after month: Date, in existing: [PayRateEntry], calendar: Calendar) -> Date? {
        let first: Date = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
        let next: Date = calendar.date(byAdding: .month, value: 1, to: first) ?? first
        return existing.map { calendar.startOfDay(for: $0.effectiveDate) }.filter { $0 >= next }.min()
    }

    /// Du plus récent au plus ancien.
    static func periods(_ entries: [PayRateEntry], today: Date, calendar: Calendar) -> [PayRatePeriod] {
        let sorted: [PayRateEntry] = entries.sorted { $0.effectiveDate < $1.effectiveDate }
        let list: [PayRatePeriod] = sorted.enumerated().map { (index: Int, entry: PayRateEntry) -> PayRatePeriod in
            let end: Date? = index + 1 < sorted.count ? calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: sorted[index + 1].effectiveDate)) : nil
            let last: Date = max(entry.effectiveDate, end ?? today)
            let final: Decimal? = SmicReference.hourlyGross(on: last, calendar: calendar)
            return PayRatePeriod(entry: entry, end: end, isSmic: SmicReference.hourlyGross(on: entry.effectiveDate, calendar: calendar) == entry.hourlyGross,
                                 higherSmic: final.flatMap { $0 > entry.hourlyGross ? $0 : nil })
        }
        return list.reversed()
    }

    /// Depuis quand « au SMIC » : le début des taux qui n'ont jamais dépassé le SMIC de leur époque.
    static func smicStart(_ entries: [PayRateEntry], contractStart: Date, calendar: Calendar) -> Date {
        var start: Date? = nil
        for entry in entries.sorted(by: { $0.effectiveDate > $1.effectiveDate }) {
            guard let smic = SmicReference.hourlyGross(on: entry.effectiveDate, calendar: calendar), entry.hourlyGross <= smic else { break }
            start = calendar.startOfDay(for: entry.effectiveDate)
        }
        return start ?? PayCalculator.smicEffectiveDate(contractStart: contractStart, calendar: calendar)
    }

    /// Les hausses du SMIC arrivées depuis ton dernier taux au SMIC.
    static func newSmicEntries(after last: PayRateEntry, calendar: Calendar) -> [PayRateEntry] {
        return smicEntries(contractStart: last.effectiveDate, calendar: calendar).filter {
            $0.effectiveDate > calendar.startOfDay(for: last.effectiveDate) && $0.hourlyGross > last.hourlyGross
        }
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
