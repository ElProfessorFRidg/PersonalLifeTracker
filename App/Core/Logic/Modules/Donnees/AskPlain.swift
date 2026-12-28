import Foundation

/// Ce qu'on demande tel quel : rater demain, une paie trop courte, deux mois à comparer, le bus du retour. Pur.
struct AskPlain {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    let money: (Double) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, page: AppPage? = nil, bars: [AskBar] = []) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, page: page, bars: bars)
    }
    private var isWork: Bool { return has("shift", "taf", "boulot", "job", "travail", "service", "creneau", "boss") }

    func answer() -> AskAnswer? {
        for one in [whyLess, summer, missedShift, forgotten, road, shortPay, whereSlips, pauseRule, papers, slipHours, twoMonths, planReceived, addedHours, clockedWrong, bus, nightWalk, whyGo, aboutMe, newRate, told] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: L'argent

    /// « Pourquoi j'ai touché moins ? » : les heures des deux derniers mois finis disent souvent pourquoi.
    private func whyLess() -> AskAnswer? {
        guard words.contains("pourquoi"), words.contains("moins"), has("touch", "gagn", "paye", "paie", "recu", "salaire") else { return nil }
        let last: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -1)
        let before: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -2)
        let gap: Int = minutes(in: before) - minutes(in: last)
        if gap > 30, minutes(in: last) > 0 {
            return reply("\(Formatting.duration(minutes: gap)) de taf en moins en \(monthName(last.start)) qu'en \(monthName(before.start)).", "Tes heures notées. Compare ta fiche pour être sûr.", "payslip_check")
        }
        if minutes(in: last) == 0 || minutes(in: before) == 0 { return reply("Compare ta fiche à tes heures, ligne par ligne.", "Il me manque un des deux derniers mois.", "payslip_check") }
        return reply("Tes heures n'ont pas baissé. Compare ta fiche ligne par ligne.", "Primes, impôt et jours pas payés changent le net.", "payslip_check")
    }

    /// « Combien j'ai gagné cet été ? » : juillet et août, les derniers passés ou en cours.
    private func summer() -> AskAnswer? {
        guard words.contains("combien"), says("cet ete", "l ete dernier", "pendant l ete"), has("gagn", "argent", "touch", "fait", "boss", "travail", "heure"), !words.contains("si") else { return nil }
        // Un été qui n'a pas commencé : rien à compter, et surtout pas ce mois-ci.
        if words.contains("vais") {
            return calendar.component(.month, from: now) < 7 ? reply("Trop tôt : ton planning va pas jusqu'à l'été.", "Essaie avec tes heures dans le simulateur.", "simulator") : nil
        }
        let thisYear: Int = calendar.component(.year, from: now)
        let year: Int = calendar.component(.month, from: now) >= 7 && !says("l ete dernier") ? thisYear : thisYear - 1
        guard let first = calendar.date(from: DateComponents(year: year, month: 7, day: 1)), let end = calendar.date(from: DateComponents(year: year, month: 9, day: 1)) else { return nil }
        let period: DateInterval = DateInterval(start: first, end: end)
        let done: Int = minutes(in: period)
        guard done > 0 else { return reply("Rien de noté à l'été \(year).") }
        let time: String = Formatting.duration(minutes: done)
        guard has("gagn", "argent", "touch") else { return reply("\(time) de taf à l'été \(year).", "Juillet et août, tes heures notées.") }
        let gross: Double = facts.sessions.filter { $0.activity == .work }.reduce(0) { (sum: Double, s: SessionFact) -> Double in
            guard let contract = facts.contract(on: s.start, placeID: s.placeID, calendar: calendar), let rate = facts.hourlyGross(on: s.start, contract: contract) else { return sum }
            return sum + rate * Double(s.countedSeconds(in: period, base: facts.base, now: now, calendar: calendar)) / 3600
        }
        guard gross > 0 else { return reply("\(time) de taf à l'été \(year). Il me manque ton taux d'alors.", "Juillet et août, tes heures notées.", "pay") }
        return reply("Environ \(money(gross)) brut à l'été \(year), pour \(time).", "Juillet et août, sans majoration ni prime.", "pay")
    }

    /// « Combien je perds si je loupe demain ? » : le créneau de ce jour, au taux du contrat.
    private func missedShift() -> AskAnswer? {
        guard has("perd"), has("loup", "rate", "seche", "manque", "absent") || says("vais pas", "viens pas", "y vais pas", "si je pose", "si je prends") else { return nil }
        let day: Date? = QuickTyping.day(words, now: now, calendar: calendar)
        let ahead: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now }.sorted { $0.start < $1.start }
        guard let first = ahead.first(where: { (one: ShiftFact) -> Bool in day.map { calendar.isDate(one.start, inSameDayAs: $0) } ?? true }) else {
            return reply(day == nil ? "Rien, t'as aucun créneau prévu." : "Rien, t'as pas de taf \(DonneesText.day(day ?? now, calendar: calendar)).", "D'après ton planning dans l'app.")
        }
        let same: [ShiftFact] = ahead.filter { calendar.isDate($0.start, inSameDayAs: first.start) }
        let hours: Double = same.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 3600 }
        guard let contract = facts.contract(on: first.start, calendar: calendar), let rate = facts.hourlyGross(on: first.start, contract: contract) else { return nil }
        // Un congé payé ne fait rien perdre.
        if says("si je pose", "si je prends") {
            return reply("Rien en congé payé. Sans solde, environ \(money(rate * hours)) brut.", "\(DonneesText.capitalized(DonneesText.day(first.start, calendar: calendar))), \(Formatting.duration(minutes: Int((hours * 60).rounded()))). Estimation.", "leave")
        }
        return reply("Environ \(money(rate * hours)) brut, \(DonneesText.day(first.start, calendar: calendar)).", "\(Formatting.duration(minutes: Int((hours * 60).rounded()))) pas payées. Estimation.", "pay")
    }

    /// « Il manque 30 euros sur ma paie » : à vérifier, pas un prix à atteindre.
    private func shortPay() -> AskAnswer? {
        // « On m'a payé 480 € au lieu de 520 € » : pareil.
        let isLess: Bool = says("au lieu de") && has("paye", "paie", "recu", "touche", "verse") && !words.contains("h") && words.filter { Int($0) != nil }.count == 2
        guard isLess || has("manqu"), !has("heure"), isLess || says("sur ma paie", "sur ma paye", "sur mon salaire", "sur ma fiche", "sur ma fiche de paie", "dans ma paie", "a ma paie", "sur mon virement") else { return nil }
        return reply("Compare ta fiche à tes heures, puis réclame par écrit.", "T'as 3 ans pour le faire. À vérifier", "payslip_check", message: .pay)
    }

    /// « Pause obligatoire après 6h », « combien de pause pour 6h de taf ».
    private func pauseRule() -> AskAnswer? {
        guard words.contains("pause"), words.count <= 8, !words.contains("ai"), !words.contains("hier"), says("combien de pause", "combien de temps de pause") || has("obligatoire") || folded.hasPrefix("pause apres"),
              !DonneesText.matches("\\b\\d{1,2} ?h", in: folded).isEmpty, DonneesText.matches("\\b\\d{1,2} ?h", in: folded).count == 1 else { return nil }
        return reply("20 minutes au moins, dès 6 h de taf.", "Avant 18 ans : 30 minutes dès 4 h 30. À vérifier", "breaks")
    }

    /// « Où est mon contrat », « prouve mes heures », « exporte tout en excel ».
    private func papers() -> AskAnswer? {
        if says("ou est mon contrat", "ou se trouve mon contrat", "ou je mets mon contrat", "ou je vois mon contrat", "ou je change mon contrat", "voir mon contrat", "montre mon contrat", "montre moi mon contrat", "ouvre mon contrat") { return reply("Il est dans Emploi.", nil, "", page: .employment) }
        if words.contains("heures"), !has("sup", "combien"), has("prouv", "preuve", "justif") { return reply("Un dossier avec tes heures, prêt à envoyer.", nil, "proof_pack") }
        if has("export", "sauvegard"), words.contains("tout") || says("mes donnees"), !words.contains("excel") && !words.contains("csv") {
            return reply("Un fichier avec tout dedans, à garder où tu veux.", nil, "", page: .backup)
        }
        if words.contains("excel") || words.contains("csv") || words.contains("tableur") || (has("export") && !words.contains("agenda") && !words.contains("calendrier") && !words.contains("planning") && !words.contains("heures")) {
            return reply("Ton relevé s'exporte en tableau depuis Paie.", "Pour tout garder : la sauvegarde, dans les Réglages.", "pay")
        }
        if has("notif"), words.contains("pourquoi"), says("pas de", "plus de", "aucune") { return reply("Vérifie qu'iOS les autorise.", nil, "smart_notifications") }
        return nil
    }

    /// « Qu'est-ce que j'ai oublié de noter ? » : tes créneaux passés sans session, sur deux semaines.
    private func forgotten() -> AskAnswer? {
        // « Sessions à confirmer », « confirme hier » : où ça se fait, et combien il en reste.
        if says("a confirmer", "confirme hier", "confirmer hier", "confirme tout", "tout confirmer", "valide tout", "tout valider", "valide hier", "valide mes heures", "confirme mes heures", "c est bon pour hier"), !has("planning", "creneau", "rdv") {
            let waiting: Int = facts.sessions.filter { !$0.isConfirmed && !$0.isRunning }.count
            return waiting == 0 ? reply("Rien à confirmer, tout est compté.") : reply("\(DonneesText.plural(waiting, "session", "sessions")) à confirmer.", nil, "now_card")
        }
        guard has("oubli"), says("oublie de noter", "oublie de pointer", "oublie de confirmer", "rien oublie", "oublie quelque chose", "oublie un truc"),
              words.first == "qu" || words.first == "quoi" || says("j ai rien oublie", "ai je", "est ce que", "oublie quoi", "quoi que j ai") else { return nil }
        guard let since = calendar.date(byAdding: .day, value: -14, to: now) else { return nil }
        let gaps: [ShiftFact] = facts.shifts.filter { (one: ShiftFact) -> Bool in
            one.activity == .work && one.end <= now && one.start >= since && !facts.sessions.contains { $0.activity == .work && $0.start < one.end && ($0.end ?? now) > one.start }
                && !facts.leaves.contains { PlanningRules.leaveCovers(day: one.start, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
        }.sorted { $0.start < $1.start }
        if gaps.isEmpty { return reply("Rien, tout est noté depuis deux semaines.", nil, "missing_hours") }
        let days: [String] = gaps.suffix(3).map { DonneesText.day($0.start, calendar: calendar) }
        return reply("\(DonneesText.capitalized(days.joined(separator: ", "))) : prévu au planning, aucune session.", gaps.count > 3 ? "Et \(gaps.count - 3) avant." : nil, "missing_hours")
    }

    /// « Y a combien de route jusqu'au taf ? »
    private func road() -> AskAnswer? {
        guard says("combien de route", "combien de trajet", "temps de route", "minutes de route", "heure de route"), !has("coute", "prix", "essence") else { return nil }
        return reply("Tes vrais temps de trajet sont là.", nil, "travel_calibration")
    }

    private func whereSlips() -> AskAnswer? {
        if says("fiche de paie", "fiches de paie", "bulletin de paie"), has("telecharg", "recuper", "recevoir") { return reply("Ton employeur te l'envoie. Prends-la en photo, je la compare à tes heures.", nil, "payslip_check") }
        guard says("fiche de paie", "fiches de paie", "bulletin de paie", "bulletins de paie"), words.contains("ou"),
              words.contains("sont") || words.contains("est") || words.contains("trouve") || words.contains("trouver") else { return nil }
        return reply("Ton employeur te l'envoie. Prends-la en photo, je la compare à tes heures.", nil, "payslip_check")
    }

    /// « Ma fiche de paie dit 82 heures, c'est normal ? » : contre les heures notées du mois payé.
    private func slipHours() -> AskAnswer? {
        guard has("fiche", "bulletin"), words.contains("paie") || words.contains("paye") || words.contains("salaire"),
              let found = DonneesText.matches("(\\d{1,3})(?:[.,](\\d{1,2}))? ?h(?:eures?)?\\b", in: folded).first, found.count > 1, let whole = Double(found[1]), whole >= 5, whole <= 250 else { return nil }
        let said: Double = whole + (found.count > 2 ? Double("0.\(found[2])") ?? 0 : 0)
        // Un mois nommé, sinon le dernier fini.
        let named: AskPeriod? = AskRules.period(words, now: now, calendar: calendar)
        let month: DateInterval = named?.interval ?? FactPeriods.month(now, calendar: calendar, offset: -1)
        let done: Int = minutes(in: month)
        let name: String = monthName(month.start)
        if done == 0 { return reply("Rien de noté en \(name) : je peux pas comparer.", nil, "payslip_check") }
        let gap: Int = Int((said * 60).rounded()) - done
        let mine: String = Formatting.duration(minutes: done)
        if abs(gap) <= 30 { return reply("Oui, t'as noté \(mine) en \(name).", "Tes heures notées.", "payslip_check") }
        return reply("T'as noté \(mine) en \(name) : \(Formatting.duration(minutes: abs(gap))) \(gap < 0 ? "de moins" : "de plus") sur la fiche.",
                     "Regarde si la fiche couvre tout le mois.", "payslip_check", message: gap < 0 ? .pay : nil)
    }

    private func minutes(in period: DateInterval) -> Int {
        return facts.sessions.filter { $0.activity == .work && $0.end != nil && $0.isConfirmed }
            .reduce(0) { $0 + $1.countedSeconds(in: period, base: facts.base, now: now, calendar: calendar) } / 60
    }

    private func monthName(_ date: Date) -> String { return DonneesText.months[calendar.component(.month, from: date) - 1] }

    /// « Compare décembre et novembre » : chaque mois nommé, à sa dernière venue.
    private func twoMonths() -> AskAnswer? {
        guard has("compar", "mieux") || !Set(words).isDisjoint(with: ["plus", "moins", "ou"]), !words.contains("combien") else { return nil }
        let current: Int = calendar.component(.month, from: now)
        var starts: [Date] = []
        for word in words {
            guard let index = DonneesText.months.firstIndex(where: { DonneesText.fold($0) == word }) else { continue }
            let back: Int = (current - index - 1 + 12) % 12
            let start: Date = FactPeriods.month(now, calendar: calendar, offset: -back).start
            if !starts.contains(start) { starts.append(start) }
        }
        guard starts.count == 2 else { return nil }
        let wantsPay: Bool = has("gagn", "touch", "salaire", "argent", "paye")
        let values: [Double] = starts.map { (start: Date) -> Double in
            let month: DateInterval = FactPeriods.month(start, calendar: calendar)
            let span: DateInterval = DateInterval(start: month.start, end: max(month.start, min(month.end, now)))
            return wantsPay ? facts.grossEstimate(in: span, now: now, calendar: calendar) ?? 0 : Double(minutes(in: month))
        }
        func text(_ value: Double) -> String { return value == 0 ? "rien" : (wantsPay ? "\(money(value)) brut" : Formatting.duration(minutes: Int(value))) }
        if values == [0, 0] { return reply("Rien de noté sur les deux.", nil, "self_compare") }
        let bars: [AskBar] = zip(starts, values).map { AskBar(label: DonneesText.capitalized(monthName($0)), spoken: monthName($0), value: $1, text: text($1), isMain: $1 == values.max()) }
        let isOpen: Bool = starts.contains { calendar.isDate($0, equalTo: now, toGranularity: .month) }
        return reply("\(DonneesText.capitalized(monthName(starts[0]))) : \(text(values[0])). \(DonneesText.capitalized(monthName(starts[1]))) : \(text(values[1])).",
                     isOpen ? "\(DonneesText.capitalized(monthName(now))) n'est pas fini." : (wantsPay ? "Estimation, sans prime." : "Tes heures notées."), "self_compare", bars: bars)
    }

    /// « Change mon salaire horaire » : le taux, pas ce que t'as gagné.
    private func newRate() -> AskAnswer? {
        guard let first = words.first, ["change", "changer", "modifie", "modifier", "corrige", "corriger"].contains(first) || says("comment changer", "comment modifier", "comment je change"), has("salaire", "taux", "paye", "paie"), !words.contains("jour"), !words.contains("date") else { return nil }
        return reply("Ton taux est en haut de Paie.", nil, "pay")
    }

    // MARK: Le planning

    /// « Mon manager m'a envoyé le planning par SMS » : à coller, pas à envoyer.
    private func planReceived() -> AskAnswer? {
        guard has("planning", "horaire"), says("m a envoye", "m ont envoye", "ai recu", "viens de recevoir", "m a donne", "m ont donne", "m a transfere"), !words.contains("pas") else { return nil }
        if has("photo", "papier", "capture", "pdf", "fichier", "excel") { return reply("Une photo, un fichier ou un message suffit.", page: .planningImport) }
        return reply("Copie-le, puis colle-le ici : je le range.", nil, "planning_text")
    }

    /// « Ils m'ont ajouté des heures sans me demander ».
    private func addedHours() -> AskAnswer? {
        guard has("ajout", "rajout", "impos", "colle", "mis"), says("sans me demander", "sans mon accord", "sans me prevenir", "sans prevenir", "sans me le dire", "sans m en parler") else { return nil }
        return reply("Tu peux dire non si t'es prévenu moins de 3 jours avant, ou si ça dépasse la limite de ton contrat.", "Temps partiel. À vérifier", "notice_check")
    }

    /// « J'ai pointé 10 minutes trop tard ce matin ».
    private func clockedWrong() -> AskAnswer? {
        guard has("pointe", "badge"), says("trop tard", "trop tot", "en retard", "en avance", "au mauvais moment", "a la mauvaise heure"), says("j ai", "je me suis") else { return nil }
        return reply("Dis-moi la vraie heure, « j'ai commencé à 9h ».")
    }

    // MARK: Y aller, en revenir

    private func bus() -> AskAnswer? {
        guard has("bus", "metro", "tram", "train", "rer") else { return nil }
        if says("plus de bus", "plus de metro", "plus de tram", "plus de train", "plus de rer", "pas de bus", "pas de metro", "pas de tram", "pas de train", "dernier bus", "dernier metro", "dernier tram", "dernier train", "dernier rer") {
            guard has("shift", "service", "taf", "boulot", "rentr", "retour", "soir", "fini", "dernier") else { return nil }
            if words.contains("quand") || says("quelle heure") { return reply("J'ai pas les horaires des transports.") }
            return reply("J'ai pas les horaires des transports. Dis-le au taf : le message est prêt.", nil, "work_messages")
        }
        if words.count <= 6, says("quelle heure", "quand", "prochain", "horaire", "horaires", "y a un bus", "y a un train", "y a un metro", "y a un tram", "y a un rer"), !says("je prends", "je dois prendre", "prendre") { return reply("J'ai pas les horaires des transports. Je sais te dire quand partir.", nil, "travel_departure") }
        guard says("quelle heure", "quand"), says("je prends", "je dois prendre", "prendre"), let next = facts.shifts.filter({ $0.start > now }).min(by: { $0.start < $1.start }) else { return nil }
        return reply("Tu commences à \(Formatting.clock(next.start, calendar: calendar)) \(DonneesText.day(next.start, calendar: calendar)). J'ai pas les horaires des transports.", nil, "travel_departure")
    }

    private func nightWalk() -> AskAnswer? {
        guard has("rentr"), says("a pied la nuit", "seul la nuit", "seule la nuit", "tout seul la nuit", "toute seule la nuit", "a pied le soir", "seule le soir", "seul le soir") else { return nil }
        return reply("Partage ta position à un proche avant de partir. Le 17 ou le 112 si t'es suivi.")
    }

    // MARK: En passant

    /// « Donne-moi une raison d'y aller » : ce que ça rapporte, et quand c'est fini.
    private func whyGo() -> AskAnswer? {
        guard says("une raison d y aller", "une bonne raison", "pourquoi j irais", "pourquoi y aller", "pourquoi je bosse", "a quoi ca sert de bosser") else { return nil }
        guard let next = facts.shifts.filter({ $0.activity == .work && $0.end > now }).min(by: { $0.start < $1.start }), let contract = facts.contract(on: next.start, calendar: calendar), let rate = facts.hourlyGross(on: next.start, contract: contract) else {
            return reply("Aucune : t'as rien de prévu.")
        }
        return reply("Environ \(money(rate * next.end.timeIntervalSince(next.start) / 3600)) brut, et à \(Formatting.clock(next.end, calendar: calendar)) c'est plié.", "Estimation, d'après ton planning.")
    }

    /// Une nouvelle, pas une question : l'endroit où elle se note.
    private func told() -> AskAnswer? {
        let asking: Set<String> = ["combien", "quand", "quel", "quelle", "pourquoi", "comment", "si"]
        let hasNumber: Bool = words.contains { Int($0) != nil }
        if has("chef", "patron", "manager", "responsable", "gerant", "collegue"), words.contains(where: { $0.count >= 9 && $0.allSatisfy { $0.isNumber } }) { return reply("Garde son nom et son numéro ici.", nil, "work_contacts") }
        if says("c etait l enfer", "c etait horrible", "journee de merde", "journee pourrie", "sale journee", "journee horrible", "c etait la merde", "c etait une galere") { return reply("Aïe. Souffle une minute, c'est fini.", nil, "rough_day") }
        if words.first == "reveil", words.count <= 5, words.contains(where: { $0.first?.isNumber == true }) { return reply("Ton réveil se règle ici.", nil, "wake_alarm") }
        if !asking.isDisjoint(with: words) { return nil }
        if hasNumber, says("mon jour de paie", "jour de paie", "je suis paye le", "je suis payee le", "la paie tombe le", "ma paie tombe le", "mon salaire arrive le", "mon salaire tombe le", "ma paie arrive le", "je suis paye tous les", "je suis payee tous les") { return reply("Choisis-le ici, je compte les jours.", nil, "pay_date") }
        if hasNumber, says("j ai recu", "j ai touche", "ma paie de", "ma paye de", "mon salaire de"), has("euro", "balle") || folded.contains("€"), !has("pourboire", "tips", "mamie", "papi", "papy", "parent", "mere", "pere", "maman", "papa", "cadeau", "noel", "anniv", "vinted", "bourse", "caf", "rembours") { return reply("Vérifie ici si le compte y est.", nil, "payslip_check") }
        if says("je commence chez", "je commence a bosser chez", "je suis pris chez", "je suis prise chez", "j ai ete pris chez", "j ai ete prise chez", "je demarre chez") { return reply("Bien joué ! Une photo du contrat remplit tout.", page: .employment) }
        return nil
    }

    private func aboutMe() -> AskAnswer? {
        guard says("tu sers a quoi", "a quoi tu sers", "elle sert a quoi", "ca sert a quoi cette app", "a quoi sert l app", "elle fait quoi l app", "elle fait quoi cette app") else { return nil }
        return reply("À compter tes heures et ton argent, ranger ton planning et connaître tes droits.")
    }
}
