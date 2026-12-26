import Foundation

/// Messages d'Accueil du groupe Argent : seulement quand c'est utile maintenant. Purs.
enum ArgentNudges {
    static func closing(data: ArgentPeriodData, employerKey: String, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard data.closingDays[employerKey] != nil else { return nil }
        let period: DateInterval = ArgentPeriod.interval(containing: now, closingDay: data.closingDay(employerKey), calendar: calendar)
        let left: Int = ArgentPeriod.daysBeforeClosing(period, now: now, calendar: calendar)
        guard left >= 0 && left <= 3 else { return nil }
        let key: String = ArgentPeriod.key(ArgentPeriod.closingMonth(of: period, calendar: calendar), calendar: calendar)
        let title: String = left == 0 ? "Clôture de paie ce soir" : "Clôture de paie dans \(DonneesText.plural(left, "jour", "jours"))"
        return ModuleNudge(id: "pay_period-" + key, moduleID: "pay_period", priority: 70, symbol: "calendar.badge.clock",
                           title: title, message: "Vérifie tes heures")
    }

    static func payDay(data: ArgentPayDateData, employerKey: String, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let rule = data.rules[employerKey] else { return nil }
        let next = ArgentPayDay.next(after: now, rule: rule, calendar: calendar)
        guard next.date == calendar.startOfDay(for: now) else { return nil }
        let key: String = ArgentPeriod.key(next.closingMonth, calendar: calendar)
        guard data.received[employerKey + "|" + key] == nil else { return nil }
        return ModuleNudge(id: "pay_date-" + key, moduleID: "pay_date", priority: 70, symbol: "banknote",
                           title: "Jour de paie", message: "Note le montant reçu")
    }

    static func goal(data: ArgentSavingsData) -> ModuleNudge? {
        guard let g = data.goals.first(where: { $0.isReached }) else { return nil }
        return ModuleNudge(id: "savings-" + g.id, moduleID: "savings", priority: 40, symbol: "star.fill",
                           title: "Objectif atteint", message: g.name)
    }

    /// La paie vient de tomber, aujourd'hui ou dans les trois jours d'avant : c'est le moment de remplir un bocal.
    static func saveNow(data: ArgentSavingsData, pay: ArgentPayDateData, employerKey: String, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let goal = data.goals.first(where: { !$0.isReached }), let rule = pay.rules[employerKey] else { return nil }
        let last = ArgentPayDay.next(after: ArgentPeriod.addDays(-3, to: now, calendar: calendar), rule: rule, calendar: calendar)
        guard last.date <= calendar.startOfDay(for: now) else { return nil }
        return ModuleNudge(id: "savings-pay-" + ArgentPeriod.key(last.closingMonth, calendar: calendar), moduleID: "savings", priority: 50, symbol: "eurosign.circle.fill",
                           title: "Remplis ton bocal", message: "Jour de paie, \(goal.name)")
    }

    /// Des frais remboursables avancés depuis deux semaines ou plus. Une fois par mois.
    static func owed(data: ArgentExpensesData, now: Date, calendar: Calendar) -> ModuleNudge? {
        let late: [ArgentExpense] = ArgentExpenses.owed(data.expenses).filter { $0.date <= ArgentPeriod.addDays(-14, to: now, calendar: calendar) }
        guard let first = late.first else { return nil }
        let day: DateComponents = calendar.dateComponents([.day, .month], from: first.date)
        let since: String = DonneesText.ordinal("\(day.day ?? 1) \(DonneesText.months[max(0, min(11, (day.month ?? 1) - 1))])")
        return ModuleNudge(id: "expenses-owed-" + ArgentPeriod.key(now, calendar: calendar), moduleID: "expenses", priority: 45, symbol: "arrow.uturn.left.circle.fill",
                           title: "On te doit de l'argent", message: "\(DonneesText.plural(late.count, "frais avancé", "frais avancés")) depuis le \(since)")
    }

    /// Un abonnement saisi, et la part de l'employeur pas touchée. Une seule fois : fermée, elle ne revient pas.
    static func transit(data: ArgentTravelData, weeklyHours: Double) -> ModuleNudge? {
        let missing: Int = TransitRefund.missingCents(data, weeklyHours: weeklyHours)
        guard missing > 0 else { return nil }
        return ModuleNudge(id: "travel_cost-refund", moduleID: "travel_cost", priority: 45, symbol: "tram.fill",
                           title: "Transport : une part à réclamer", message: "Ton employeur paie jusqu'à la moitié")
    }

    /// Ton taux est passé sous le SMIC. Une fois par montant du SMIC.
    static func smic(_ gap: SmicGap?) -> ModuleNudge? {
        guard let gap = gap else { return nil }
        return ModuleNudge(id: "work_messages-smic-\(gap.smicCents)", moduleID: "work_messages", priority: 75, symbol: "arrow.up.right.circle.fill",
                           title: "Ton taux est sous le SMIC", message: "\(WorkMessage.euros(gap.rateCents)) au lieu de \(WorkMessage.euros(gap.smicCents))")
    }

    static func tax(year: Int, incomeCents: Int, thresholdCents: Int) -> ModuleNudge? {
        let level: Int = ArgentTaxThreshold.level(incomeCents: incomeCents, thresholdCents: thresholdCents)
        guard level > 0 else { return nil }
        return ModuleNudge(id: "tax_threshold-\(year)-\(level)", moduleID: "tax_threshold", priority: 40, symbol: "percent",
                           title: level == 3 ? "Seuil fiscal étudiant dépassé" : "Tu approches du seuil fiscal étudiant",
                           message: "Estimation à vérifier")
    }
}
