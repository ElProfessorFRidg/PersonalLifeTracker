import Foundation

/// Le ticket d'une session de taf finie : ce qui compte, dans l'ordre d'un ticket de caisse. Pur.
struct ShiftTicket: Equatable, Identifiable {
    struct Line: Equatable {
        let label: String
        let value: String
    }

    /// Un ticket ne s'imprime tout seul que juste après le taf.
    static let freshSeconds: TimeInterval = 3 * 3600
    /// Une session lancée par erreur n'a pas de ticket.
    static let shortest: Int = 15

    let id: UUID
    let place: String
    let day: String
    let times: [Line]
    let worked: String
    /// Net estimé en centimes, nil sans taux.
    let netCents: Int?
    /// « 10 h 49 / 13 h », nil sans contrat.
    let week: String?
    /// Le combientième taf noté.
    let number: Int
    let goodbye: String
    /// Mot du tampon, nil un jour ordinaire.
    let stamp: String?
    /// Ce que lit un téléphone qui scanne le code-barres.
    let code: String

    /// La dernière session à imprimer : finie depuis moins de trois heures, confirmée, sans heure à choisir, et rien ne tourne.
    static func fresh(in facts: AppFacts, now: Date, calendar: Calendar) -> SessionFact? {
        if facts.sessions.contains(where: { $0.end == nil }) { return nil }
        guard let last = facts.sessions.filter({ $0.activity == .work && $0.isConfirmed }).max(by: { ($0.end ?? now) < ($1.end ?? now) }),
              let end = last.end, end <= now, now.timeIntervalSince(end) < freshSeconds, isPrintable(last, calendar: calendar) else { return nil }
        return last
    }

    static func isPrintable(_ session: SessionFact, calendar: Calendar) -> Bool {
        guard session.activity == .work, session.isConfirmed, let end = session.end else { return false }
        return session.exactMinutes(now: end) >= shortest
            && !SessionDurations.hasUnresolvedDoubt(start: session.start, end: end, chosenStart: session.chosenStart, chosenEnd: session.chosenEnd,
                                                    calendar: calendar)
    }

    /// `next` : le prochain taf. `week` : fait et contrat de la semaine, en minutes.
    init?(session: SessionFact, facts: AppFacts, netCents: Int?, week: (done: Int, quota: Int)?, next: Date?, calendar: Calendar) {
        guard ShiftTicket.isPrintable(session, calendar: calendar), let end = session.end else { return nil }
        id = session.id
        place = session.placeName.flatMap { $0.isEmpty ? nil : $0 } ?? "Taf"
        day = DonneesText.capitalized(DonneesText.dayTitle(session.start, calendar: calendar))
        var times: [Line] = [Line(label: "Arrivée", value: Formatting.clock(session.chosenStart ?? session.start, calendar: calendar)),
                             Line(label: "Départ", value: Formatting.clock(session.chosenEnd ?? end, calendar: calendar))]
        let pause: Int = Int(session.unpaid.reduce(0.0) { (sum: Double, one: BreakInterval) -> Double in
            sum + max(0, min(one.end ?? end, end).timeIntervalSince(max(one.start, session.start)))
        }) / 60
        if pause > 0 { times.append(Line(label: "Pause", value: Formatting.duration(minutes: pause))) }
        self.times = times
        let minutes: Int = session.countedMinutes(base: facts.base, now: end, calendar: calendar)
        worked = Formatting.duration(minutes: minutes)
        self.netCents = netCents
        self.week = week.flatMap { $0.quota > 0 ? "\(Formatting.duration(minutes: $0.done)) / \(Formatting.duration(minutes: $0.quota))" : nil }
        let all: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.isConfirmed && $0.end != nil }
        number = max(1, all.filter { $0.start <= session.start }.count)
        goodbye = ShiftTicket.goodbye(next: next, after: end, calendar: calendar)
        let longest: Int = all.filter { $0.id != session.id && $0.start < session.start }.map { $0.exactMinutes(now: end) }.max() ?? 0
        stamp = ShiftTicket.stamp(start: session.start, end: end, minutes: session.exactMinutes(now: end), longest: longest, number: number, calendar: calendar)
        code = String(format: "BRAVO %dH%02d", minutes / 60, minutes % 60)
    }

    /// « À demain, 18:00 ».
    static func goodbye(next: Date?, after end: Date, calendar: Calendar) -> String {
        guard let next = next, next > end else { return "À bientôt" }
        let clock: String = Formatting.clock(next, calendar: calendar)
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: end), to: calendar.startOfDay(for: next)).day ?? 0
        switch days {
        case ...0: return "À tout à l'heure, \(clock)"
        case 1: return "À demain, \(clock)"
        case 2...6: return "À \(Formatting.formatter("EEEE", calendar: calendar).string(from: next)), \(clock)"
        default: return DonneesText.ordinal("Au \(Formatting.formatter("d MMMM", calendar: calendar).string(from: next)), \(clock)")
        }
    }

    /// Un seul tampon, le plus rare d'abord.
    static func stamp(start: Date, end: Date, minutes: Int, longest: Int, number: Int, calendar: Calendar) -> String? {
        if number == 1 { return "Premier" }
        if number % 50 == 0 { return "\(number)e" }
        if SchoolCalendar.holidayName(start, calendar: calendar) != nil { return "Férié" }
        if number > 5 && minutes > longest { return "Record" }
        if calendar.component(.weekday, from: start) == 1 { return "Dimanche" }
        if !calendar.isDate(start, inSameDayAs: end) || calendar.component(.hour, from: end) >= 23 { return "Nuit" }
        return nil
    }
}

/// Code 39 : le code-barres le plus simple, lu par n'importe quel téléphone. Chaque signe fait neuf traits, dont trois larges.
enum Code39 {
    private static let signs: [Character: String] = [
        "0": "nnnwwnwnn", "1": "wnnwnnnnw", "2": "nnwwnnnnw", "3": "wnwwnnnnn", "4": "nnnwwnnnw",
        "5": "wnnwwnnnn", "6": "nnwwwnnnn", "7": "nnnwnnwnw", "8": "wnnwnnwnn", "9": "nnwwnnwnn",
        "A": "wnnnnwnnw", "B": "nnwnnwnnw", "C": "wnwnnwnnn", "D": "nnnnwwnnw", "E": "wnnnwwnnn",
        "F": "nnwnwwnnn", "G": "nnnnnwwnw", "H": "wnnnnwwnn", "I": "nnwnnwwnn", "J": "nnnnwwwnn",
        "K": "wnnnnnnww", "L": "nnwnnnnww", "M": "wnwnnnnwn", "N": "nnnnwnnww", "O": "wnnnwnnwn",
        "P": "nnwnwnnwn", "Q": "nnnnnnwww", "R": "wnnnnnwwn", "S": "nnwnnnwwn", "T": "nnnnwnwwn",
        "U": "wwnnnnnnw", "V": "nwwnnnnnw", "W": "wwwnnnnnn", "X": "nwnnwnnnw", "Y": "wwnnwnnnn",
        "Z": "nwwnwnnnn", "-": "nwnnnnwnw", ".": "wwnnnnwnn", " ": "nwwnnnwnn", "*": "nwnnwnwnn"
    ]

    /// Largeurs qui alternent trait et vide, en commençant par un trait. Un signe inconnu saute.
    static func bars(_ text: String, wide: Double = 2) -> [Double] {
        var widths: [Double] = []
        for sign in "*\(text.uppercased())*" {
            guard let pattern = signs[sign] else { continue }
            if !widths.isEmpty { widths.append(1) }
            widths += pattern.map { $0 == "w" ? wide : 1 }
        }
        return widths
    }
}
