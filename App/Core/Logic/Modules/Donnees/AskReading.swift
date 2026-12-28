import Foundation

/// Ce qu'une phrase veut : corriger une session, noter quelque chose, ou une réponse. Pur : rien n'est écrit ici.
enum AskReading: Equatable {
    case correction(VoiceResult)
    case wish(QuickWish)
    case question

    static func read(_ text: String, facts: AppFacts, categories: [String], subjects: [String], noted: NotedThings = NotedThings(), now: Date, calendar: Calendar) -> AskReading {
        if let found = correction(JobSaying.afterNote(text) ?? text, facts: facts, now: now, calendar: calendar) { return .correction(found) }
        if let wish = QuickWish.read(text, categories: categories, subjects: subjects, facts: facts, noted: noted, isRunning: facts.running != nil, now: now, calendar: calendar) { return .wish(wish) }
        if let past = pastLine(text, facts: facts, now: now, calendar: calendar) { return .correction(past) }
        return .question
    }

    private static let dateWords: Set<String> = ["le", "de", "a", "au", "hier", "avant", "matin", "soir", "aprem", "taf", "cours", "janv", "fevr", "nov", "dec", "h", "heures", "dernier"]

    /// « 5 janvier 9h-12h », « mardi 5 9h-12h », « hier 4h15 » : un jour passé et ses heures, sans verbe.
    private static func pastLine(_ typed: String, facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult? {
        if typed.contains("?") || typed.contains("\n") || typed.count > 60 { return nil }
        var text: String = QuickTyping.fixed(typed)
        if let found = DonneesText.matches("\\b(\\d{1,2})/(\\d{1,2})(?:/20\\d\\d)?\\b", in: text).first, let month = Int(found[2]), (1...12).contains(month) {
            text = text.replacingOccurrences(of: found[0], with: "\(found[1]) \(DonneesText.months[month - 1])")
        }
        let words: [String] = DonneesText.words(text)
        let months: [String] = DonneesText.months.map { DonneesText.fold($0) }
        guard words.allSatisfy({ (one: String) -> Bool in dateWords.contains(one) || months.contains(one) || DonneesText.weekdays.contains(one) || (one.first?.isNumber ?? false) }) else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let isYesterday: Bool = words.contains("hier")
        guard isYesterday || AskContext.namedDay(words, now: now, calendar: calendar, future: false).map({ $0 < today && now.timeIntervalSince($0) < 62 * 86_400 }) ?? false else { return nil }
        let clocks: [[String]] = DonneesText.matches("\\b(\\d{1,2}) ?h ?([0-5]\\d)?\\b", in: text.lowercased())
        // « Hier 4h15 » est une durée. « Hier 18h » ne dit rien de sûr.
        let isLength: Bool = clocks.count == 1 && isYesterday && (Int(clocks[0][1]) ?? 24) <= 12
        guard isLength || clocks.count == 2 else { return nil }
        let result: VoiceResult = VoiceRules.parse(isLength ? "j'ai fait \(clocks[0][0]) \(words.contains("avant") ? "avant-hier" : "hier")" : "j'ai bossé " + text, facts: facts, now: now, calendar: calendar)
        if case .failure = result { return nil }
        return result
    }

    /// Une phrase au passé dont la correction se lit entièrement. « J'ai fini » tout seul arrête la session, « samedi 14h 18h » va au planning.
    static func correction(_ typed: String, facts: AppFacts, now: Date, calendar: Calendar) -> VoiceResult? {
        let text: String = DuringShift.said(QuickTyping.fixed(typed), facts: facts, now: now, calendar: calendar)
        if JobSaying.isForgotten(text) {
            // « J'ai oublié de pointer hier 14h 18h » donne déjà les heures.
            if let rest = JobSaying.afterForgotten(text), DonneesText.matches("\\d{1,2} ?(?:h|:)", in: rest.lowercased()).count == 2,
               case .change(let change) = VoiceRules.parse("j'ai bossé " + rest, facts: facts, now: now, calendar: calendar) { return .change(change) }
            guard let shift = JobSaying.forgottenShift(facts, now: now, calendar: calendar) else { return nil }
            return .change(VoiceChange(sessionID: nil, action: .create(start: shift.start, end: shift.end, activity: .work),
                                       summary: "J'ajoute \(DonneesText.day(shift.start, calendar: calendar)), \(AskRules.span(shift, calendar: calendar)) ?"))
        }
        // « Note : code du casier 4512 » est un mémo, pas la note d'une session.
        guard isTold(text) || QuickTyping.isDoneToday(text, now: now, calendar: calendar), JobSaying.memo(text) == nil else { return nil }
        // « J'ai fini à minuit et je recommence à 7h » demande si le repos est assez long.
        if DonneesText.hasStem(DonneesText.words(text), ["recommence", "reprend", "rebosse", "retravaill"]) { return nil }
        let result: VoiceResult = VoiceRules.parse(text, facts: facts, now: now, calendar: calendar)
        if case .failure = result { return nil }
        return result
    }

    /// Une correction qui ne passe pas dit pourquoi : « C'est déjà noté comme ça. »
    static func refusal(_ text: String, facts: AppFacts, now: Date, calendar: Calendar) -> String? {
        let words: [String] = DonneesText.words(text)
        if JobSaying.isForgotten(text), let rest = JobSaying.afterForgotten(text), DonneesText.matches("\\d{1,2} ?(?:h|:)", in: rest.lowercased()).count == 2,
           case .failure(let why) = VoiceRules.parse("j'ai bossé " + rest, facts: facts, now: now, calendar: calendar) { return why }
        let isAbsence: Bool = !DonneesText.matches(" pas (?:allee? |venue?\\b|ete au )", in: " " + words.joined(separator: " ")).isEmpty
        guard isTold(text), text.contains(where: { $0.isNumber }) || words.contains("session") || isAbsence, JobSaying.memo(text) == nil,
              case .failure(let why) = VoiceRules.parse(text, facts: facts, now: now, calendar: calendar) else { return nil }
        return why
    }

    private static let questions: Set<String> = ["combien", "quand", "quoi", "quel", "quelle", "quels", "quelles", "pourquoi", "comment"]
    private static let deeds: [String] = ["boss", "travail", "taff", "fini", "commenc", "termin", "arriv", "parti", "sorti", "rest", "pause", "mang", "quitt", "debut", "session", "fait", "debauch", "embauch", "revis", "etudi", "sup", "ferme", "ouvert"]
    private static let edits: Set<String> = ["ajoute", "rajoute", "ajouter", "enleve", "enlever", "retire", "retirer", "supprime", "supprimer", "annule", "annuler", "decale", "decaler", "rallonge", "rallonger", "raccourcis", "raccourci", "raccourcir"]
    private static let targets: Set<String> = ["minute", "minutes", "min", "mn", "session", "pause", "note", "hier", "matin", "heure", "demi"]

    /// « Qu'est-ce que j'ai demain », « j'ai rien samedi ? » : la même question que « j'ai quoi demain ».
    /// « Quel jour je suis libre la semaine prochaine ? », « je bosse pas quels jours cette semaine ? » : les libres de cette période-là.
    private static func freeDays(_ text: String, words: [String]) -> [String]? {
        let isFree: Bool = words.contains("libre") || words.contains("libres") || text.contains("bosse pas") || text.contains("travaille pas") || text.contains("taffe pas")
        guard isFree, !words.contains("combien"), !words.contains("pourquoi"), !words.contains("soir"), !words.contains("soirs"), !DonneesText.hasStem(words, ["soiree"]) else { return nil }
        if ["quel weekend", "quel week end", "quels weekends", "quels week ends"].contains(where: { text.hasPrefix($0) }) { return DonneesText.words("mon prochain week-end libre") }
        guard words.contains("quel") || words.contains("quels") || words.contains("quand") else { return nil }
        if text.hasSuffix("cette semaine") { return DonneesText.words(words.contains("quand") ? "je suis dispo quand cette semaine" : "mes jours libres cette semaine") }
        for period in ["la semaine prochaine", "semaine prochaine"] where text.hasSuffix(period) { return DonneesText.words("mes jours libres " + (period == "semaine prochaine" ? "la " : "") + period) }
        for period in ["ce mois ci", "ce mois", "le mois prochain"] where text.hasSuffix(period) { return DonneesText.words("combien de jours libres " + period) }
        guard words.count > 2, words[words.count - 2] == "en", DonneesText.months.contains(where: { DonneesText.fold($0) == words[words.count - 1] }) else { return nil }
        return DonneesText.words("combien de jours libres en " + words[words.count - 1])
    }

    static func turned(_ said: [String]) -> [String] {
        var words: [String] = said
        // « Le premier janvier », « je bosse le premier ? » : le 1er. « Le premier samedi » reste ce qu'il est.
        for index in words.indices where index > 0 && words[index] == "premier" && words[index - 1] == "le" {
            if index + 1 == words.count || DonneesText.months.contains(where: { DonneesText.fold($0) == words[index + 1] }) { words[index] = "1er" }
        }
        let text: String = words.joined(separator: " ")
        // « Mercredi je suis de quelle heure à quelle heure ? » : les horaires de ce jour.
        if text.contains("de quelle heure a quelle heure"), !words.contains("cours"), let day = words.first(where: { DonneesText.weekdays.contains($0) || $0 == "demain" }) { return DonneesText.words("je bosse \(day)") }
        if let days = freeDays(text, words: words) { return days }
        // « Le 31, je bossais ? » : le 31 passé.
        if !words.contains("combien"), !words.contains("si"), !words.contains("quand"), let index = words.firstIndex(where: { $0 == "bossais" || $0 == "travaillais" || $0 == "taffais" }), index > 0, words[index - 1] == "je" {
            return DonneesText.words("j ai bosse") + words[..<(index - 1)] + words[(index + 1)...]
        }
        if ["je rebosse quand", "quand je rebosse", "je retravaille quand", "quand est ce que je rebosse"].contains(text) { return DonneesText.words("je recommence quand") }
        // « Je suis de service ce soir ? » : le taf, dit comme en salle.
        if text.contains("suis de service"), let index = words.firstIndex(of: "service") { return DonneesText.words("je bosse") + words[(index + 1)...] }
        if ["c est quand mon prochain week end", "mon prochain week end", "mon prochain week end c est quand", "c est quand mon prochain weekend", "mon prochain weekend"].contains(text) { return DonneesText.words("mon prochain week-end libre") }
        if words.count == 3, words[0] == "combien", words[1] == "en", DonneesText.months.contains(where: { DonneesText.fold($0) == words[2] }) { return DonneesText.words("combien d heures j ai fait en") + [words[2]] }
        if ["repas compris", "le repas est compris", "les repas sont compris"].contains(text) { return DonneesText.words("j ai droit a un repas") }
        if ["combien par semaine", "combien par mois", "combien par an", "combien par jour"].contains(text) { return DonneesText.words("combien je gagne") + words.dropFirst() }
        if ["colle mon planning", "coller mon planning", "coller un planning", "colle un planning", "prends une photo", "prendre une photo", "prends mon planning en photo", "lis mon planning"].contains(text) { return DonneesText.words("importer mon planning") }
        // « On se voit samedi ? » : c'est toi qu'on cherche.
        if text.hasPrefix("on se voit "), words.count <= 6, !words.contains("avec") { return DonneesText.words("t es dispo") + words.dropFirst(3) }
        if ["j ai combien de conges payes", "combien de conges payes", "j ai combien de conges", "j ai combien de conge"].contains(text) { return DonneesText.words("c est quoi mon solde de conges") }
        // « J'ai combien de pause samedi ? » : celle qui vient, pas celle de la semaine passée.
        for opening in ["j ai combien de pause ", "combien de pause "] where text.hasPrefix(opening) {
            let rest: [String] = DonneesText.words(String(text.dropFirst(opening.count)))
            if rest == ["demain"] || rest.count == 1 && DonneesText.weekdays.contains(rest[0]) { return DonneesText.words("j ai droit a une pause") + rest }
        }
        // « Combien j'aurai en juin ? » : ce que ce mois rapporte.
        if text.hasPrefix("combien j aurai en ") { return DonneesText.words("combien je vais gagner en") + words.dropFirst(4) }
        if text.hasPrefix("combien j aurai fin ") || text.hasPrefix("combien j aurai a la fin ") { return DonneesText.words("combien je vais gagner") + words.dropFirst(3) }
        if ["combien vaut une heure", "une heure vaut combien", "une heure de taf combien", "combien vaut mon heure", "combien vaut une heure de taf"].contains(text) { return DonneesText.words("c est quoi mon taux horaire") }
        if ["combien vaut une journee", "une journee vaut combien", "combien vaut une journee de taf", "une journee de taf ca fait combien", "une journee de taf rapporte combien"].contains(text) { return DonneesText.words("combien je gagne par jour") }
        if ["combien apres le loyer", "combien apres loyer", "il reste combien apres le loyer", "reste combien apres le loyer"].contains(text) { return DonneesText.words("combien il me reste apres le loyer") }
        if ["je suis en avance sur mon contrat", "je suis en retard sur mon contrat", "j en suis ou sur mon contrat", "en avance sur mon contrat"].contains(text) { return DonneesText.words("j ai fait plus que mon contrat") }
        if text.hasPrefix("qu est ce que j ai fait ") { return DonneesText.words("j ai fait quoi") + words.dropFirst(6) }
        // « Combien rapporte le 1er janvier ? » : « un dimanche » a sa réponse à lui.
        for opening in ["combien ca rapporte ", "combien me rapporte ", "combien rapporte "] where text.hasPrefix(opening) {
            let rest: [String] = DonneesText.words(String(text.dropFirst(opening.count)))
            if let first = rest.first, first == "le" || DonneesText.weekdays.contains(first) || first == "demain" { return DonneesText.words("combien je gagne si je bosse") + rest }
        }
        if ["pourquoi j ai moins ce mois ci", "pourquoi j ai moins ce mois", "pourquoi je gagne moins ce mois ci", "pourquoi j ai gagne moins ce mois ci"].contains(text) { return DonneesText.words("compare ce mois et le mois dernier gagne") }
        // « Je finis mon CDD, j'ai droit à quoi ? », « combien je touche à la fin de mon CDD ? » : la prime de fin.
        if words.contains("cdd"), !words.contains("quand"), !words.contains("chomage"), text.contains("droit a quoi") || text.contains("combien je touche a la fin") || text.contains("touche combien a la fin") || text.contains("combien je touche quand") || text.contains("je touche quoi a la fin") { return DonneesText.words("combien prime de precarite") }
        if text == "je peux partir en week end" || text == "je peux partir ce week end" || text == "je peux partir en week end ce week end" { return DonneesText.words("je suis libre ce week-end") }
        // « À combien je suis cette semaine ? » : les heures faites. « En moyenne, je fais combien ? » : celles d'une semaine.
        for opening in ["a combien je suis", "je suis a combien", "j en suis a combien", "a combien j en suis"] where text.hasPrefix(opening) {
            let rest: [String] = DonneesText.words(String(text.dropFirst(opening.count)))
            // « À combien je suis en maths ? » : la moyenne.
            if rest.count == 2, rest[0] == "en", rest[1] != "tout", Int(rest[1]) == nil, !DonneesText.months.contains(where: { DonneesText.fold($0) == rest[1] }) { return DonneesText.words("ma moyenne en") + [rest[1]] }
            if rest.isEmpty || ["la", "cette", "ce", "en", "aujourd"].contains(rest[0]) { return DonneesText.words("combien d heures j ai fait") + (rest == ["la"] || rest.isEmpty ? ["cette", "semaine"] : rest) }
        }
        if ["combien je fais en moyenne", "je fais combien en moyenne", "en moyenne je fais combien", "combien je bosse en moyenne", "je bosse combien en moyenne"].contains(text) { return DonneesText.words("combien d heures par semaine en moyenne") }
        // « Ça vaut le coup d'aller bosser samedi ? » : ce que ça rapporte. « Trajet samedi » : l'heure du départ.
        if let day = words.firstIndex(where: { DonneesText.weekdays.contains($0) || $0 == "demain" }) {
            if text.hasPrefix("ca vaut le coup d"), DonneesText.hasStem(words, ["boss", "travail", "taff", "taf", "venir"]) || text.contains("d y aller") { return DonneesText.words("combien je gagne") + words[day...] }
            if words[0] == "trajet", day <= 2, words.count <= 4 { return DonneesText.words("a quelle heure je pars") + words[day...] }
        }
        // « Il me reste combien de jours à poser avant mai ? »
        if text.contains("combien"), text.contains("reste"), text.contains("jours a poser") || text.contains("jours a prendre") { return DonneesText.words("combien de conges il me reste") }
        // « Si je fais 5h samedi ça fait combien ? », « combien pour 5h dimanche ».
        if let found = DonneesText.matches("^(?:si je (?:fais|bosse|travaille) |combien pour )?(\\d{1,2} ?h(?:eures?)?(?: ?[0-5]\\d)?) (?:de taf |de boulot )?(?:le |ce )?(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain)(?: (?:ca fait|je gagne|je touche|c est) combien)?$", in: text).first, found.count > 2, text.contains("combien") {
            return DonneesText.words("combien je gagne en \(found[1])")
        }
        // « Combien pour ce week-end ? », « combien pour 20h ? » : la paie de ces heures-là.
        if text.hasPrefix("combien pour "), let next = words.dropFirst(2).first {
            let rest: [String] = Array(words.dropFirst(2))
            if rest == ["samedi", "et", "dimanche"] { return DonneesText.words("combien je gagne ce week end") }
            let isTime: Bool = next.first?.isNumber == true && (next.hasSuffix("h") || rest.dropFirst().first == "h" || rest.dropFirst().first?.hasPrefix("heure") == true)
            if isTime, !rest.contains("plus") { return DonneesText.words("combien je gagne en") + rest }
            if DonneesText.weekdays.contains(next), rest.contains(where: { $0.first?.isNumber == true }) { return DonneesText.words("combien je gagne si je bosse") + rest }
            if rest == ["la", "semaine"] { return DonneesText.words("combien je gagne cette semaine") }
            if DonneesText.weekdays.contains(next) || ["ce", "cette", "demain", "aujourd"].contains(next), !rest.contains(where: { $0.first?.isNumber == true }) { return DonneesText.words("combien je gagne") + rest }
        }
        for (from, to) in [("qu est ce que j ai de prevu", "j ai quoi"), ("qu est ce qu il y a de prevu", "j ai quoi"), ("qu est ce qui est prevu", "j ai quoi"), ("qu est ce que j ai", "j ai quoi"),
                           ("qu est ce que je fais", "je fais quoi"), ("j ai rien", "j ai quoi"), ("qu est ce que j avais", "j ai fait quoi"), ("j avais quoi", "j ai fait quoi"), ("je fais rien", "je fais quoi")] {
            guard text.hasPrefix(from) else { continue }
            let rest: [String] = DonneesText.words(String(text.dropFirst(from.count)))
            // Un jour doit suivre : « qu'est-ce que j'ai à faire » a sa propre réponse, « j'ai rien compris » n'en a pas.
            let days: Set<String> = Set(DonneesText.weekdays + ["demain", "hier", "aujourd", "soir", "aprem", "week", "weekend", "semaine", "matin"])
            if from.hasSuffix("prevu") || !days.isDisjoint(with: rest), !rest.contains("fait") { return DonneesText.words(to) + rest }
        }
        return words
    }

    /// « Combien je gagne samedi », dit sans point d'interrogation.
    static func asks(_ text: String) -> Bool {
        return DonneesText.words(text).contains { questions.contains($0) } || ["est-ce", "qu'est-ce", "qu’est-ce"].contains { text.lowercased().hasPrefix($0) }
    }

    /// Raconté au passé, ou un ordre sur une session.
    static func isTold(_ text: String) -> Bool {
        if text.contains("?") { return false }
        let words: [String] = DonneesText.words(text)
        guard let first = words.first, words.count >= 2, !words.contains(where: { questions.contains($0) }) else { return false }
        if words.prefix(3) == ["qu", "est", "ce"] { return false }
        // « J'ai fait ton planning : lundi 9h-13h » vient du taf.
        if words.contains("ton") || words.contains("tes"), words.contains("planning") || words.contains("horaires") { return false }
        // « Je peux accepter samedi 9h-13h » demande un avis.
        if words.contains("accepter") || words.contains("accepte") { return false }
        if first == "note" { return text.contains(":") }
        if edits.contains(first) { return words.contains { targets.contains($0) } }
        // « Fini 21h », « pause de 20 min ce soir ».
        if ["fini", "termine", "debauche", "pause"].contains(first), text.contains(where: { $0.isNumber }) { return true }
        let folded: String = " " + words.joined(separator: " ")
        // « Ma pause a duré 45 min ».
        if first == "ma", words[1] == "pause", words.contains("dure"), text.contains(where: { $0.isNumber }) { return true }
        // « J'ai 16 ans, je peux finir à 23h » demande, même sans point d'interrogation.
        if !words.contains("hier"), [" je peux ", " on peut ", " j ai le droit ", " ils peuvent "].contains(where: { folded.contains($0) }) { return false }
        if folded.contains(" c etait ") { return true }
        // « J'ai cours lundi » parle de ce qui vient.
        if folded.contains(" j ai cours "), !words.contains("hier") { return false }
        // « Mardi dernier 9h 13h ».
        if words.contains("dernier"), words.contains(where: { DonneesText.weekdays.contains($0) }), DonneesText.matches("\\d{1,2} ?(?:h|:)", in: text.lowercased()).count == 2 { return true }
        let isPast: Bool = words.contains("hier") || [" j ai ", " j etais ", " je suis reste", " je suis arrive", " je suis parti", " je suis la depuis ", " je suis pas alle", " je suis pas venu", " on a ferme ", " on a ouvert ", " on a fini "].contains { folded.contains($0) }
        // « J'ai pas été au taf samedi ».
        if isPast, !DonneesText.matches(" pas (?:allee? |venue?\\b|ete au (?:taf|travail|boulot))", in: folded).isEmpty { return true }
        return isPast && (DonneesText.hasStem(words, deeds) || words.contains("depuis") || words.contains("hier"))
    }
}

/// L'écran qui va avec une question : la réponse y est, avec tout le reste.
enum AskLinks {
    private static let links: [(stems: [String], id: String)] = [
        (["leve", "lever", "reveil"], "wake_alarm"), (["couche", "dorm", "sommeil"], "short_night"), (["conge", "vacance"], "leave"),
        (["bac", "mention"], "bac_grade"), (["devoir"], "homework"), (["gagn", "salaire"], "month_forecast"), (["paie", "paye"], "pay_date"),
        (["moyenne", "bosse", "travaille"], "weekly_balance"), (["libre"], "weekend_preview"), (["planning", "creneau"], "load_forecast")
    ]

    static func module(_ question: String, active: Set<String>) -> String? {
        let words: [String] = DonneesText.words(question)
        return links.first { (link: (stems: [String], id: String)) -> Bool in active.contains(link.id) && DonneesText.hasStem(words, link.stems) }?.id
    }
}
