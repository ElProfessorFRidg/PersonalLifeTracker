import Foundation

/// Messages d'Accueil du groupe Argent : seulement quand c'est utile maintenant. Purs.
enum ArgentNudges {
    static func closing(data: ArgentPeriodData, employerKey: String, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard data.closingDays[employerKey] != nil else { return nil }
        let period: DateInterval = ArgentPeriod.interval(containing: now, closingDay: data.closingDay(employerKey), calendar: calendar)
        let left: Int = ArgentPeriod.daysBeforeClosing(period, now: now, calendar: calendar)
        guard left >= 0 && left <= 3 else { return nil }
        let key: String = ArgentPeriod.key(ArgentPeriod.closingMonth(of: period, calendar: calendar), calendar: calendar)
        let title: String = left == 0 ? "Clôture de paie ce soir" : "Clôture de paie dans \(left) j"
        return ModuleNudge(id: "pay_period-" + key, moduleID: "pay_period", priority: 70, symbol: "calendar.badge.clock",
                           title: title, message: "Vérifie tes heures tant que c'est encore temps.")
    }

    static func payDay(data: ArgentPayDateData, employerKey: String, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let rule = data.rules[employerKey] else { return nil }
        let next = ArgentPayDay.next(after: now, rule: rule, calendar: calendar)
        guard next.date == calendar.startOfDay(for: now) else { return nil }
        let key: String = ArgentPeriod.key(next.closingMonth, calendar: calendar)
        guard data.received[employerKey + "|" + key] == nil else { return nil }
        return ModuleNudge(id: "pay_date-" + key, moduleID: "pay_date", priority: 70, symbol: "banknote",
                           title: "Jour de paie", message: "Vérifie ton virement et note le montant.")
    }

    static func goal(data: ArgentSavingsData) -> ModuleNudge? {
        guard let g = data.goals.first(where: { $0.isReached }) else { return nil }
        return ModuleNudge(id: "savings-" + g.id, moduleID: "savings", priority: 40, symbol: "star.fill",
                           title: "Objectif atteint", message: g.name + " : la somme est là.")
    }

    static func tax(year: Int, incomeCents: Int, thresholdCents: Int) -> ModuleNudge? {
        let level: Int = ArgentTaxThreshold.level(incomeCents: incomeCents, thresholdCents: thresholdCents)
        guard level > 0 else { return nil }
        return ModuleNudge(id: "tax_threshold-\(year)-\(level)", moduleID: "tax_threshold", priority: 40, symbol: "percent",
                           title: level == 3 ? "Seuil fiscal étudiant dépassé" : "Tu approches du seuil fiscal étudiant",
                           message: "Estimation à vérifier sur impots.gouv.fr.")
    }
}
