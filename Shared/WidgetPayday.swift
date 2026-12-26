import Foundation

extension WidgetSnapshot {
    /// Les prochains virements. Jamais un montant : tout le monde voit l'écran d'accueil.
    struct Payday: Codable, Equatable {
        /// Plusieurs d'avance : le widget reste juste sans ouvrir l'app.
        var dates: [Date]
        /// Le premier jour où le compte est à sec, avant le premier virement. Nil : ça tient, ou pas de solde noté.
        var dry: Date? = nil

        /// Un virement qui tombe aujourd'hui compte encore.
        func next(at now: Date, calendar: Calendar) -> Date? {
            let today: Date = calendar.startOfDay(for: now)
            return dates.filter { calendar.startOfDay(for: $0) >= today }.min()
        }

        func left(at now: Date, calendar: Calendar) -> Int? {
            return next(at: now, calendar: calendar).flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: $0)).day }
        }

        /// Une pièce par jour d'aujourd'hui à la veille du virement. Faux : ce jour-là, le compte est à sec.
        func coins(at now: Date, calendar: Calendar) -> [Bool] {
            guard let next = next(at: now, calendar: calendar), let left = left(at: now, calendar: calendar), left > 0 else { return [] }
            let isFirst: Bool = next == dates.min()
            return (0..<left).map { (index: Int) -> Bool in
                guard isFirst, let dry = dry, let day = calendar.date(byAdding: .day, value: index, to: calendar.startOfDay(for: now)) else { return true }
                return day < calendar.startOfDay(for: dry)
            }
        }

        static func title(_ left: Int) -> String {
            return left == 0 ? "C'est la paie" : (left == 1 ? "Paie demain" : "Paie dans \(left) jours")
        }
    }
}
