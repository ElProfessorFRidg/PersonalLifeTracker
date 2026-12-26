import Foundation

/// Module pay_date : ce que t'as reçu, mois par mois, à côté de ce que l'app attendait. Pur.
struct PaidMonth: Equatable, Identifiable {
    /// Premier jour du mois de paie.
    let month: Date
    let key: String
    let expectedCents: Int
    let receivedCents: Int?
    var id: String { return key }
}

enum PaidMonths {
    static let count: Int = 6

    /// Les derniers mois réglés, du plus vieux au plus récent. Un mois sans heures et sans montant ne sert à rien, sauf le dernier : c'est lui qu'on remplit.
    static func list(received: [String: Int], employerKey: String, last: Date, calendar: Calendar, expected: (Date) -> Int) -> [PaidMonth] {
        var result: [PaidMonth] = []
        for back in stride(from: count - 1, through: 0, by: -1) {
            let month: Date = ArgentPeriod.addMonths(-back, to: last, calendar: calendar)
            let key: String = employerKey + "|" + ArgentPeriod.key(month, calendar: calendar)
            let one: PaidMonth = PaidMonth(month: month, key: key, expectedCents: max(0, expected(month)), receivedCents: received[key])
            if back == 0 || one.expectedCents > 0 || one.receivedCents != nil { result.append(one) }
        }
        return result
    }

    enum Verdict: Equatable {
        case asExpected
        case less(Int)
        case more(Int)
    }

    /// L'attendu est une estimation : sous 3 %, ou cinq euros, c'est pareil.
    static func verdict(_ one: PaidMonth) -> Verdict? {
        guard let got = one.receivedCents, one.expectedCents > 0 else { return nil }
        let gap: Int = got - one.expectedCents
        if abs(gap) <= max(500, one.expectedCents * 3 / 100) { return .asExpected }
        return gap < 0 ? .less(-gap) : .more(gap)
    }

    /// Hauteur des barres, de 0 à 1.
    static func share(_ cents: Int, in list: [PaidMonth]) -> Double {
        let top: Int = list.map { max($0.expectedCents, $0.receivedCents ?? 0) }.max() ?? 0
        return top > 0 ? Double(cents) / Double(top) : 0
    }

    /// Reçu depuis janvier, pour cet employeur.
    static func yearTotal(received: [String: Int], employerKey: String, year: Int) -> Int {
        return received.filter { $0.key.hasPrefix("\(employerKey)|\(year)-") }.values.reduce(0, +)
    }
}
