import Foundation

/// Le film d'une journée : les lieux où tu as été, placés les uns par rapport aux autres, et où tu étais à chaque heure.
struct DayFilm: Equatable {
    struct Spot: Equatable {
        let id: UUID
        let name: String
        let activity: ActivityType
        /// De 0 à 1 dans le cadre, le nord en haut.
        var x: Double
        var y: Double
    }

    struct Stay: Equatable {
        let spot: Int
        let from: Double
        let to: Double
    }

    enum Moment: Equatable {
        case before(spot: Int)
        case at(spot: Int)
        /// `isKnown` : le trou est assez court pour être le trajet, sinon personne ne sait où tu étais.
        case moving(from: Int, to: Int, share: Double, isKnown: Bool)
        case after(spot: Int)
    }

    let spots: [Spot]
    let stays: [Stay]

    /// Au-delà, le trou entre deux lieux n'est plus un trajet.
    static let longestTrip: Double = Double(QuoTravelRules.maxTripMinutes) / 60
    /// Écart minimal entre deux lieux dans le cadre, pour que les noms ne se couvrent pas.
    static let closest: Double = 0.42

    static func make(day: Date, sessions: [SessionFact], places: [PlaceFact], now: Date, calendar: Calendar) -> DayFilm? {
        let start: Date = calendar.startOfDay(for: day)
        var spots: [Spot] = []
        var stays: [Stay] = []
        for session in sessions.sorted(by: { $0.start < $1.start }) {
            guard let place = places.first(where: { $0.id == session.placeID }) else { continue }
            let from: Double = min(24, max(0, session.start.timeIntervalSince(start) / 3600))
            let to: Double = min(24, max(0, (session.end ?? now).timeIntervalSince(start) / 3600))
            if to <= from { continue }
            let index: Int
            if let known = spots.firstIndex(where: { $0.id == place.id }) {
                index = known
            } else {
                index = spots.count
                spots.append(Spot(id: place.id, name: place.name, activity: session.activity, x: place.longitude * cos(place.latitude * .pi / 180), y: -place.latitude))
            }
            stays.append(Stay(spot: index, from: from, to: to))
        }
        if stays.isEmpty { return nil }
        return DayFilm(spots: framed(spots), stays: stays)
    }

    /// Les coordonnées ramenées dans le cadre sans déformer, puis écartées si deux lieux se touchent.
    static func framed(_ raw: [Spot]) -> [Spot] {
        var spots: [Spot] = raw
        let xs: [Double] = raw.map { $0.x }
        let ys: [Double] = raw.map { $0.y }
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return raw }
        let span: Double = max(right - left, bottom - top)
        for index in spots.indices {
            spots[index].x = span > 0 ? 0.5 + (raw[index].x - (left + right) / 2) / span : 0.5
            spots[index].y = span > 0 ? 0.5 + (raw[index].y - (top + bottom) / 2) / span : 0.5
        }
        if spots.count < 2 { return spots }
        for _ in 0..<40 {
            var hasMoved: Bool = false
            for a in 0..<(spots.count - 1) {
                for b in (a + 1)..<spots.count {
                    var dx: Double = spots[b].x - spots[a].x
                    var dy: Double = spots[b].y - spots[a].y
                    var distance: Double = (dx * dx + dy * dy).squareRoot()
                    if distance >= closest - 0.001 { continue }
                    if distance < 0.0001 {
                        // Au même endroit exact : l'un à côté de l'autre.
                        dx = 1
                        dy = 0
                        distance = 1
                    }
                    let real: Double = min(distance, (pow(spots[b].x - spots[a].x, 2) + pow(spots[b].y - spots[a].y, 2)).squareRoot())
                    let push: Double = (closest - real) / 2
                    spots[a].x = clamp(spots[a].x - dx / distance * push)
                    spots[a].y = clamp(spots[a].y - dy / distance * push)
                    spots[b].x = clamp(spots[b].x + dx / distance * push)
                    spots[b].y = clamp(spots[b].y + dy / distance * push)
                    hasMoved = true
                }
            }
            if !hasMoved { break }
        }
        return spots
    }

    /// Où écrire chaque nom : dessous, sinon dessus, à droite ou à gauche, là où il ne couvre ni un autre nom ni un lieu.
    static func plates(points: [CGPoint], sizes: [CGSize], frame: CGSize) -> [CGRect] {
        var kept: [CGRect] = []
        for (index, point) in points.enumerated() {
            let size: CGSize = sizes[index]
            func put(_ x: CGFloat, _ y: CGFloat) -> CGRect {
                return CGRect(x: max(8, min(frame.width - size.width - 8, x)), y: max(6, min(frame.height - size.height - 6, y)), width: size.width, height: size.height)
            }
            let choices: [CGRect] = [
                put(point.x - size.width / 2, point.y + 29), put(point.x - size.width / 2, point.y - 29 - size.height),
                put(point.x + 29, point.y - size.height / 2), put(point.x - 29 - size.width, point.y - size.height / 2)
            ]
            let taken: [CGRect] = kept + points.map { CGRect(x: $0.x - 24, y: $0.y - 24, width: 48, height: 48) }
            func covered(_ rect: CGRect) -> CGFloat {
                return taken.reduce(0) { (sum: CGFloat, other: CGRect) -> CGFloat in
                    let both: CGRect = rect.intersection(other)
                    return both.isNull ? sum : sum + both.width * both.height
                }
            }
            var best: CGRect = choices[0]
            for choice in choices.dropFirst() where covered(choice) < covered(best) - 0.5 { best = choice }
            kept.append(best)
        }
        return kept
    }

    private static func clamp(_ value: Double) -> Double {
        return min(1, max(0, value))
    }

    func moment(at hour: Double) -> Moment {
        guard let first = stays.first else { return .before(spot: 0) }
        if hour < first.from { return .before(spot: first.spot) }
        // Deux sessions qui se chevauchent : la dernière commencée.
        if let here = stays.last(where: { $0.from <= hour && hour < $0.to }) { return .at(spot: here.spot) }
        let past: Stay = stays.filter { $0.to <= hour }.max { $0.to < $1.to } ?? first
        guard let next = stays.first(where: { $0.from > hour }) else { return .after(spot: past.spot) }
        let gap: Double = max(0.001, next.from - past.to)
        return .moving(from: past.spot, to: next.spot, share: (hour - past.to) / gap, isKnown: gap <= DayFilm.longestTrip)
    }

    /// Ce que dit le film à cette heure.
    func caption(at hour: Double) -> String {
        switch moment(at: hour) {
        case .before(let spot): return "Avant : \(spots[spot].name)"
        case .at(let spot): return spots[spot].name
        case .after(let spot): return "Après : \(spots[spot].name)"
        case .moving(let from, let to, _, let isKnown):
            if from == to { return "Pause" }
            return isKnown ? "En route : \(spots[to].name)" : "Entre deux"
        }
    }

    /// Part du temps passé dans ce lieu déjà vue à cette heure, de 0 à 1.
    func share(of spot: Int, at hour: Double) -> Double {
        let mine: [Stay] = stays.filter { $0.spot == spot }
        let total: Double = mine.reduce(0) { $0 + $1.to - $1.from }
        if total <= 0 { return 0 }
        return mine.reduce(0) { $0 + max(0, min(hour, $1.to) - $1.from) } / total
    }

    /// Les lieux dans l'ordre, ceux déjà quittés pour un autre. Le dernier trajet n'est tracé qu'une fois commencé.
    func legs(at hour: Double) -> [(from: Int, to: Int, share: Double)] {
        var list: [(from: Int, to: Int, share: Double)] = []
        for (one, next) in zip(stays, stays.dropFirst()) where one.spot != next.spot && hour > one.to {
            let gap: Double = next.from - one.to
            list.append((from: one.spot, to: next.spot, share: gap <= 0 ? 1 : min(1, (hour - one.to) / gap)))
        }
        return list
    }

    /// Tout le temps passé quelque part, en minutes. Deux lieux en même temps ne comptent qu'une fois.
    var minutes: Int {
        var total: Double = 0
        var reached: Double = 0
        for stay in stays.sorted(by: { $0.from < $1.from }) {
            total += max(0, stay.to - max(stay.from, reached))
            reached = max(reached, stay.to)
        }
        return Int((total * 60).rounded())
    }

    /// Le film commence une demi-heure avant le premier lieu.
    var opening: Double { return max(0, (stays.first?.from ?? 0) - 0.5) }

    /// Une seconde de film avance d'autant d'heures : vite quand personne ne sait où tu étais.
    func speed(at hour: Double) -> Double {
        switch moment(at: hour) {
        case .at, .before: return 1.3
        case .moving(_, _, _, let isKnown): return isKnown ? 0.6 : 3
        case .after: return 4
        }
    }
}
