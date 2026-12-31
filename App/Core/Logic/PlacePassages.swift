import Foundation

/// Un passage dans un lieu. `end` nil : départ pas vu.
struct PlacePassage: Equatable {
    let start: Date
    let end: Date?
}

/// Dernier passage dans un lieu, et sa phrase. Pur, Foundation seulement.
enum PlacePassages {
    /// iOS date une visite jusqu'à une heure à côté de l'entrée dans la zone : c'est le même passage.
    static let sameArrival: TimeInterval = 3600

    /// Tous les passages, du plus ancien au plus récent : le compteur, la liste et la phrase « Dernier passage » lisent les mêmes.
    /// `visits` : sessions et visites terminées. `noted`, `entries`, `exits` : journal de la zone, seule trace d'un lieu sans session (domicile, courses).
    static func all(visits: [PlaceVisitObservation], noted: [Date] = [], entries: [Date] = [], exits: [Date] = [], now: Date) -> [PlacePassage] {
        let known: [PlaceVisitObservation] = visits.filter { (v: PlaceVisitObservation) -> Bool in return v.arrival <= now }
            .sorted { (a: PlaceVisitObservation, b: PlaceVisitObservation) -> Bool in return a.arrival < b.arrival }
        var result: [PlacePassage] = []
        for v in known {
            // iOS peut livrer un même arrêt en deux morceaux qui se recouvrent.
            if let before = result.last, let end = before.end, v.arrival <= end {
                result[result.count - 1] = PlacePassage(start: before.start, end: max(end, v.departure))
            } else {
                result.append(PlacePassage(start: v.arrival, end: v.departure))
            }
        }
        let starts: [Date] = DetectionPlanning.visits(noted: noted, entries: entries, exits: exits).sorted()
        let seen: [Date] = (noted + entries).sorted()
        for (index, start) in starts.enumerated() {
            let next: Date = index + 1 < starts.count ? starts[index + 1] : Date.distantFuture
            let lastSeen: Date = seen.last(where: { (d: Date) -> Bool in return d >= start && d < next }) ?? start
            let exit: Date? = exits.filter { (d: Date) -> Bool in return d > lastSeen && d < next }.min()
            let same: Int? = result.lastIndex { (p: PlacePassage) -> Bool in
                return start >= p.start.addingTimeInterval(-sameArrival) && start <= (p.end ?? p.start)
            }
            if let i = same, let departure = result[i].end {
                // Même passage, vu deux fois. Une présence notée après le départ rouvre le passage.
                let end: Date? = lastSeen > departure ? exit : max(departure, exit ?? departure)
                result[i] = PlacePassage(start: min(start, result[i].start), end: end)
            } else if same == nil {
                // Une sortie vue après le passage suivant n'est pas la sienne.
                let follower: Date? = result.first(where: { (p: PlacePassage) -> Bool in return p.start > start })?.start
                let own: Date? = exit.flatMap { (d: Date) -> Date? in return d > (follower ?? Date.distantFuture) ? nil : d }
                result.append(PlacePassage(start: start, end: own))
                result.sort { (a: PlacePassage, b: PlacePassage) -> Bool in return a.start < b.start }
            }
        }
        return result
    }

    static func last(visits: [PlaceVisitObservation], noted: [Date] = [], entries: [Date] = [], exits: [Date] = [], now: Date) -> PlacePassage? {
        return all(visits: visits, noted: noted, entries: entries, exits: exits, now: now).last
    }

    /// Passages commencés pendant le mois de `now`.
    static func countThisMonth(_ passages: [PlacePassage], now: Date, calendar: Calendar) -> Int {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return 0 }
        return passages.filter { (p: PlacePassage) -> Bool in return p.start >= month.start && p.start < month.end }.count
    }

    /// « 10:05 à 11:20 », ou l'arrivée seule si le départ n'a pas été vu.
    static func hours(_ passage: PlacePassage, calendar: Calendar) -> String {
        let from: String = Formatting.clock(passage.start, calendar: calendar)
        guard let end = passage.end else { return from }
        return "\(from)\u{00A0}à\u{00A0}\(Formatting.clock(end, calendar: calendar))"
    }

    /// Présent, sans heure connue.
    static let hereText: String = "Tu y es"

    /// « Tu y es depuis 14:28 », « Hier, 14:28 à 18:03 », « Dim. 20, arrivée à 08:00 ».
    static func text(_ passage: PlacePassage?, isHere: Bool, now: Date, calendar: Calendar) -> String {
        if isHere {
            guard let p = passage, p.end == nil, now.timeIntervalSince(p.start) <= PlaceHereRules.arrivalMaxAge else { return hereText }
            let clock: String = Formatting.clock(p.start, calendar: calendar)
            return calendar.isDate(p.start, inSameDayAs: now) ? "Tu y es depuis \(clock)" : "Tu y es depuis hier, \(clock)"
        }
        guard let p = passage else { return "Pas encore de passage" }
        let from: String = "\(day(p.start, now: now, calendar: calendar)), "
        let clock: String = Formatting.clock(p.start, calendar: calendar)
        // Espaces insécables : si la ligne est trop courte, elle se coupe après le jour, jamais entre les deux heures.
        guard let end = p.end else { return from + "arrivée\u{00A0}à\u{00A0}\(clock)" }
        return from + "\(clock)\u{00A0}à\u{00A0}\(Formatting.clock(end, calendar: calendar))"
    }

    /// « Aujourd'hui », « Hier », « Dim. 20 », puis « Lun. 16 nov. ». Le quantième lève le doute : « Dimanche » tout seul se lirait comme le prochain.
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Aujourd'hui" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Hier" }
        let isRecent: Bool = now.timeIntervalSince(date) < 21 * 86_400
        let text: String = Formatting.formatter(isRecent ? "EEE d" : "EEE d MMM", calendar: calendar).string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
