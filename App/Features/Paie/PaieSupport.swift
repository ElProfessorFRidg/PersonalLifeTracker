import SwiftUI
import SwiftData

/// Règles, surcharges et primes d'un employeur, lues dans les fichiers du bundle et UserDefaults.
struct PaieRulesContext {
    let pack: ConventionPack
    let overrides: ConventionRules
    /// Règles réellement appliquées : tes valeurs, puis le pack.
    let rules: ConventionRules
    let employerKey: String
    let premiums: [PayPremium]
    let premiumsLoadFailed: Bool

    static func load(contract: Contract, defaults: UserDefaults = UserDefaults.standard) -> PaieRulesContext {
        let employer: Employer? = contract.employer
        let packs: [ConventionPack] = ConventionCatalog.bundled.packs
        let pack: ConventionPack = ConventionCatalog.pack(for: employer?.conventionID, in: packs)
        let overrides: ConventionRules = ConventionOverrides.load(packID: pack.id, defaults: defaults)
        let key: String = employer?.uid.uuidString ?? "none"
        let stored: PremiumLoad = PremiumStore.load(defaults: defaults)
        return PaieRulesContext(pack: pack,
                                overrides: overrides,
                                rules: ConventionOverrides.effectiveRules(pack: pack, overrides: overrides, contract: PaieData.fact(contract),
                                                                          history: PaieData.history(contract), calendar: Calendar.current),
                                employerKey: key,
                                premiums: PremiumStore.premiums(for: key, in: stored.premiums),
                                premiumsLoadFailed: stored.failed)
    }
}

/// Entrées de la paie pour un contrat (même règle que les outils Argent : `ArgentWorkedRules`).
enum PaieData {
    static func fact(_ c: Contract) -> ContractFact {
        return ContractFact(id: c.uid, kind: c.kind, start: c.startDate, end: c.endDate, weeklyHours: c.weeklyHours, hourlyGross: c.hourlyGrossRate, employerID: c.employer?.uid, placeIDs: c.placeUIDs)
    }

    /// Créneaux passés pendant un congé payé : payés, mais pas travaillés. Le relevé d'heures ne les compte pas.
    static func paidLeave(shifts: [ShiftFact], leaves: [LeaveFact], sessions: [PaySessionInput], contract: Contract, now: Date) -> [PaySessionInput] {
        return ArgentWorkedRules.paidLeave(shifts: shifts, leaves: leaves, employerID: contract.employer?.uid, history: history(contract), sessions: sessions, now: now,
                                           calendar: Calendar.current)
    }

    static func inputs(sessions: [WorkSession], contract: Contract) -> [PaySessionInput] {
        let unpaid: [UUID: [BreakInterval]] = UnpaidBreaks.bySession()
        let mine: ContractFact = fact(contract)
        let all: [ContractFact] = ((try? contract.modelContext?.fetch(FetchDescriptor<Contract>())) ?? []).map { (c: Contract) -> ContractFact in fact(c) }
        var list: [PaySessionInput] = []
        for s in sessions where s.activity == .work {
            if !ArgentWorkedRules.isPaid(place: s.place?.uid, start: s.startDate, by: mine, among: all, calendar: Calendar.current) { continue }
            list.append(PaySessionInput(id: s.uid, start: s.startDate, end: s.endDate,
                                        chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, isConfirmed: s.isConfirmed,
                                        unpaid: unpaid[s.uid] ?? []))
        }
        return list
    }

    /// Ses contrats chez le même employeur, le plus ancien d'abord.
    static func history(_ contract: Contract) -> [ContractFact] {
        let others: [ContractFact] = (contract.employer?.contracts ?? []).filter { $0.uid != contract.uid }.map { fact($0) }
        return JobHistory.own(fact(contract), in: others + [fact(contract)])
    }

    static func rateEntries(contract: Contract, payRates: [PayRate]) -> [PayRateEntry] {
        let known: [RateFact] = payRates.map { RateFact(contractID: $0.contractUID, effective: $0.effectiveDate, hourlyGross: $0.hourlyGross) }
        return JobHistory.rates(of: fact(contract), in: history(contract), rates: known, calendar: Calendar.current)
    }

    /// Première session du mois à confirmer ou à choisir, pour ouvrir sa semaine.
    static func firstToReview(_ sessions: [WorkSession], monthStart: Date, calendar: Calendar) -> Date? {
        let end: Date = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
        let waiting: [WorkSession] = sessions.filter { (s: WorkSession) -> Bool in
            guard s.activity == .work, let finish = s.endDate else { return false }
            return s.startDate < end && finish > monthStart && SessionRules.needsAnswer(s.listItem)
        }
        return waiting.map { $0.startDate }.min()
    }

    /// Taux d'aujourd'hui, le même dans Emploi, Paie et Taux horaires.
    static func currentRate(contract: Contract, payRates: [PayRate]) -> PayRateEntry? {
        return PayRateRules.current(rateEntries(contract: contract, payRates: payRates), on: Date(), calendar: Calendar.current)
    }
}

/// Textes des règles (vues seulement).
enum PaieRuleText {
    static let verifyHint: String = "À vérifier avec ta convention ou ta fiche de paie."
    static let userSource: String = "Saisi par toi"

    static func percent(_ value: Decimal) -> String {
        return percent(PayMath.double(value))
    }

    /// 25 donne "25 %", 12,5 donne "12,5 %" (espace insécable).
    static func percent(_ value: Double) -> String {
        let rounded: Double = (value * 100).rounded() / 100
        var text: String
        if rounded == rounded.rounded() {
            text = String(Int(rounded))
        } else {
            text = String(format: "%.2f", rounded)
            while text.hasSuffix("0") { text.removeLast() }
            text = text.replacingOccurrences(of: ".", with: ",")
        }
        return text + "\u{00A0}%"
    }

    static func signedPercent(_ value: Decimal) -> String {
        return "+" + percent(value)
    }

    static func bandTitle(_ band: Int, rule: PackOvertimeRule?) -> String {
        guard let o = rule, band >= 0, band < o.bands.count else { return "Heures sup" }
        let over: String = "Au-delà de " + Formatting.duration(minutes: o.weeklyThresholdMinutes)
        let b: PackOvertimeBand = o.bands[band]
        if b.isComplementary == true { return "Heures complémentaires" }
        if let limit = b.overMinutes {
            return "\(over), les \(Formatting.duration(minutes: limit)) suivantes"
        }
        return o.bands.count > 1 ? "\(over), ensuite" : over
    }

    static func lineTitle(_ line: PayRuleLine, rules: ConventionRules) -> String {
        var name: String
        if let band = line.band {
            name = line.category == .normal ? bandTitle(band, rule: line.overtime ?? rules.overtime) : line.category.title + " en heures sup"
        } else {
            name = line.category.title
        }
        return name + " " + signedPercent(line.percent)
    }

    /// Source de la règle qui explique une ligne.
    static func source(for line: PayRuleLine, rules: ConventionRules) -> String {
        var parts: [String] = []
        switch line.category {
        case .night: if let n = rules.night { parts.append(n.source) }
        case .sunday: if let s = rules.sunday { parts.append(s.source) }
        case .holiday: if let h = rules.publicHoliday { parts.append(h.source) }
        case .normal: break
        }
        if line.band != nil, let o = line.overtime ?? rules.overtime { parts.append(o.source) }
        if parts.isEmpty { return "Règle saisie par toi" }
        return parts.joined(separator: " ")
    }

    static func sourceWithDate(_ source: String, date: String?) -> String {
        if let d = date { return source + " Lu le " + day(d) + "." }
        return source
    }

    /// « 2026-12-23 » donne « 23/12/2026 ».
    static func day(_ iso: String) -> String {
        return iso.split(separator: "-").reversed().joined(separator: "/")
    }

    static func choice(_ c: PackChoice) -> String {
        guard c.rule != .minimumRate, let p = c.percent else { return c.title }
        return c.title + " : " + (p == 0 ? "aucune majoration" : rate(p))
    }

    /// « 1er mai », « 25 décembre ».
    static func holiday(_ d: PackHolidayDay) -> String {
        let months: [String] = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
        guard months.indices.contains(d.month - 1) else { return "" }
        return (d.day == 1 ? "1er" : String(d.day)) + " " + months[d.month - 1]
    }

    static func complementary(_ c: PackComplementaryRule) -> String {
        return c.firstPercent == c.beyondPercent ? rate(c.firstPercent) : rate(c.firstPercent) + ", puis " + rate(c.beyondPercent)
    }

    /// « Aucune » quand la convention ne prévoit rien, sinon « +20 % ».
    static func rate(_ value: Double) -> String {
        return value == 0 ? "Aucune" : "+" + percent(value)
    }

    static func window(_ start: Int, _ end: Int) -> String {
        return "de " + Formatting.clock(minutesFromMidnight: start) + " à " + Formatting.clock(minutesFromMidnight: end)
    }

    static func holidayScope(_ h: PackHolidayRule) -> String {
        return h.scope == PackHolidayRule.scopeMayFirstOnly ? "1er mai seulement" : "les 11 jours fériés"
    }

    static func overtimeSummary(_ o: PackOvertimeRule) -> String {
        var parts: [String] = ["au-delà de " + Formatting.duration(minutes: o.weeklyThresholdMinutes) + " par semaine"]
        for b in o.bands {
            if let limit = b.overMinutes {
                parts.append("+" + percent(b.percent) + " sur les " + Formatting.duration(minutes: limit) + " suivantes")
            } else {
                parts.append("+" + percent(b.percent) + " ensuite")
            }
        }
        return parts.joined(separator: ", ")
    }
}
