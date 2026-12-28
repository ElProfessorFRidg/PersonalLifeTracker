import Foundation

/// Une fiche de paie saisie sert partout : le net reçu du mois, et la part de net que l'app applique au brut. Pur.
enum SlipFeeds {
    /// Au-delà, la fiche porte autre chose que des cotisations : un acompte, un remboursement.
    static let credible: ClosedRange<Double> = 0.70...0.92
    static let slipsRead: Int = 3

    /// Le net de la fiche devient le net reçu de ce mois, sauf si t'as noté un autre montant toi-même.
    static func received(_ received: [String: Int], key: String, before: ArgentPayslip?, after: ArgentPayslip?) -> [String: Int] {
        var result: [String: Int] = received
        let isYours: Bool = received[key] != nil && received[key] != before?.netCents
        if !isYours { result[key] = after?.netCents }
        return result
    }

    /// La part de net des trois dernières fiches. Nil sans fiche qui donne le brut et le net.
    static func ratio(_ data: ArgentPayslipData) -> Double? {
        let found: [(month: String, gross: Int, net: Int)] = data.slips.compactMap { (key: String, slip: ArgentPayslip) in
            guard let gross = slip.grossCents, let net = slip.netCents, gross > 0, credible.contains(Double(net) / Double(gross)) else { return nil }
            return (String(key.suffix(7)), gross, net)
        }
        let last: [(month: String, gross: Int, net: Int)] = Array(found.sorted { $0.month > $1.month }.prefix(slipsRead))
        let gross: Int = last.reduce(0) { $0 + $1.gross }
        return gross == 0 ? nil : (Double(last.reduce(0) { $0 + $1.net }) / Double(gross) * 1000).rounded() / 1000
    }

    /// Le net reçu d'un mois entier. Nil s'il manque la paie d'un de tes jobs : un total à moitié vrai ne sert à rien.
    static func total(_ received: [String: Int], employerKeys: [String], month: Date, calendar: Calendar) -> Int? {
        let found: [Int?] = Set(employerKeys).map { received[$0 + "|" + ArgentPeriod.key(month, calendar: calendar)] }
        if found.isEmpty || found.contains(where: { $0 == nil }) { return nil }
        return found.reduce(0) { $0 + ($1 ?? 0) }
    }
}
