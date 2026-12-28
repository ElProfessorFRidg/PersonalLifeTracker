import Foundation

/// Tout ce qu'on te doit, réuni : heures pas payées, temps en plus noté « Non payé », frais avancés, part d'abonnement de transport. Pur.
enum OwedMoney {
    struct Line: Equatable, Identifiable {
        /// La fonction qui règle la ligne.
        let moduleID: String
        let symbol: String
        let title: String
        let detail: String
        let cents: Int

        var id: String { return moduleID }
    }

    /// Sous une heure d'écart, c'est un arrondi de paie.
    static let ignoredMinutes: Int = 60

    /// `gapMinutes` : dû moins payé sur les fiches saisies. `netPerHour` en centimes, zéro sans taux.
    static func lines(gapMinutes: Int, netPerHour: Int, expenses: [ArgentExpense], travel: ArgentTravelData, weeklyHours: Double,
                      smicCents: Int = 0, extraMinutes: Int = 0) -> [Line] {
        var found: [Line] = []
        let unpaid: Int = gapMinutes * netPerHour / 60
        if gapMinutes >= ignoredMinutes && unpaid > 0 {
            found.append(Line(moduleID: "pay_reconciliation", symbol: "clock.badge.exclamationmark", title: "Heures pas payées",
                              detail: "\(Formatting.duration(minutes: gapMinutes)) d'écart", cents: unpaid))
        }
        let extra: Int = extraMinutes * netPerHour / 60
        if extra > 0 {
            found.append(Line(moduleID: "extra_time", symbol: "clock.arrow.2.circlepath", title: "Temps en plus",
                              detail: "\(Formatting.duration(minutes: extraMinutes)) pas payé", cents: extra))
        }
        // Le détail et le message prêt sont dans « Message au taf ».
        if smicCents > 0 {
            found.append(Line(moduleID: "work_messages", symbol: "arrow.up.right.circle", title: "Taux sous le SMIC", detail: "Le rattrapage", cents: smicCents))
        }
        let owed: [ArgentExpense] = ArgentExpenses.owed(expenses)
        if !owed.isEmpty {
            found.append(Line(moduleID: "expenses", symbol: "arrow.uturn.left.circle", title: "Frais avancés",
                              detail: DonneesText.plural(owed.count, "frais à rembourser", "frais à rembourser"), cents: owed.reduce(0) { $0 + $1.ownCents }))
        }
        let transit: Int = TransitRefund.missingCents(travel, weeklyHours: weeklyHours)
        if transit > 0 {
            found.append(Line(moduleID: "travel_cost", symbol: "tram", title: "Transport", detail: "Chaque mois", cents: transit))
        }
        return found
    }

    /// Le temps noté « Non payé ». Un mois dont la fiche est saisie est déjà dans l'écart d'heures : jamais compté deux fois.
    static func extraMinutes(_ entries: [CTExtraEntry], slips: ArgentPayslipData, calendar: Calendar) -> Int {
        let checked: Set<String> = Set(slips.slips.filter { $0.value.paidMinutes != nil }.map { String($0.key.suffix(7)) })
        return entries.filter { $0.paid == "no" && !checked.contains(ArgentPeriod.key($0.date, calendar: calendar)) }.reduce(0) { $0 + $1.minutes }
    }

    static func totalCents(_ lines: [Line]) -> Int {
        return lines.reduce(0) { $0 + $1.cents }
    }
}
