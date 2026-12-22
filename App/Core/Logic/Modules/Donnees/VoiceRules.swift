import Foundation

/// Une modification comprise dans une phrase, à confirmer avant d'écrire.
struct VoiceChange: Equatable, Identifiable {
    enum Action: Equatable {
        case setStart(Date)
        case setEnd(Date)
        case create(start: Date, end: Date, activity: ActivityType)
        case note(String)
        case activity(ActivityType)
    }

    let sessionID: UUID?
    let action: Action
    /// Question montrée avant d'écrire.
    let summary: String

    var id: String { return summary }
}

enum VoiceResult: Equatable {
    case change(VoiceChange)
    /// Deux lectures possibles (6 h ou 18 h) : l'utilisateur choisit.
    case choose(String, [VoiceChange])
    case failure(String)
}

/// Analyse de phrases dictées au clavier (section 77). Règles seulement, sans Speech.
enum VoiceRules {
    /// Au-delà, une lecture n'est pas crédible.
    static let maxHours: Double = 16
    static let examples: [String] = ["J'ai fini à 21 h 30 hier", "J'ai commencé à 9 h", "J'ai bossé de 9 h à 17 h samedi", "C'était des courses", "Ajoute une note : rush"]
    static let help: String = "J'ai pas compris. Essaie une phrase comme « J'ai fini à 21 h 30 hier »."

    private struct Clock {
        let hour: Int
        let minute: Int
        /// Écrit sur deux chiffres avec un zéro ("09") : c'est forcément le matin.
        let isPadded: Bool
    }

    static func parse(_ raw: String, facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        var text: String = DonneesText.fold(raw)
        if text.isEmpty { return .failure(help) }
        for form in ["apres-midi", "apres midi"] { text = text.replacingOccurrences(of: form, with: "aprem") }
        text = text.replacingOccurrences(of: "midi", with: "12 h").replacingOccurrences(of: "minuit", with: "0 h")
        let words: [String] = DonneesText.words(text)

        if let note = noteText(raw) { return addNote(note, words: words, facts: facts, now: now, calendar: calendar) }
        if let kind = changedActivity(text) { return changeActivity(kind, words: words, facts: facts, now: now, calendar: calendar) }

        if words.contains("demain") { return .failure("C'est dans le futur. Je ne corrige que des heures passées.") }
        let clocks: [Clock] = times(text)
        let isEnd: Bool = DonneesText.hasStem(words, ["fini", "termin", "parti", "sorti", "debauch", "quitt", "arret"])
        let isStart: Bool = DonneesText.hasStem(words, ["commenc", "arriv", "debut", "demarr", "embauch", "attaqu"])
        guard let first = clocks.first else {
            return .failure(isEnd || isStart ? "À quelle heure ? Redis-le avec l'heure, par exemple « à 21 h 30 »." : help)
        }
        let isRange: Bool = clocks.count >= 2 && (isStart == isEnd)
        if isRange { return create(from: first, to: clocks[1], words: words, facts: facts, now: now, calendar: calendar) }
        if isEnd == isStart { return .failure(help) }
        guard let session = target(words, facts: facts, now: now, calendar: calendar) else {
            return .failure("Je trouve aucune session à corriger ce jour-là. Tu peux en créer une : « J'ai bossé de 9 h à 17 h ».")
        }
        return isEnd ? moveEnd(session, to: first, words: words, facts: facts, now: now, calendar: calendar)
                     : moveStart(session, to: first, words: words, facts: facts, now: now, calendar: calendar)
    }

    // MARK: Lecture

    private static func times(_ text: String) -> [Clock] {
        let pattern: String = "(?<![0-9])([0-9]{1,2}) ?(?:heures?(?![a-z])|h(?![a-z])|:) ?([0-5][0-9](?![0-9]))?(?: ?(et demie?|et quart|moins le quart))?"
        return DonneesText.matches(pattern, in: text).compactMap { (m: [String]) -> Clock? in
            guard var hour = Int(m[1]), hour <= 24 else { return nil }
            var minute: Int = Int(m[2]) ?? 0
            if m[3].hasPrefix("et demi") { minute = 30 }
            if m[3] == "et quart" { minute = 15 }
            if m[3] == "moins le quart" {
                minute = 45
                hour = (hour + 23) % 24
            }
            return Clock(hour: hour % 24, minute: minute, isPadded: m[1].hasPrefix("0"))
        }
    }

    /// Minutes possibles depuis minuit. "6 h" sans précision peut être 6:00 ou 18:00.
    private static func readings(_ c: Clock, words: [String]) -> [Int] {
        let base: Int = c.hour * 60 + c.minute
        if c.hour == 0 || c.hour >= 12 || c.isPadded || words.contains("matin") { return [base] }
        if words.contains("soir") || words.contains("aprem") { return [base + 720] }
        return [base, base + 720]
    }

    private static func namedDay(_ words: [String], now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        if words.contains("hier") {
            let back: Int = words.contains("avant") ? -2 : -1
            return calendar.date(byAdding: .day, value: back, to: today)
        }
        if words.contains("aujourd") || words.contains("ce") && (words.contains("matin") || words.contains("soir") || words.contains("aprem")) { return today }
        return DonneesText.weekdayDate(words, now: now, calendar: calendar, future: false)
    }

    /// Le jour nommé : dernière session commencée ce jour-là. Sinon celle qui tourne, sinon la dernière des 36 dernières heures.
    private static func target(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> SessionFact? {
        if let day = namedDay(words, now: now, calendar: calendar) {
            return facts.sessions.last(where: { calendar.isDate($0.start, inSameDayAs: day) && $0.start <= now })
        }
        if let running = facts.running { return running }
        return facts.sessions.last(where: { $0.start <= now && now.timeIntervalSince($0.start) <= 36 * 3600 })
    }

    private static func at(_ minutes: Int, on day: Date, calendar: Calendar) -> Date {
        let start: Date = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: (minutes / 60) % 24, minute: minutes % 60, second: 0, of: start)
            ?? start.addingTimeInterval(Double(minutes) * 60)
    }

    private static func isCredible(start: Date, end: Date, now: Date) -> Bool {
        return end > start && end <= now && end.timeIntervalSince(start) <= maxHours * 3600
    }

    private static func isFree(start: Date, end: Date, except id: UUID?, facts: AppFacts, now: Date) -> Bool {
        return !facts.sessions.contains(where: { $0.id != id && $0.start < end && ($0.end ?? now) > start })
    }

    // MARK: Propositions

    private static func moveEnd(_ s: SessionFact, to clock: Clock, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        var changes: [VoiceChange] = []
        var clash: Bool = false
        for m in readings(clock, words: words) {
            var end: Date = at(m, on: s.start, calendar: calendar)
            if end <= s.start {
                let next: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: s.start)) ?? s.start
                end = at(m, on: next, calendar: calendar)
            }
            if !isCredible(start: s.start, end: end, now: now) { continue }
            if !isFree(start: s.start, end: end, except: s.id, facts: facts, now: now) { clash = true; continue }
            changes.append(VoiceChange(sessionID: s.id, action: .setEnd(end),
                                       summary: "Je mets la fin de ta session de \(s.activity.title.lowercased()) du \(DonneesText.day(s.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)) ?"))
        }
        return result(changes, clash: clash, impossible: "Cette heure ne colle pas : ta session a commencé à \(Formatting.clock(s.start, calendar: calendar)).")
    }

    private static func moveStart(_ s: SessionFact, to clock: Clock, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        var changes: [VoiceChange] = []
        var clash: Bool = false
        let end: Date = s.end ?? now
        for m in readings(clock, words: words) {
            let start: Date = at(m, on: s.start, calendar: calendar)
            if !isCredible(start: start, end: end, now: now) { continue }
            if !isFree(start: start, end: end, except: s.id, facts: facts, now: now) { clash = true; continue }
            changes.append(VoiceChange(sessionID: s.id, action: .setStart(start),
                                       summary: "Je mets le début de ta session de \(s.activity.title.lowercased()) du \(DonneesText.day(s.start, calendar: calendar)) à \(Formatting.clock(start, calendar: calendar)) ?"))
        }
        return result(changes, clash: clash, impossible: "Cette heure ne colle pas avec la fin de ta session, à \(Formatting.clock(end, calendar: calendar)).")
    }

    private static func result(_ changes: [VoiceChange], clash: Bool, impossible: String) -> VoiceResult {
        if changes.count > 1 { return .choose("Le matin ou le soir ?", changes) }
        if let only = changes.first { return .change(only) }
        return .failure(clash ? "Ça chevaucherait une autre session. Corrige-la d'abord." : impossible)
    }

    private static func create(from a: Clock, to b: Clock, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        let day: Date = namedDay(words, now: now, calendar: calendar) ?? calendar.startOfDay(for: now)
        let start: Date = at(a.hour * 60 + a.minute, on: day, calendar: calendar)
        var end: Date = at(b.hour * 60 + b.minute, on: day, calendar: calendar)
        if end <= start {
            let next: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) ?? day
            end = at(b.hour * 60 + b.minute, on: next, calendar: calendar)
        }
        if end > now { return .failure("Cette session finirait dans le futur. Précise le jour, par exemple « hier ».") }
        if !isCredible(start: start, end: end, now: now) { return .failure("Plus de 16 h d'affilée, ça me paraît faux. Redis-le avec les bonnes heures.") }
        if !isFree(start: start, end: end, except: nil, facts: facts, now: now) { return .failure("T'as déjà une session à ces heures-là. Corrige-la plutôt.") }
        let kind: ActivityType = AskRules.activity(words)
        return .change(VoiceChange(sessionID: nil, action: .create(start: start, end: end, activity: kind),
                                   summary: "J'ajoute une session de \(kind.title.lowercased()) le \(DonneesText.day(start, calendar: calendar)), de \(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)) ?"))
    }

    /// Texte après « note », dans la phrase d'origine (accents gardés).
    private static func noteText(_ raw: String) -> String? {
        let found: [[String]] = DonneesText.matches("(?is)^\\s*(?:ajoute(?:r)?|mets|met|nouvelle)\\s+(?:une\\s+|la\\s+)?note\\s*:?\\s*(.+)$", in: raw)
        guard let text = found.first?[1].trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    private static func addNote(_ note: String, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        // Les jours cités dans la note ne désignent pas la session : on prend la plus récente.
        guard let s = target([], facts: facts, now: now, calendar: calendar) else { return .failure("Je trouve aucune session récente où mettre cette note.") }
        return .change(VoiceChange(sessionID: s.id, action: .note(note),
                                   summary: "J'ajoute « \(note) » à ta session du \(DonneesText.day(s.start, calendar: calendar)) ?"))
    }

    private static func changedActivity(_ text: String) -> ActivityType? {
        let found: [[String]] = DonneesText.matches("c'(?:etait|est) (?:du |des |de la |un |les )?(taf|travail|boulot|cours|courses|perso|trajet)\\b", in: text)
        guard let word = found.first?[1] else { return nil }
        switch word {
        case "cours": return .education
        case "courses": return .shopping
        case "perso": return .personal
        case "trajet": return .travel
        default: return .work
        }
    }

    private static func changeActivity(_ kind: ActivityType, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        guard let s = target(words, facts: facts, now: now, calendar: calendar) else { return .failure("Je trouve aucune session récente à changer.") }
        if s.activity == kind { return .failure("Ta session du \(DonneesText.day(s.start, calendar: calendar)) est déjà en \(kind.title.lowercased()).") }
        return .change(VoiceChange(sessionID: s.id, action: .activity(kind),
                                   summary: "Je passe ta session du \(DonneesText.day(s.start, calendar: calendar)) de \(s.activity.title.lowercased()) à \(kind.title.lowercased()) ?"))
    }
}
