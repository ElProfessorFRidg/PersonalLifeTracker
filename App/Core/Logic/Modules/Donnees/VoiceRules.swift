import Foundation

/// Une modification comprise dans une phrase, à confirmer avant d'écrire.
struct VoiceChange: Equatable, Identifiable {
    enum Action: Equatable {
        case setStart(Date)
        case setEnd(Date)
        case setRange(start: Date, end: Date)
        case create(start: Date, end: Date, activity: ActivityType)
        /// Une session qui tourne encore, démarrée plus tôt.
        case begin(start: Date, activity: ActivityType)
        case note(String)
        case pause(start: Date, end: Date)
        /// « Enlève la pause d'hier » : la session reste.
        case noPause
        case activity(ActivityType)
        case delete
    }

    let sessionID: UUID?
    let action: Action
    /// Question montrée avant d'écrire.
    let summary: String
    /// « avec 1h de pause » : durée dite, placée au milieu de la session.
    var pauseMinutes: Int? = nil
    /// Le lieu d'une session ajoutée, quand il est dit ou au planning. Sans lui, avec deux jobs, elle n'aurait pas de taux.
    var placeID: UUID? = nil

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
    static let examples: [String] = ["J'ai fini à 21 h 30 hier", "J'ai commencé à 9 h", "J'ai bossé de 9 h à 17 h samedi", "J'ai pas bossé hier", "C'était des courses", "Ajoute une note : rush"]
    static let help: String = "J'ai pas compris. Essaie une phrase comme « J'ai fini à 21 h 30 hier »."

    private struct Clock {
        let hour: Int
        let minute: Int
        /// Écrit sur deux chiffres avec un zéro ("09") : c'est forcément le matin.
        let isPadded: Bool
    }

    static func parse(_ raw: String, facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        guard case .change(let change) = read(raw, facts: facts, now: now, calendar: calendar) else { return read(raw, facts: facts, now: now, calendar: calendar) }
        let start: Date
        switch change.action {
        case .create(let begun, _, .work): start = begun
        case .begin(let begun, .work): start = begun
        default: return .change(change)
        }
        let said: PlaceFact? = AskJobs.place(DonneesText.words(raw), facts: facts)
        let planned: UUID? = facts.shifts.first { $0.activity == .work && $0.placeID != nil && abs($0.start.timeIntervalSince(start)) < 2 * 3_600 }?.placeID
        guard let place = said ?? facts.place(planned) else { return .change(change) }
        // « …, Le Zinc ? » : seulement quand il y a le choix.
        let hasChoice: Bool = facts.places.filter { $0.type == .taf }.count > 1
        let summary: String = hasChoice && change.summary.hasSuffix(" ?") ? String(change.summary.dropLast(2)) + ", \(place.name) ?" : change.summary
        return .change(VoiceChange(sessionID: change.sessionID, action: change.action, summary: summary, pauseMinutes: change.pauseMinutes, placeID: place.id))
    }

    private static func read(_ raw: String, facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        var text: String = DonneesText.fold(raw)
        if text.isEmpty { return .failure(help) }
        for form in ["apres-midi", "apres midi"] { text = text.replacingOccurrences(of: form, with: "aprem") }
        // « Ce midi j'ai fini à 15h20 » : le service de midi, pas l'heure.
        if !times(text).isEmpty || !DonneesText.matches("\\d ?(?:min|mn)\\b", in: text).isEmpty {
            text = text.replacingOccurrences(of: "\\b(?<!a |vers |jusqu'a |de )(ce|hier|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)( dernier)? midi\\b(?! ?(?:a|et|-|jusqu'a) ?(?:\\d|minuit))", with: "$1$2 dej", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "midi", with: "12 h").replacingOccurrences(of: "minuit", with: "0 h")
        // « J'ai oublié ma pause hier, 30 min » : la durée se remet avec le mot.
        text = text.replacingOccurrences(of: "\\boublie (?:de noter |de mettre )?(?:ma |la |une )?pause( [a-z' ]{0,20}?)?,? ?(?:de )?(\\d{1,3} ?(?:min(?:utes?)?|mn)|une heure|1 ?h)$", with: "pris une pause de $2$1", options: .regularExpression)
        // « J'ai mangé 45 min hier » : une pause. « Mangé à 12h » et « mangé de 12h à 13h » ont leurs propres heures.
        text = text.replacingOccurrences(of: "\\b(?:mange|dejeune|dine) (?:pendant |en )?(\\d{1,3} ?(?:min(?:utes?)?|mn)|une demi[- ]heure|une heure|1 ?h(?! ?\\d))\\b(?! (?:avant|apres|plus))", with: "pris une pause de $1", options: .regularExpression)
        // « 2h sup samedi », « heures sup 2h » : la fin bouge d'autant.
        text = text.replacingOccurrences(of: "\\bheures? sup(?:p|plementaires?)? (?:de )?(\\d{1,2} ?h(?:eures?)?(?: ?[0-5]\\d)?)\\b(?! ?(?:a|-) ?\\d)", with: "$1 de plus", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\b((?:\\d{1,2}|une) ?h(?:eures?)?(?: ?[0-5]\\d)?) sup(?:p|plementaires?)?\\b", with: "$1 de plus", options: .regularExpression)
        // « Ma pause a duré 45 min », « deux pauses de 15 min » : une seule durée.
        text = text.replacingOccurrences(of: "\\b(?:ma|la) pause( [a-z' ]{0,20}?)? (?:a dure|a fait|etait de|faisait) (?=\\d{1,3} ?(?:min|mn)|une (?:heure|demi)|1 ?h)(.{2,16}?)( (?:hier|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|aujourd'hui))?$", with: "pris une pause de $2$1$3", options: .regularExpression)
        if let two = DonneesText.matches("\\b(2|deux|3|trois) pauses? (?:de |d')(\\d{1,2}) ?(?:min(?:utes?)?|mn)\\b", in: text).first, let each = Int(two[2]) {
            text = text.replacingOccurrences(of: two[0], with: "une pause de \(each * (two[1] == "2" || two[1] == "deux" ? 2 : 3)) min")
        }
        if dropsPause(text), times(text).isEmpty { return dropPause(DonneesText.words(text), facts: facts, now: now, calendar: calendar) }
        let pause: Int? = pauseMinutes(text)
        if pause != nil {
            for form in [pausePattern, pauseFirstPattern] { text = text.replacingOccurrences(of: form, with: " ", options: .regularExpression) }
        }
        // « J'ai bossé de 9 à 17 » : les deux « h » manquent.
        if DonneesText.hasStem(DonneesText.words(text), ["boss", "travaill", "taff"]), times(text).isEmpty {
            text = text.replacingOccurrences(of: "\\b(?:de |entre )?(\\d{1,2}) ?(?:a|et|-) ?(\\d{1,2})\\b(?! ?(?:h\\b|heure|:|min|mn|€|euro|balle|km|jour|janv|fevr|mars|avril|mai|juin|juil|aout|sept|octo|nove|dece))", with: "de $1 h a $2 h", options: .regularExpression)
        }
        // « En retard de 10 min » se lit comme « 10 min de retard ».
        text = text.replacingOccurrences(of: "\\ben (retard|avance) (?:de |d')?((?:\\d{1,3}|une?) ?[a-z' -]*?(?:min(?:utes?)?|mn|h(?:eures?)?(?: ?[0-5]\\d)?))\\b", with: "$2 de $1", options: .regularExpression)
        let words: [String] = DonneesText.words(text)

        if let note = noteText(raw) { return addNote(note, words: words, facts: facts, now: now, calendar: calendar) }
        // « C'était pas du taf » : quoi, alors ?
        if !DonneesText.matches("^(?:non,? )?c'(?:etait|est) pas (?:du |le )?(?:taf|taff|travail|boulot)\\b", in: text).isEmpty, let s = target(words, facts: facts, now: now, calendar: calendar), s.activity == .work {
            let others: [ActivityType] = [.personal, .education, .shopping]
            var changes: [VoiceChange] = others.map { VoiceChange(sessionID: s.id, action: .activity($0), summary: $0.title) }
            changes.append(VoiceChange(sessionID: s.id, action: .delete, summary: "Rien, supprime-la"))
            return .choose("C'était quoi, \(DonneesText.day(s.start, calendar: calendar)) à \(Formatting.clock(s.start, calendar: calendar)) ?", changes)
        }
        if let kind = changedActivity(text) { return changeActivity(kind, words: words, facts: facts, now: now, calendar: calendar) }

        if words.contains("demain") { return .failure("C'est dans le futur. Je ne corrige que des heures passées.") }
        if let minutes = added(text) { return extend(by: minutes, words: words, facts: facts, now: now, calendar: calendar) }
        if isRemoval(text) { return remove(words, facts: facts, now: now, calendar: calendar) }
        if let shift = moved(text) { return move(by: shift, words: words, facts: facts, now: now, calendar: calendar) }
        // « De 14 à 18h30 » : le « h » manque à la première heure.
        text = text.replacingOccurrences(of: "\\b(?:de|entre) (\\d{1,2}) (a|et) (?=\\d{1,2} ?h)", with: "de $1 h $2 ", options: .regularExpression)
        let clocks: [Clock] = times(text)
        let isEnd: Bool = DonneesText.hasStem(words, ["fini", "termin", "parti", "sorti", "debauch", "quitt", "arret", "jusqu"]) || words.contains("fin") || clocks.count == 1 && words.contains("ferme")
        let isStart: Bool = DonneesText.hasStem(words, ["commenc", "arriv", "debut", "demarr", "embauch", "attaqu"]) || words.contains("depuis") || clocks.count == 1 && words.contains("ouvert")
        let isWork: Bool = isEnd || isStart || DonneesText.hasStem(words, ["boss", "travail", "taff", "session"]) || words.contains("taf")
        // « J'ai fini ma pause à 16h » ne change pas la fin de la session.
        if pause == nil, clocks.count == 1, namesPause(words), !text.contains("sans pause"), !text.contains("pas de pause"), !text.contains("pas pris de pause") {
            return .failure("Donne le début et la fin de ta pause : « pause de 16 h à 16 h 20 ».")
        }
        if !isWork, let result = addPause(words, clocks: clocks, minutes: pause, facts: facts, now: now, calendar: calendar) { return result }
        guard let first = clocks.first else {
            return .failure(isEnd || isStart ? "À quelle heure ? Ajoute l'heure, par exemple « à 21 h 30 »." : help)
        }
        if clocks.count == 1, let minutes = spent(text, words: AskJobs.place(words, facts: facts).map { (one: PlaceFact) in words.filter { !DonneesText.words(one.name).contains($0) && !["chez", "a", "la"].contains($0) } } ?? words) { return last(minutes, words: words, facts: facts, now: now, calendar: calendar) }
        let isRange: Bool = clocks.count >= 2 && (isStart == isEnd)
        if isRange { return create(from: first, to: clocks[1], words: words, facts: facts, now: now, calendar: calendar, pause: pause) }
        if isEnd == isStart { return .failure(help) }
        if isStart, let begun = begin(first, words: words, facts: facts, now: now, calendar: calendar) { return .change(begun) }
        guard let session = target(words, facts: facts, now: now, calendar: calendar) else {
            if let made = fromPlan(first, isEnd: isEnd, words: words, facts: facts, now: now, calendar: calendar) { return made }
            return .failure("Je trouve aucune session à corriger ce jour-là. Tu peux en créer une : « J'ai bossé de 9 h à 17 h ».")
        }
        return isEnd ? moveEnd(session, to: first, words: words, facts: facts, now: now, calendar: calendar)
                     : moveStart(session, to: first, words: words, facts: facts, now: now, calendar: calendar)
    }

    // MARK: Lecture

    private static func times(_ text: String) -> [Clock] {
        let pattern: String = "(?<![0-9])([0-9]{1,2}) ?(?:heures?(?![a-z])|h(?![a-z])|:) ?([0-5][0-9](?![0-9]| ?h(?![a-z])| ?heure))?(?: ?(et demie?|et quart|moins le quart))?"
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

    private static let pausePattern: String = "(?:avec |dont |et )?(?:(?<!\\d|-|\\ba |- )([1-3]|une) ?h(?:eures?)?(?: ?([0-5]\\d))?|(\\d{1,3}) ?(?:min(?:utes?)?|mn)|(une demi[- ]heure)) (?:de |d')?(?:pause|coupure|repas)\\b"

    /// « Pause de 20 minutes », mais pas « pause de 16h à 16h20 ».
    private static let pauseFirstPattern: String = "\\b(?:pause|coupure) (?:de |d')?(?:(\\d{1,2}|une) ?h(?:eures?)?(?: ?([0-5]\\d))?|(\\d{1,3}) ?(?:min(?:utes?)?|mn)|(une demi[- ]heure))\\b(?! ?(?:a|-|et)\\b| ?-? ?\\d)"

    private static func pauseMinutes(_ text: String) -> Int? {
        guard let m = DonneesText.matches(pausePattern, in: text).first ?? DonneesText.matches(pauseFirstPattern, in: text).first else { return nil }
        if !m[4].isEmpty { return 30 }
        if !m[3].isEmpty { return Int(m[3]) }
        return (m[1] == "une" ? 1 : Int(m[1]) ?? 0) * 60 + (Int(m[2]) ?? 0)
    }

    /// Minutes possibles depuis minuit. "6 h" sans précision peut être 6:00 ou 18:00.
    private static func readings(_ c: Clock, words: [String]) -> [Int] {
        let base: Int = c.hour * 60 + c.minute
        if c.hour == 0 || c.hour >= 12 || c.isPadded || words.contains("matin") { return [base] }
        if words.contains("soir") || words.contains("aprem") || words.contains("dej") && c.hour < 9 { return [base + 720] }
        return words.contains("dej") ? [base] : [base, base + 720]
    }

    private static func namedDay(_ words: [String], now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        if words.contains("hier") {
            let back: Int = words.contains("avant") ? -2 : -1
            return calendar.date(byAdding: .day, value: back, to: today)
        }
        if words.contains("aujourd") || words.contains("ce") && (words.contains("matin") || words.contains("soir") || words.contains("aprem") || words.contains("dej")) { return today }
        if let day = AskContext.namedDay(words, now: now, calendar: calendar, future: false) { return day }
        let day: Date? = DonneesText.weekdayDate(words, now: now, calendar: calendar, future: false)
        // Un lundi, « lundi dernier » est celui d'avant.
        if day == today, words.contains("dernier") { return calendar.date(byAdding: .day, value: -7, to: today) }
        return day
    }

    /// « J'ai pas bossé hier », « supprime ma session de samedi ».
    private static func isRemoval(_ text: String) -> Bool {
        // « Enlève la pause d'hier » ne touche jamais à la session.
        if !DonneesText.matches("\\b(?:pauses?|coupures?)\\b", in: text).isEmpty { return false }
        // « Je suis malade » parle de maintenant : rien à effacer.
        let past: String = "(?:hier|avant[- ]hier|ce matin|\(DonneesText.weekdays.joined(separator: "|")))\\b"
        let notThere: String = "\\bpas (?:bosse|travaille|taffe|eu cours|venue?|allee?|(?:ete )?au (?:taf|travail|boulot|lycee))\\b|\\b(?:etais|etait|ete|suis restee?|tombee?) (?:[a-z']+ ){0,2}(?:malade|absente?)\\b|^(?:malade|absente?) \(past)|\\b(?:etais|etait) pas (?:la|moi)\\b(?! (?:pause|session))"
        let order: String = "\\b(?:supprime|efface|enleve|retire|annule)r?\\b.*\\b(?:session|hier|matin|soir|aprem|aujourd|\(DonneesText.weekdays.joined(separator: "|")))\\b"
        return !DonneesText.matches(notThere + "|" + order, in: text).isEmpty
    }

    /// « Enlève la pause d'hier », « j'ai pas pris de pause samedi », « pas de pause hier » : seulement la pause.
    private static func dropsPause(_ text: String) -> Bool {
        let days: String = "(?:hier|aujourd|ce|\(DonneesText.weekdays.joined(separator: "|")))"
        let forms: [String] = ["\\b(?:supprime|efface|enleve|retire|annule)r? (?:la |ma |une |les |mes |cette )?pauses?\\b", "\\bpas (?:eu|pris|fait) (?:de |ma |la )?pause\\b",
                               "^(?:pas de|aucune|zero) pause \(days)\\b", "^\(days)[a-z' ]{0,8},? (?:pas de|aucune|zero) pause$"]
        return !DonneesText.matches(forms.joined(separator: "|"), in: text).isEmpty
    }

    private static func dropPause(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        guard let s = target(words, facts: facts, now: now, calendar: calendar) else { return .failure("Je trouve aucune session à corriger ce jour-là.") }
        if s.unpaid.isEmpty { return .failure("Aucune pause à enlever ce jour-là.") }
        let isOne: Bool = s.unpaid.count == 1
        return .change(VoiceChange(sessionID: s.id, action: .noPause,
                                   summary: "J'enlève \(isOne ? "la pause" : "les \(s.unpaid.count) pauses") de ta session du \(DonneesText.day(s.start, calendar: calendar)) ?"))
    }

    private static func remove(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        // « J'ai pas bossé hier » ne vise jamais tes cours, ni « j'ai pas eu cours » ton taf.
        var facts: AppFacts = facts
        if let activity = activity(words) { facts.sessions = facts.sessions.filter { $0.activity == activity } }
        // « Tout sauf hier », « la semaine dernière » : plusieurs jours, rien n'est supprimé d'un coup.
        if !Set(words).isDisjoint(with: ["sauf", "tout", "tous", "toutes", "semaine", "semaines", "mois", "annee"]) { return .failure("Une session à la fois. Dis-moi quel jour.") }
        // « Hier matin » ne vise pas la session de l'après-midi.
        if let part = part(words) { facts.sessions = facts.sessions.filter { isIn(part, $0, calendar: calendar) } }
        guard let s = target(words, facts: facts, now: now, calendar: calendar) else { return .failure("Je trouve aucune session à supprimer ce jour-là.") }
        let hours: String = s.end.map { ", de \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock($0, calendar: calendar))" } ?? ", en cours"
        return .change(VoiceChange(sessionID: s.id, action: .delete,
                                   summary: "Je supprime ta session de \(s.activity.title.lowercased()) du \(DonneesText.day(s.start, calendar: calendar))\(hours) ?"))
    }

    /// Le taf ou les cours, si la phrase le dit.
    private static func activity(_ words: [String]) -> ActivityType? {
        let isStudy: Bool = DonneesText.hasStem(words, ["cours", "lycee", "classe"]) || words.contains("fac")
        let isWork: Bool = DonneesText.hasStem(words, ["boss", "travail", "taf", "boulot", "shift"])
        return isStudy == isWork ? nil : (isWork ? .work : .education)
    }

    /// « Hier matin », jamais « 1 h du matin ».
    private static func part(_ words: [String]) -> String? {
        for (index, word) in words.enumerated() where ["matin", "dej", "aprem", "soir"].contains(word) && !(index > 0 && words[index - 1] == "du") { return word }
        return nil
    }

    private static func isIn(_ part: String, _ session: SessionFact, calendar: Calendar) -> Bool {
        let start: Int = calendar.component(.hour, from: session.start)
        if part == "matin" { return start < 12 }
        if part == "dej" { return start >= 9 && start < 14 }
        if part == "aprem" { return start >= 11 && start < 18 }
        return start >= 16 || session.end.map { calendar.component(.hour, from: $0) >= 19 || calendar.component(.hour, from: $0) < 6 } ?? true
    }

    /// « fini 20 minutes plus tard », « commencé une demi-heure plus tôt » : minutes, négatives pour « plus tôt ».
    private static func moved(_ text: String) -> Int? {
        let pattern: String = "(?:(\\d{1,3}) ?(?:min(?:utes?)?|mn)|(\\d{1,2}|une) ?(?:h(?:eures?)?)(?: ?([0-5]\\d)| et (demie?))?|(une demi[- ]heure)|(un quart d'heure)) (?:plus |en |de )?(tard|tot|retard|avance|plus|moins)\\b"
        guard let m = DonneesText.matches(pattern, in: text).first else { return nil }
        var minutes: Int = Int(m[1]) ?? 0
        if !m[2].isEmpty { minutes = (m[2] == "une" ? 1 : Int(m[2]) ?? 0) * 60 + (Int(m[3]) ?? 0) + (m[4].isEmpty ? 0 : 30) }
        if !m[5].isEmpty { minutes = 30 }
        if !m[6].isEmpty { minutes = 15 }
        return ["tot", "avance", "moins"].contains(m[7]) ? -minutes : minutes
    }

    /// « Ajoute 30 minutes », « enlève un quart d'heure hier » : la fin bouge d'autant, la session n'est pas supprimée.
    private static func added(_ text: String) -> Int? {
        let length: String = "\\d{1,3} ?(?:min(?:utes?)?|mn)|(?:\\d{1,2}|une) ?h(?:eures?)?(?: ?[0-5]\\d| et demie?)?|une demi[- ]heure|un quart d'heure"
        // « Ajoute 8h à 11h » est une plage.
        guard times(text).count < 2,
              let m = DonneesText.matches("\\b(r?ajoute|enleve|retire)r?(?:[- ]moi)? (\(length))(?! ?\\d)\\b", in: text).first
                  ?? DonneesText.matches("\\b(rallonge|raccourcis|raccourci)r?\\b.{0,30}? (?:de |d')(\(length))(?! ?\\d)\\b", in: text).first else { return nil }
        return moved(m[2] + (m[1].hasSuffix("ajoute") || m[1] == "rallonge" ? " de plus" : " de moins"))
    }

    private static let spentWords: Set<String> = ["j", "ai", "fait", "bosse", "travaille", "taffe", "que", "n", "seulement", "hier", "avant", "dernier", "ce", "matin", "soir", "aprem", "midi", "dej", "cette", "nuit", "aujourd", "hui",
                                                  "au", "de", "taf", "travail", "boulot", "h", "heure", "heures", "et", "demi", "demie", "une"]

    /// « J'ai fait 5h hier », « j'ai bossé que 3h30 samedi » : une durée, pas une heure. Un mot de trop (« 2h de maths ») parle d'autre chose.
    private static func spent(_ text: String, words: [String]) -> Int? {
        guard let m = DonneesText.matches("\\b(?:fait|bosse|travaille|taffe) (?:(?:avant[- ])?hier |(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(?: dernier)? )?(?:que |seulement )?(\\d{1,2}|une) ?h(?:eures?)?(?: ?([0-5]\\d)| et (demie?))?\\b", in: text).first,
              words.allSatisfy({ (word: String) -> Bool in spentWords.contains(word) || DonneesText.weekdays.contains(word) || word.allSatisfy { $0.isNumber || $0 == "h" } }) else { return nil }
        let minutes: Int = (m[1] == "une" ? 1 : Int(m[1]) ?? 0) * 60 + (Int(m[2]) ?? 0) + (m[3].isEmpty ? 0 : 30)
        return minutes > 0 ? minutes : nil
    }

    /// Le début reste le bon : celui de la session, sinon celui du créneau prévu ce jour-là.
    private static func last(_ minutes: Int, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        let length: TimeInterval = TimeInterval(minutes * 60)
        if let s = target(words, facts: facts, now: now, calendar: calendar) {
            guard let old = s.end else { return .failure("Ta session n'est pas finie. Dis-moi l'heure.") }
            let end: Date = s.start.addingTimeInterval(length)
            if abs(old.timeIntervalSince(end)) < 60 { return .failure("C'est déjà noté comme ça.") }
            if !isCredible(start: s.start, end: end, now: now) { return .failure("Cette heure ne colle pas avec ta session.") }
            if !isFree(start: s.start, end: end, except: s.id, facts: facts, now: now) { return .failure("Ça chevaucherait une autre session. Corrige-la d'abord.") }
            return .change(VoiceChange(sessionID: s.id, action: .setEnd(end),
                                       summary: "Je mets la fin de ta session de \(s.activity.title.lowercased()) du \(DonneesText.day(s.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)) ?"))
        }
        let day: Date = namedDay(words, now: now, calendar: calendar) ?? calendar.startOfDay(for: now)
        guard let slot = facts.shifts.first(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }) else {
            return .failure("À partir de quelle heure ? Dis par exemple « j'ai bossé de 14 h à 19 h ».")
        }
        let end: Date = slot.start.addingTimeInterval(length)
        if !isCredible(start: slot.start, end: end, now: now) { return .failure("Cette session finirait dans le futur. Précise le jour, par exemple « hier ».") }
        if !isFree(start: slot.start, end: end, except: nil, facts: facts, now: now) { return .failure("T'as déjà une session à ces heures-là. Corrige-la plutôt.") }
        return .change(VoiceChange(sessionID: nil, action: .create(start: slot.start, end: end, activity: .work),
                                   summary: "J'ajoute une session de taf le \(DonneesText.day(slot.start, calendar: calendar)), de \(Formatting.clock(slot.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)) ?"))
    }

    private static func move(by minutes: Int, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        let isEnd: Bool = DonneesText.hasStem(words, ["fini", "termin", "parti", "sorti", "debauch", "quitt"])
        let isStart: Bool = DonneesText.hasStem(words, ["commenc", "arriv", "demarr", "embauch"])
        // « J'ai fait 2h de plus » : la fin notée recule, le planning n'y est pour rien.
        let isExtra: Bool = !isEnd && !isStart && (words.contains("plus") || words.contains("moins"))
            && !words.contains("tard") && !words.contains("tot")
        if isExtra { return extend(by: minutes, words: words, facts: facts, now: now, calendar: calendar) }
        guard isEnd != isStart, minutes != 0 else { return .failure(help) }
        guard let s = target(words, facts: facts, now: now, calendar: calendar) else { return .failure("Je trouve aucune session à corriger ce jour-là.") }
        // « Plus tard » que l'heure prévue si elle est connue, sinon que l'heure notée.
        let planned: ShiftFact? = ShiftChain.slot(for: s, in: facts.shifts, now: now)
        // Sans créneau prévu, l'heure notée compte sans doute déjà le retard.
        if planned == nil, words.contains("retard") { return .failure("En retard sur quoi ? Dis-moi l'heure où t'es arrivé.") }
        guard let from = isEnd ? (planned?.end ?? s.end) : (planned?.start ?? s.start) else { return .failure("Ta session n'est pas finie. Dis-moi l'heure.") }
        let date: Date = from.addingTimeInterval(TimeInterval(minutes * 60))
        let start: Date = isEnd ? s.start : date
        let end: Date = isEnd ? date : (s.end ?? now)
        if !isCredible(start: start, end: end, now: now) { return .failure("Cette heure ne colle pas avec ta session.") }
        if !isFree(start: start, end: end, except: s.id, facts: facts, now: now) { return .failure("Ça chevaucherait une autre session. Corrige-la d'abord.") }
        return .change(VoiceChange(sessionID: s.id, action: isEnd ? .setEnd(date) : .setStart(date),
                                   summary: "Je mets \(isEnd ? "la fin" : "le début") de ta session de \(s.activity.title.lowercased()) du \(DonneesText.day(s.start, calendar: calendar)) à \(Formatting.clock(date, calendar: calendar)) ?"))
    }

    private static func extend(by minutes: Int, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        guard let s = target(words, facts: facts, now: now, calendar: calendar) else { return .failure("Je trouve aucune session à corriger ce jour-là.") }
        guard let old = s.end else { return .failure("Ta session n'est pas finie. Dis-moi l'heure.") }
        let end: Date = old.addingTimeInterval(TimeInterval(minutes * 60))
        if !isCredible(start: s.start, end: end, now: now) { return .failure("Cette heure ne colle pas avec ta session.") }
        if !isFree(start: s.start, end: end, except: s.id, facts: facts, now: now) { return .failure("Ça chevaucherait une autre session. Corrige-la d'abord.") }
        return .change(VoiceChange(sessionID: s.id, action: .setEnd(end),
                                   summary: "Je mets la fin de ta session de \(s.activity.title.lowercased()) du \(DonneesText.day(s.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)) ?"))
    }

    /// Le jour nommé : dernière session commencée ce jour-là. Sinon celle qui tourne, sinon la dernière des 36 dernières heures.
    private static func target(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> SessionFact? {
        // « Hier au Zinc j'ai fini à 23h » : sa session à lui.
        if let place = AskJobs.place(words, facts: facts), facts.sessions.contains(where: { $0.placeID != place.id }) {
            var alone: AppFacts = facts
            alone.sessions = facts.sessions.filter { $0.placeID == place.id }
            if let found = target(words, facts: alone, now: now, calendar: calendar) { return found }
        }
        if let day = namedDay(words, now: now, calendar: calendar) {
            // « Ce matin » : pas la session de l'après-midi.
            let noon: Date = at(12 * 60, on: day, calendar: calendar)
            let isMorning: Bool = words.contains("ce") && words.contains("matin")
            let all: [SessionFact] = facts.sessions.filter { calendar.isDate($0.start, inSameDayAs: day) && $0.start <= now && (!isMorning || $0.start < noon) }
            // Cours et taf le même jour : « j'ai bossé 6h hier » parle du taf.
            let said: [SessionFact] = activity(words).map { (one: ActivityType) in all.filter { $0.activity == one } } ?? []
            // Deux services le même jour : « hier midi » vise le premier.
            if let part = part(words), let found = (said.isEmpty ? all : said).last(where: { isIn(part, $0, calendar: calendar) }) { return found }
            if let found = said.last ?? all.last { return found }
            // « Ce matin j'ai fini à 1 h » : la nuit commencée la veille, finie ce jour-là ou encore en cours.
            guard DonneesText.hasStem(words, ["fini", "termin"]) else { return nil }
            let midnight: Date = calendar.startOfDay(for: day)
            return facts.sessions.last(where: { $0.start < midnight && ($0.end ?? now) > midnight && calendar.isDate($0.end ?? now, inSameDayAs: day) })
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

    /// « J'ai commencé à 9h », et rien ne tourne : la session d'hier n'y est pour rien, celle de maintenant part de 9 h.
    private static func begin(_ clock: Clock, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceChange? {
        let today: Date = calendar.startOfDay(for: now)
        let isNight: Bool = calendar.component(.hour, from: now) < 6
        let yesterday: Date = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        if let named = namedDay(words, now: now, calendar: calendar), named != today, !(isNight && named == yesterday) { return nil }
        guard facts.running == nil, !facts.sessions.contains(where: { $0.start >= today || ($0.end ?? now) > today }) else { return nil }
        let starts: [Date] = readings(clock, words: words).map { at($0, on: today, calendar: calendar) }
        // À 0 h 30, « j'ai commencé à 20 h » : hier soir.
        let evening: [Date] = isNight ? readings(clock, words: words).map { at($0, on: yesterday, calendar: calendar) }.filter { isFree(start: $0, end: now, except: nil, facts: facts, now: now) } : []
        guard let start = starts.last(where: { $0 < now }) ?? evening.last, now.timeIntervalSince(start) <= 12 * 3600 else { return nil }
        let kind: ActivityType = AskRules.activity(words)
        return VoiceChange(sessionID: nil, action: .begin(start: start, activity: kind),
                           summary: "Je démarre ta session de \(kind.title.lowercased()) à \(Formatting.clock(start, calendar: calendar)) ?")
    }

    private static func moveEnd(_ s: SessionFact, to clock: Clock, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult {
        var changes: [VoiceChange] = []
        var clash: Bool = false
        // « Hier soir j'ai fini à 1 h » : 1 h du matin.
        let isLate: Bool = words.contains("soir") && clock.hour < 5
        for m in isLate ? [clock.hour * 60 + clock.minute] : readings(clock, words: words) {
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

    private static func create(from a: Clock, to b: Clock, words: [String], facts: AppFacts, now: Date, calendar: Calendar,
                               pause: Int?) -> VoiceResult {
        let named: Date? = namedDay(words, now: now, calendar: calendar)
        // « De 22h à 6h cette nuit », dit le matin, ou « de 19h à 23h » dit après minuit : ça a commencé la veille.
        // « De 19h à 22h30 », dit à 17 h sans nommer le jour : hier aussi.
        let isBare: Bool = Set(words).isDisjoint(with: ["ce", "soir", "aujourd", "matin", "aprem", "midi", "dej"])
        let isOver: Bool = named == nil && a.hour * 60 + a.minute > calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
            && (b.hour < a.hour || calendar.component(.hour, from: now) < 5 || isBare)
        let day: Date = named ?? calendar.date(byAdding: .day, value: isOver ? -1 : 0, to: calendar.startOfDay(for: now)) ?? now
        // « De 5h à 9h ce soir » : 17 h à 21 h.
        let isLate: Bool = (words.contains("soir") || words.contains("aprem")) && !words.contains("matin") && a.hour < 12 && a.hour > 0 && !a.isPadded && b.hour < 12 && !b.isPadded
        let first: Int = a.hour * 60 + a.minute + (isLate ? 720 : 0)
        let typed: Int = b.hour * 60 + b.minute
        let last: Int = isLate && typed + 720 > first ? typed + 720 : typed
        let start: Date = at(first, on: day, calendar: calendar)
        var end: Date = at(last, on: day, calendar: calendar)
        if end <= start {
            let next: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) ?? day
            end = at(last, on: next, calendar: calendar)
        }
        if end > now { return .failure("Cette session finirait dans le futur. Précise le jour, par exemple « hier ».") }
        if !isCredible(start: start, end: end, now: now) { return .failure("Plus de 16 h d'affilée, ça me paraît faux. Vérifie les heures.") }
        let kind: ActivityType = AskRules.activity(words)
        let kept: Int? = pause.flatMap { TimeInterval($0 * 60) < end.timeIntervalSince(start) ? $0 : nil }
        let rest: String = kept.map { ", avec \(Formatting.duration(minutes: $0)) de pause" } ?? ""
        let hours: String = "de \(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))\(rest) ?"
        let others: [SessionFact] = facts.sessions.filter { $0.start < end && ($0.end ?? now) > start }
        if others.count == 1, others[0].end != nil, others[0].activity == kind {
            if others[0].start == start && others[0].end == end && kept == nil { return .failure("C'est déjà noté comme ça.") }
            // Les deux heures d'une session déjà notée : c'est une correction.
            return .change(VoiceChange(sessionID: others[0].id, action: .setRange(start: start, end: end),
                                       summary: "Je mets ta session de \(kind.title.lowercased()) du \(DonneesText.day(start, calendar: calendar)) \(hours)", pauseMinutes: kept))
        }
        if !others.isEmpty { return .failure("T'as déjà une session à ces heures-là. Corrige-la plutôt.") }
        return .change(VoiceChange(sessionID: nil, action: .create(start: start, end: end, activity: kind),
                                   summary: "J'ajoute une session de \(kind.title.lowercased()) le \(DonneesText.day(start, calendar: calendar)), \(hours)", pauseMinutes: kept))
    }

    /// « Hier j'ai fini à 21h30 », sans session ce jour-là : l'autre heure vient de ton planning.
    private static func fromPlan(_ said: Clock, isEnd: Bool, words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult? {
        guard let day = namedDay(words, now: now, calendar: calendar) else { return nil }
        let kind: ActivityType = AskRules.activity(words)
        let planned: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.end <= now && calendar.isDate($0.start, inSameDayAs: day) }
        guard planned.count == 1, let shift = planned.first else { return nil }
        func clock(_ date: Date) -> Clock { return Clock(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date), isPadded: true) }
        let from: Clock = isEnd ? clock(shift.start) : said
        let to: Clock = isEnd ? said : clock(shift.end)
        let isOvernight: Bool = !calendar.isDate(shift.end, inSameDayAs: shift.start) || to.hour < 6
        guard isOvernight || to.hour * 60 + to.minute > from.hour * 60 + from.minute else { return nil }
        return create(from: from, to: to, words: words, facts: facts, now: now, calendar: calendar, pause: nil)
    }

    private static func namesPause(_ words: [String]) -> Bool {
        return words.contains("pause") || words.contains("coupure") || DonneesText.hasStem(words, ["mange", "dejeun"])
    }

    /// « Pause de 16h à 16h20 », « j'ai pris 15 minutes de pause hier » : la session garde ses heures. Sans heure dite, la pause se met au milieu.
    private static func addPause(_ words: [String], clocks: [Clock], minutes: Int?, facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult? {
        guard minutes != nil ? clocks.isEmpty : (clocks.count == 2 && namesPause(words)) else { return nil }
        guard let s = target(words, facts: facts, now: now, calendar: calendar) else { return .failure("Je trouve aucune session à corriger ce jour-là.") }
        let limit: Date = s.end ?? now
        var start: Date
        var end: Date
        if clocks.count == 2 {
            start = at(clocks[0].hour * 60 + clocks[0].minute, on: s.start, calendar: calendar)
            end = at(clocks[1].hour * 60 + clocks[1].minute, on: s.start, calendar: calendar)
            // Session de nuit : la pause est après minuit.
            if start < s.start { start = calendar.date(byAdding: .day, value: 1, to: start) ?? start }
            if end <= start { end = calendar.date(byAdding: .day, value: 1, to: end) ?? end }
        } else {
            guard let minutes = minutes, minutes > 0 else { return nil }
            let middle: Date = s.start.addingTimeInterval(limit.timeIntervalSince(s.start) / 2)
            // En plein service, « j'ai pris 20 min de pause » : elle vient de finir.
            start = s.end == nil ? now.addingTimeInterval(TimeInterval(-minutes * 60)) : middle.addingTimeInterval(TimeInterval(-minutes * 30))
            end = start.addingTimeInterval(TimeInterval(minutes * 60))
        }
        if start < s.start || end > limit { return .failure("Cette pause ne tient pas dans ta session, de \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(limit, calendar: calendar)).") }
        let when: String = clocks.isEmpty && s.end != nil ? "de \(Formatting.duration(minutes: minutes ?? 0))" : "de \(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
        return .change(VoiceChange(sessionID: s.id, action: .pause(start: start, end: end),
                                   summary: "J'ajoute une pause \(when) à ta session du \(DonneesText.day(s.start, calendar: calendar)) ?"))
    }

    /// Texte après « note », dans la phrase d'origine (accents gardés).
    private static func noteText(_ raw: String) -> String? {
        // « Note : demander mes dispos » : une chose à faire, pas un mot sur ta journée.
        if Todos.noted(raw) != nil { return nil }
        let found: [[String]] = DonneesText.matches("(?is)^\\s*(?:ajoute(?:r)?|mets|met|nouvelle)\\s+(?:une\\s+|la\\s+)?note\\s*:?\\s*(.+)$", in: raw)
        // « Note : ton texte », « note que c'était un remplacement ».
        let short: [[String]] = DonneesText.matches("(?is)^\\s*note\\s*(?::|que\\s|qu')\\s*(.+)$", in: raw)
        guard let text = (found.first ?? short.first)?[1].trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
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
