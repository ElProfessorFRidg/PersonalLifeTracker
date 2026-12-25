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

    /// `visits` : sessions et visites terminées. `noted`, `entries`, `exits` : journal de la zone, seule trace d'un lieu sans session (domicile, courses).
    static func last(visits: [PlaceVisitObservation], noted: [Date] = [], entries: [Date] = [], exits: [Date] = [], now: Date) -> PlacePassage? {
        let visit: PlaceVisitObservation? = visits.filter { (v: PlaceVisitObservation) -> Bool in return v.arrival <= now }
            .max { (a: PlaceVisitObservation, b: PlaceVisitObservation) -> Bool in return a.arrival < b.arrival }
        let known: PlacePassage? = visit.map { (v: PlaceVisitObservation) -> PlacePassage in return PlacePassage(start: v.arrival, end: v.departure) }
        guard let start = DetectionPlanning.visits(noted: noted, entries: entries, exits: exits).max() else { return known }
        let lastSeen: Date = (noted + entries).max() ?? start
        let exit: Date? = exits.filter { (d: Date) -> Bool in return d > lastSeen }.min()
        guard let v = visit else { return PlacePassage(start: start, end: exit) }
        if start > v.departure { return PlacePassage(start: start, end: exit) }
        if start < v.arrival.addingTimeInterval(-sameArrival) { return known }
        // Même passage, vu deux fois. Une présence notée après le départ rouvre le passage.
        let end: Date? = lastSeen > v.departure ? exit : max(v.departure, exit ?? v.departure)
        return PlacePassage(start: min(start, v.arrival), end: end)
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
