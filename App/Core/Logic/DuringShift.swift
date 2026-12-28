import Foundation

/// Ce qu'on dit en plein service : « stop 14h », « je fais une heure de plus », « j'ai fini y a 20 min ». Ramené à la phrase que l'app sait déjà lire. Pur.
enum DuringShift {
    private static let clock: String = "(\\d{1,2} ?(?:h|heures?|:) ?(?:[0-5]\\d)?)"
    private static let length: String = "(?:(\\d{1,3}) ?(?:min(?:utes?)?|mn)|(\\d{1,2}|une) ?h(?:eures?)?(?: ?([0-5]\\d)|( et demie?))?|(une demi[- ]heure)|(un quart d['’]heure)|(trois quarts d['’]heure))"

    static func said(_ line: String, facts: AppFacts, now: Date, calendar: Calendar) -> String {
        let bare: String = line.trimmingCharacters(in: CharacterSet(charactersIn: " !."))
        if bare.count > 70 || bare.contains("?") && facts.running == nil { return line }
        func matched(_ pattern: String) -> [String]? {
            return DonneesText.matches("(?i)^(?:en fait,? |finalement,? |bon,? )?\(pattern)(?: finalement| ce soir| aujourd['’]hui)?[ ?]*$", in: bare).first
        }
        // « J'ai fini y a 20 min », « il y a 10 min j'ai débauché » : l'heure se calcule.
        let verb: String = "(j['’]ai (?:fini|termin[ée]|d[ée]bauch[ée]|commenc[ée]|embauch[ée])|je suis (?:arriv[ée]e?|partie?|sortie?))"
        let ago: String = "(?:il )?y a (?:environ )?"
        if let m = matched("\(verb) \(ago)\(length)"), let at = clock(before: minutes(m, from: 2), now: now, calendar: calendar) { return "\(m[1]) à \(at)" }
        if let m = matched("\(ago)\(length),? \(verb)"), let at = clock(before: minutes(m, from: 1), now: now, calendar: calendar), let verb = m.last { return "\(verb) à \(at)" }
        guard let running = facts.running else { return line }

        if let m = matched("(?:stop|arr[êe]te(?: la session| tout)?|mets (?:la )?fin|fin|termine(?: la session)?) (?:[àa] )?\(clock)") {
            return isPast(m[1], after: running.start, now: now, calendar: calendar) ? "j'ai fini à \(m[1])" : "je finis à \(m[1])"
        }
        if let m = matched("(?:je pars|je m['’]en vais|on me laisse partir|je peux partir|ils me laissent partir|je d[ée]colle) (?:[àa] )?\(clock)"), !bare.contains("?") { return "je finis à \(m[1])" }
        if matched("(?:je prends|je fais|je vais prendre|je pars pour) (?:ma |une )?(?:pause (?:de )?)?\(length)(?: de pause)?") != nil, bare.lowercased().contains("pause") { return "je prends ma pause" }
        // « Je fais une heure de plus » : la fin prévue, décalée d'autant.
        if let shift = facts.shifts.first(where: { $0.activity == running.activity && $0.start < now && $0.end > now }),
           let m = matched("(?:je (?:fais|reste|bosse|finis|pars|termine)|on me garde|ils me gardent) \(length) (?:de |en )?(plus t[ôo]t|plus tard|plus|moins|avance)"), let way = m.last?.lowercased() {
            let sign: Int = way == "moins" || way == "avance" || way.hasSuffix("tôt") || way.hasSuffix("tot") ? -1 : 1
            let end: Date = shift.end.addingTimeInterval(TimeInterval(sign * minutes(m, from: 1) * 60))
            if end > now { return "je finis à \(Formatting.clock(end, calendar: calendar).replacingOccurrences(of: ":", with: "h"))" }
        }
        if matched("(?:j['’]ai (?:gagn[ée]|fait) combien l[àa]|combien (?:j['’]ai (?:gagn[ée]|fait) l[àa]|l[àa]))") != nil {
            return bare.lowercased().contains("fait") ? "combien j'ai fait aujourd'hui" : "combien j'ai gagné aujourd'hui"
        }
        if matched("[çc]a fait combien (?:d['’]argent|de sous|d['’]euros)(?: depuis .{2,20})?") != nil { return "combien j'ai gagné aujourd'hui" }
        if matched("(?:c['’]est )?(?:dans )?combien de temps avant (?:la fermeture|la fin|de finir|que je finisse)") != nil || matched("la fermeture c['’]est dans combien(?: de temps)?") != nil { return "je finis dans combien de temps" }
        // « Je suis pas au taf », alors qu'une session tourne : l'enlever, avec confirmation.
        if running.activity == .work, matched("(?:mais )?(?:je (?:ne )?suis pas|j['’]suis pas) (?:au|à mon) (?:taf|taff|travail|boulot)(?: l[àa])?") != nil { return "supprime la session" }
        return line
    }

    /// Les sept groupes de `length`, à partir de celui-là.
    private static func minutes(_ m: [String], from index: Int) -> Int {
        guard m.count > index + 6 else { return 0 }
        if let only = Int(m[index]) { return only }
        if !m[index + 1].isEmpty { return (Int(m[index + 1]) ?? 1) * 60 + (Int(m[index + 2]) ?? 0) + (m[index + 3].isEmpty ? 0 : 30) }
        return !m[index + 4].isEmpty ? 30 : (!m[index + 5].isEmpty ? 15 : (!m[index + 6].isEmpty ? 45 : 0))
    }

    private static func clock(before minutes: Int, now: Date, calendar: Calendar) -> String? {
        guard minutes > 0, minutes <= 12 * 60 else { return nil }
        let at: Date = now.addingTimeInterval(TimeInterval(-minutes * 60))
        // « 09h05 » : jamais lu comme 21 h.
        return Formatting.clock(at, calendar: calendar).replacingOccurrences(of: ":", with: "h")
    }

    private static func isPast(_ said: String, after start: Date, now: Date, calendar: Calendar) -> Bool {
        let numbers: [Int] = said.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard let hour = numbers.first, hour < 24, let at = calendar.date(bySettingHour: hour, minute: numbers.count > 1 ? numbers[1] : 0, second: 0, of: now) else { return true }
        return at <= now && at > start || at > now && calendar.component(.hour, from: now) < 6 && hour > 12
    }
}
