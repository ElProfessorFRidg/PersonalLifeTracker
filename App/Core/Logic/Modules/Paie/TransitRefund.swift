import Foundation

/// La part de l'abonnement de transport que l'employeur doit payer : la moitié, au prorata sous un mi-temps.
/// Code du travail, articles L3261-2, R3261-1 et R3261-9, lus le 25 décembre 2026. À vérifier avec ta convention, elle peut donner plus.
enum TransitRefund {
    static let source: ContratSource = ContratSource(title: "Frais de transport (service-public F19846)",
                                                     url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F19846")
    /// La moitié de 35 h.
    static let halfTime: Double = 17.5
    /// En dessous, c'est un arrondi, pas un oubli.
    static let ignoredCents: Int = 100

    /// `weeklyHours` à zéro : contrat pas encore rempli, on compte la moitié.
    static func dueCents(passCents: Int, weeklyHours: Double) -> Int {
        guard passCents > 1 else { return 0 }
        let half: Double = Double(passCents) / 2
        let share: Double = isReduced(weeklyHours) ? weeklyHours / halfTime : 1
        return Int((half * share).rounded())
    }

    static func isReduced(_ weeklyHours: Double) -> Bool {
        return weeklyHours > 0 && weeklyHours < halfTime
    }

    /// Ce qui manque chaque mois, zéro si tu touches déjà ta part.
    static func missingCents(_ data: ArgentTravelData, weeklyHours: Double) -> Int {
        guard data.mode == .transit else { return 0 }
        let missing: Int = dueCents(passCents: data.passCents, weeklyHours: weeklyHours) - data.refundCents
        return missing >= ignoredCents ? missing : 0
    }
}
