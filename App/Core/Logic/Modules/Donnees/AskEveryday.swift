import Foundation

/// Les questions de tous les jours : sortir, se reposer, enchaîner, poser un jour. Ta réponse d'abord, jamais la définition d'un mot. Pur.
struct AskEveryday {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, page: AppPage? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, page: page)
    }
    private func day(_ date: Date) -> String { return DonneesText.day(date, calendar: calendar) }
    private var ask: AskContext { return AskContext(words: words, folded: folded, facts: facts, now: now, calendar: calendar) }
    private var today: Date { return calendar.startOfDay(for: now) }

    func answer() -> AskAnswer? {
        if ["mes droits", "c est quoi mes droits", "j ai droit a quoi", "a quoi j ai droit", "j ai le droit a quoi", "quels sont mes droits"].contains(folded) { return reply("Mutuelle, visite, formation, révisions : c'est trié pour toi.", nil, "job_perks") }
        // « Combien de jours d'affilée j'ai le droit » : la règle, dans AskTopics.
        if has("droit", "legal", "obligatoire", "interdit", "maximum") || words.contains("max") { return nil }
        for one in [small, planningChange, countdown, untilNext, nextOne, unpaid, extraRate, paidBreak, dayToPose, streak, lastSession, onlyStart, rest, goingOut, usualDay] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: Trois mots

    private func small() -> AskAnswer? {
        if ["aide", "help", "aide moi"].contains(folded) || says("tu sais faire quoi", "tu sais faire", "tu peux faire", "tu peux faire quoi", "tu fais quoi", "que sais tu faire") {
            return reply("Tes heures, ton argent, ton planning, tes droits. Demande comme tu parles.")
        }
        if ["annule tout"].contains(folded) { return reply("Dis-moi quel jour, par exemple : annule samedi.") }
        if folded == "stop" || folded == "tais toi" { return reply("D'accord.") }
        if has("notif", "rappel"), says("pas recu", "pas eu", "pas sonne", "recois pas", "rien recu") { return reply("Vérifie qu'iOS les autorise.", nil, "smart_notifications") }
        if says("marche pas", "bug", "ca bug", "compte pas mes heures", "compte pas", "a pas compte") && !has("jour", "ferie", "paye", "pause", "reveil") { return reply("Le diagnostic te dit ce qui bloque.", page: .diagnostic) }
        if says("quelle heure il est", "il est quelle heure", "quelle heure est il") { return reply("\(Formatting.clock(now, calendar: calendar)).") }
        if says("on est quel jour", "quel jour on est", "quel jour sommes nous", "on est le combien", "quelle date on est") { return reply("\(DonneesText.capitalized(day(now))).") }
        if says("motive moi", "motives moi", "besoin de motivation", "donne moi du courage", "encourage moi") {
            return motivation()
        }
        if says("blague", "blagues", "fais moi rire", "une vanne") {
            let index: Int = abs(calendar.dateComponents([.day], from: Date(timeIntervalSinceReferenceDate: 0), to: now).day ?? 0) + calendar.component(.minute, from: now)
            return reply(AskEveryday.jokes[index % AskEveryday.jokes.count])
        }
        if says("j en ai marre", "j ai la flemme", "la flemme d y aller", "flemme d aller bosser", "la flemme de bosser", "ras le bol", "j en ai ras le bol", "ca me saoule", "ca me soule", "me stresse", "me stress", "m enerve", "me gonfle", "me prend la tete", "j ai pas envie d y aller", "pas envie d aller bosser", "pas envie d y aller", "j en peux plus de ce taf", "j en peux plus du taf", "j en peux plus de ce boulot", "pas envie de bosser") {
            guard let next = nextFreeDay else { return reply("Je comprends. Souffle, ça va passer.") }
            let left: Int = calendar.dateComponents([.day], from: today, to: next).day ?? 0
            return reply("Je comprends. T'es libre \(left == 1 ? "demain" : day(next)).", nil, "rest_alert")
        }
        if says("meteo", "il fait quel temps", "quel temps il fait", "quel temps fait il", "combien il fait dehors", "il fait combien dehors", "quel temps il va faire", "il fait beau", "il va faire beau", "il fait froid", "il fait chaud") || (words.count <= 5 && has("pleut", "pleuvoir")) { return reply("J'ai pas la météo.") }
        if says("t es une ia", "tu es une ia", "t es un robot", "tu es un robot", "t es chatgpt", "t es humain") { return reply("Non, juste un carnet qui sait lire. Tout reste sur ton téléphone.") }
        if says("mal dormi", "pas dormi", "peu dormi") || !DonneesText.matches(" j ai dormi [2-6] ?h", in: " " + folded).isEmpty { return reply("Aïe. Je regarde quand tes nuits sont trop courtes.", nil, "short_night") }
        if says("je mange quoi", "on mange quoi", "quoi manger") { return reply("J'ai pas vue sur ton frigo.") }
        if says("fait engueuler", "fait crier dessus", "m a engueule", "m a engueulee", "m a crie dessus", "fait gronder", "mal parle", "fait pourrir") { return reply("Aïe. Note ta journée, ça sert si ça recommence.", nil, "rough_day") }
        if has("chef", "patron", "manager", "boulot", "taf", "collegue"), has("chiant", "relou", "deteste", "saoul", "insupportable", "mechant") || words.contains("con") || words.contains("conne") {
            return reply("Aïe. Note ta journée, ça sert si ça recommence.", nil, "rough_day")
        }
        if says("j ai mal au dos", "j ai mal aux jambes", "j ai mal au poignet", "j ai mal a la main", "j ai mal a l epaule", "je me suis fait mal") {
            return reply("Repose-toi. Si c'est arrivé au taf, préviens sous 24 h.", "À vérifier", "work_messages", message: .accident)
        }
        if says("j ai une question", "je peux te demander un truc", "je sais pas quoi faire") { return reply("Vas-y : tes heures, ton argent, ton planning, tes droits.") }
        if JobSaying.isForgotten(folded), !words.contains("hier"), !words.contains(where: { DonneesText.weekdays.contains($0) }), DonneesText.matches("\\d{1,2} ?h", in: folded).count < 2 { return reply("Dis-moi tes heures, par exemple : hier 14h 18h.") }
        if says("bonne nuit", "je vais dormir", "je vais me coucher"), !words.contains("quelle") { return goodNight() }
        if says("j ai faim", "j ai la dalle") { return reply("Va manger, le reste attend.") }
        if says("je m ennuie", "jm ennuie", "je me fais chier", "je me fais iech") { return reply("Va voir ton récap, il y a des chiffres que tu devines pas.", nil, "recaps") }
        if ["ptn", "putain", "merde", "fait chier", "ca saoule", "relou"].contains(folded) { return reply("Souffle un coup. Je peux faire quoi ?") }
        if says("je suis fatigue", "je suis fatiguee", "je suis creve", "je suis crevee", "je suis mort", "je suis morte", "j en peux plus", "je suis ko", "je suis epuise", "je suis epuisee")
            || ["trop fatigue", "trop fatiguee", "fatigue", "fatiguee", "creve", "crevee", "trop creve", "trop crevee", "epuise", "epuisee"].contains(folded) {
            guard let next = nextFreeDay else { return reply("Souffle un peu.", nil, "rest_alert") }
            return reply("Tiens bon. Ton prochain jour libre : \(day(next)).", nil, "rest_alert")
        }
        return nil
    }

    /// Un vrai chiffre à soi, jamais un slogan : la prochaine paie en heures, le prochain jour libre.
    private func motivation() -> AskAnswer {
        let ahead: ShiftFact? = facts.shifts.filter { $0.activity == .work && $0.end > now }.min { $0.start < $1.start }
        let rest: String? = nextFreeDay.map { "Ton prochain jour libre : \(day($0))." }
        guard let next = ahead, let gross = facts.gross(of: [next], now: now, calendar: calendar), gross > 0 else {
            return reply(ahead == nil ? "Rien de prévu en taf. Profite." : "Ça va passer vite.", rest, "")
        }
        let euros: Int = Int(gross.rounded())
        return reply("Ton prochain créneau, c'est environ \(euros)\u{00A0}€ brut.", rest ?? "\(Formatting.duration(minutes: next.minutes)) et c'est plié.", "")
    }

    static let jokes: [String] = [
        "Mon chef m'a dit : passe une bonne journée. Alors je suis rentré chez moi.",
        "Le réveil et moi, c'est compliqué. Lui il insiste, moi je repousse.",
        "J'ai demandé une augmentation. On m'a donné plus d'heures.",
        "La pause de 20 minutes, c'est comme les vacances. Ça passe toujours trop vite.",
        "C'est l'histoire d'un créneau de 5 h du matin. Personne n'a ri.",
        "Le dimanche, je dors. Le lundi aussi, mais debout."
    ]

    /// « Mon chef peut changer mon planning ? » : le délai, pas la semaine.
    private func planningChange() -> AskAnswer? {
        guard words.contains("planning") || words.contains("horaires") || words.contains("horaire") || has("creneau"), has("chang", "modif", "prevenir", "prevenu"),
              has("chef", "patron", "manager", "responsable", "employeur") || says("on peut me", "ils peuvent me", "a la derniere minute", "au dernier moment"), !words.contains("dit") else { return nil }
        let hours: Double = facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0
        if hours >= HorNoticeLaw.fullTimeWeeklyHours { return reply("Oui, en te prévenant assez tôt. Le délai est dans ta convention.", "Temps plein. À vérifier", "notice_check") }
        return reply("Oui, mais \(HorNoticeLaw.defaultWorkingDays) jours ouvrés avant. \(HorNoticeLaw.floorWorkingDays) au moins si un accord le prévoit.", "Temps partiel. À vérifier", "notice_check")
    }

    /// « Combien de semaines avant l'été ? », « c'est dans combien de temps Noël ? »
    private func countdown() -> AskAnswer? {
        guard words.contains("combien"), words.contains("avant") || words.contains("dans"), words.contains("jours") || words.contains("semaines") || words.contains("temps") || words.contains("dodos"),
              !has("boss", "travail", "taf", "conge", "repos", "paye", "cours") else { return nil }
        let isSummer: Bool = words.contains("ete")
        // « Combien de jours avant 2027 ? »
        if let year = words.compactMap({ Int($0) }).first(where: { $0 == calendar.component(.year, from: now) + 1 }), !AskContext.namesDay(" " + folded + " "),
           let first = calendar.date(from: DateComponents(year: year, month: 1, day: 1)), let left = calendar.dateComponents([.day], from: today, to: first).day {
            return reply(left == 1 ? "Demain !" : "\(left) jours. \(DonneesText.capitalized(day(first))).")
        }
        let text: String = " " + folded + " "
        guard isSummer || AskContext.namesDay(text), let date = AskContext.namedDay(isSummer ? ["21", "juin"] : words, now: now, calendar: calendar, future: true) else { return nil }
        let days: Int = calendar.dateComponents([.day], from: today, to: date).day ?? 0
        if days == 0 { return reply("C'est aujourd'hui.") }
        if words.contains("semaines"), days >= 14 {
            let rest: Int = days % 7
            return reply("\(days / 7) semaines\(rest == 0 ? "" : " et \(DonneesText.plural(rest, "jour", "jours"))"). \(DonneesText.capitalized(day(date))).")
        }
        return reply("\(DonneesText.plural(days, words.contains("dodos") ? "dodo" : "jour", words.contains("dodos") ? "dodos" : "jours")). \(DonneesText.capitalized(day(date))).")
    }

    /// « Combien de temps avant mon prochain taf ? » : la durée, pas le total du mois.
    private func untilNext() -> AskAnswer? {
        guard says("combien de temps avant", "dans combien de temps"), has("taf", "boss", "travail", "service", "creneau", "commence", "cours") else { return nil }
        let isStudy: Bool = words.contains("cours")
        guard let next = facts.nextShift(after: now, activity: isStudy ? .education : .work) else { return nil }
        let minutes: Int = Int(next.start.timeIntervalSince(now) / 60)
        let hours: Int = minutes / 60
        let length: String = minutes < 60 ? "\(minutes) min" : (hours < 24 ? Formatting.duration(minutes: minutes) : DonneesText.plural(hours / 24, "jour", "jours") + (hours % 24 == 0 ? "" : " et \(hours % 24) h"))
        return reply("Dans \(length) : \(day(next.start)) à \(Formatting.clock(next.start, calendar: calendar)).", "D'après ton planning dans l'app.")
    }

    /// « C'est quoi mon prochain shift ? », « prochain taf ».
    private func nextOne() -> AskAnswer? {
        guard words.count <= 8, words.contains("prochain") || words.contains("prochaine"), has("shift", "creneau", "service", "taf", "boulot", "vacation", "garde"),
              !words.contains("combien"), !has("gagn", "paie", "paye", "appel", "rappel", "note", "ajout", "supprim", "annul", "chang", "echang", "envoi", "trajet", "mois", "semaine", "jour", "dimanche", "samedi", "matin", "soir") else { return nil }
        guard let next = facts.nextShift(after: now, activity: .work) else { return reply("J'ai aucun créneau de taf à venir.") }
        let spot: String = facts.place(next.placeID).map { ", \($0.name)" } ?? ""
        return reply("\(DonneesText.capitalized(DonneesText.nearDay(next.start, now: now, calendar: calendar))), de \(Formatting.clock(next.start, calendar: calendar)) à \(Formatting.clock(next.end, calendar: calendar))\(spot).", "D'après ton planning dans l'app.")
    }

    /// Demain, dit au moment de se coucher. Après minuit, la nuit est déjà celle d'aujourd'hui.
    private func goodNight() -> AskAnswer {
        let isLate: Bool = calendar.component(.hour, from: now) < 5
        let next: Date = isLate ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let first: ShiftFact? = facts.shifts.filter { calendar.isDate($0.start, inSameDayAs: next) && $0.start > now }.min { $0.start < $1.start }
        let name: String = isLate ? "Tout à l'heure" : "Demain"
        guard let shift = first else { return reply("Bonne nuit. Rien de prévu \(name.lowercased()).") }
        return reply("Bonne nuit. \(name) : \(AskContext.name(shift)) \(AskRules.span(shift, calendar: calendar)).", nil, "wake_alarm")
    }

    // MARK: L'argent

    private func unpaid() -> AskAnswer? {
        guard says("paie est pas", "paie n est pas", "salaire est pas", "salaire n est pas", "paie pas", "paye pas", "payes pas", "paient pas", "pas paye", "pas payee", "pas ete paye", "pas ete payee", "pas recu ma paie", "pas recu ma paye", "pas eu ma paie", "pas eu ma paye", "pas recu mon salaire", "pas me payer", "refuse de me payer", "refuse de payer", "veut pas payer"), !has("pause", "ferie", "conge", "trajet") else { return nil }
        return reply("Réclame par écrit, le message est prêt. Tes heures notées font preuve.", nil, "work_messages", message: .pay)
    }

    /// « Les heures sup sont payées combien ? » : le tarif, pas ta paie du mois.
    private func extraRate() -> AskAnswer? {
        guard words.contains("sup") || has("supplementaire", "complementaire"), has("paye", "major", "taux", "pourcent"), !has("gagn", "touch"), !words.contains("ai") else { return nil }
        let isPartTime: Bool = (facts.contract(on: now, calendar: calendar)?.weeklyHours).map { $0 > 0 && $0 < 35 } ?? false
        if isPartTime || has("complementaire") {
            return reply("+10 % jusqu'à un dixième de ton contrat, +25 % au-delà.", "Temps partiel, sauf accord. À vérifier", "pay")
        }
        return reply("+25 % les huit premières de la semaine, +50 % ensuite.", "Au-delà de 35 h, sauf accord. À vérifier", "pay")
    }

    private func paidBreak() -> AskAnswer? {
        guard has("pause"), has("paye"), !words.contains("combien"), !words.contains("ai") else { return nil }
        // Ta convention le dit : plus besoin d'un « si ».
        if let one = facts.contract(on: now, calendar: calendar), facts.payRules != .none,
           let paid = ArgentConfig.pack(facts: facts, contract: one).premiums.first(where: { DonneesText.fold($0.name).contains("pause") }) {
            return reply("Oui, \(DonneesText.percentText(paid.percent)) de ton temps de taf en plus, sur une ligne à part de ta fiche.", "\(paid.source) À vérifier", "pay")
        }
        return reply("Seulement si tu restes à la disposition du taf, ou si ta convention le prévoit.", "À vérifier", "breaks")
    }

    // MARK: Les jours

    /// « Je peux poser le 20 ? » : ce qu'il y a ce jour-là, et le message.
    private func dayToPose() -> AskAnswer? {
        // « Je veux mon samedi », « demande mon dimanche », « je veux pas bosser vendredi ».
        let wants: Bool = says("veux pas bosser", "voudrais pas bosser", "veux pas travailler", "ne pas bosser", "ne pas travailler")
            || onlyAsksForADay && words.contains("mon") && (words.contains("veux") || words.contains("voudrais") || words.contains("avoir") || words.contains("demande"))
        guard wants || words.contains("poser") || words.contains("pose") || words.contains("prendre") || words.contains("demander"),
              wants || has("conge", "repos") || words.contains("jour") || words.contains("poser") || onlyAsksForADay, !words.contains("combien"), !words.contains("quand"),
              let target = AskContext.nextDay(words, now: now, calendar: calendar) else { return nil }
        if facts.isDayOff(target, calendar: calendar) { return reply("T'es déjà en congé \(day(target)).", nil, "leave") }
        let work: [ShiftFact] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: target) }
        if work.isEmpty { return reply("Pas besoin, rien de prévu en taf \(day(target)).", "D'après ton planning dans l'app.") }
        return reply("Tu bosses \(work.map { AskRules.span($0, calendar: calendar) }.joined(separator: ", puis ")) \(day(target)). Le message est prêt.", nil, "work_messages", message: .dayOff)
    }

    /// « Je peux prendre mon vendredi ? » : rien d'autre dans la phrase, sinon « prendre le train jeudi » y passerait.
    private var onlyAsksForADay: Bool {
        let small: Set<String> = ["je", "peux", "pourrais", "on", "peut", "prendre", "demander", "mon", "ma", "le", "la", "journee", "de", "du", "demain", "apres", "veux", "voudrais", "avoir", "demande"]
        return words.allSatisfy { small.contains($0) || DonneesText.weekdays.contains($0) || Int($0) != nil }
    }

    /// Les jours de taf, faits et prévus.
    private var workDays: Set<Date> {
        return Set(facts.sessions.filter { $0.activity == .work && $0.start <= now }.map { calendar.startOfDay(for: $0.start) }
            + facts.shifts.filter { $0.activity == .work && $0.end > now }.map { calendar.startOfDay(for: $0.start) })
    }

    private func streak() -> AskAnswer? {
        guard has("affile", "enchain") || says("de suite", "a la suite"), has("jour", "boss", "taf", "travail"), !has("repos", "libre") else { return nil }
        let days: Set<Date> = workDays
        if words.contains("ai") || has("record") || says("le plus") {
            let best: Int = ContratWork.longestStreak(days: days.filter { $0 <= today }, calendar: calendar)
            return best == 0 ? nil : reply("\(DonneesText.plural(best, "jour", "jours")) d'affilée au plus.", "D'après tes heures notées.", "rest_alert")
        }
        guard let first = days.filter({ $0 >= today }).min() else { return reply("Aucun jour de taf prévu.", nil, "rest_alert") }
        var last: Date = first
        while let next = calendar.date(byAdding: .day, value: 1, to: last), days.contains(next) { last = next }
        var start: Date = first
        while let before = calendar.date(byAdding: .day, value: -1, to: start), days.contains(before) { start = before }
        let count: Int = (calendar.dateComponents([.day], from: start, to: last).day ?? 0) + 1
        if count == 1 { return reply("Un seul : \(day(first)).", "D'après ton planning dans l'app.", "rest_alert") }
        return reply("\(count) jours, du \(day(start)) au \(day(last)).", "D'après ton planning dans l'app.", "rest_alert")
    }

    private func isBusy(_ date: Date) -> Bool {
        let end: Date = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        return facts.shifts.contains { $0.activity != .personal && $0.start < end && $0.end > date }
    }

    /// Après le dernier créneau connu, un jour vide peut juste être un planning pas encore arrivé.
    private var nextFreeDay: Date? {
        guard let last = facts.shifts.filter({ $0.activity != .personal }).map({ $0.start }).max(), last > now else { return nil }
        return (1..<21).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.first { $0 < last && !isBusy($0) }
    }

    /// « Ma dernière session. »
    private func lastSession() -> AskAnswer? {
        guard says("derniere session", "dernier shift", "dernier creneau", "derniere journee de taf"), words.count <= 6, !has("supprim", "enlev", "corrig", "modif", "annul"),
              let last = facts.sessions.filter({ $0.activity == .work && $0.end != nil }).max(by: { $0.start < $1.start }), let end = last.end else { return nil }
        return reply("\(DonneesText.capitalized(day(last.start))), de \(Formatting.clock(last.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)).", "\(Formatting.duration(minutes: last.countedMinutes(base: facts.base, now: now, calendar: calendar))) comptées.", "day_replay")
    }

    /// « Demain matin 8h » : une heure seule, on ne sait pas quand ça finit.
    private func onlyStart() -> AskAnswer? {
        // « Mon chef m'a mis samedi » : le jour est là, il manque les heures.
        if has("chef", "patron", "manager", "gerant", "boss"), says("m a mis", "m a mise", "me met", "m a rajoute", "m a ajoute", "m a colle"), !folded.contains(where: { $0.isNumber }), let date = AskContext.nextDay(words, now: now, calendar: calendar) {
            return reply("À quelle heure ? Dis « \(DonneesText.weekdays[calendar.component(.weekday, from: date) - 1]) 14h 18h ».")
        }
        // « Je remplace Emma samedi » : pareil.
        if words.starts(with: ["je", "remplace"]) || says("je bosse a la place de", "je vais remplacer", "je prends le creneau de", "je prends le shift de"), !folded.contains(where: { $0.isNumber }), let date = AskContext.nextDay(words, now: now, calendar: calendar) {
            return reply("À quelle heure ? Dis « \(DonneesText.weekdays[calendar.component(.weekday, from: date) - 1]) 14h 18h ».")
        }
        if words.count <= 4, words.filter({ !DonneesText.matches("^\\d{1,2}h?(?:\\d{2})?$", in: $0).isEmpty }).count == 1, let date = AskContext.nextDay(words, now: now, calendar: calendar),
           words.allSatisfy({ (word: String) -> Bool in Int(word.replacingOccurrences(of: "h", with: "")) != nil || word == "h" || DonneesText.weekdays.contains(word) || ["demain", "matin", "soir", "aprem", "a", "taf", "boulot", "boss"].contains(word) }) {
            let name: String = calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: now) ?? now) ? "demain" : DonneesText.weekdays[calendar.component(.weekday, from: date) - 1]
            let hour: Int = words.lazy.compactMap { (word: String) -> Int? in word.first?.isNumber == true ? Int(word.prefix { $0.isNumber }) : nil }.first ?? 8
            return reply("Et tu finis quand ? Dis « \(name) \(hour)h \((hour + 4) % 24)h ».")
        }
        return nil
    }

    /// « C'est quoi mon prochain jour de repos ? », « mon dernier jour de repos ? »
    private func rest() -> AskAnswer? {
        if let evenings = freeEvenings() { return evenings }
        if says("jours off", "jours libres", "jours de repos"), !has("prochain") { return restDays() }
        // « Mes repos la semaine prochaine » parle de cette semaine-là, pas du prochain jour libre.
        if says("semaine prochaine"), words.contains("repos") || says("jours off", "jours libres", "jour libre", "jour off"), !has("combien", "demand", "poser", "droit") { return restDays() }
        if words.contains("dispo"), words.contains("semaine") && has("quel") || words.contains("quand") { return restDays() }
        guard says("jour de repos", "jour libre", "jour off", "repos", "jour de conge") || has("repose"), !has("combien") else { return nil }
        if says("dernier jour", "dernier repos", "depuis quand") {
            let days: Set<Date> = Set(facts.sessions.filter { $0.activity == .work }.map { calendar.startOfDay(for: $0.start) })
            guard let oldest = days.min() else { return nil }
            let free: Date? = (1..<60).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.first { $0 > oldest && !days.contains($0) }
            return free.map { reply("\(DonneesText.capitalized(day($0))).", "Aucune heure de taf notée ce jour-là.", "rest_alert") }
        }
        // « Repos mardi prochain » parle de ce mardi, pas du prochain jour libre.
        if words.first == "repos" || words.first == "off", let date = AskContext.nextDay(words, now: now, calendar: calendar) {
            let isBusy: Bool = facts.shifts.contains { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: date) }
            return isBusy ? reply("Tu bosses \(day(date)).", "Si t'es libéré, dis « je bosse pas \(DonneesText.weekdays[calendar.component(.weekday, from: date) - 1]) ».", "rest_alert") : reply("Rien de prévu \(day(date)), c'est repos.", nil, "rest_alert")
        }
        if has("prochain") || words.contains("quand") {
            guard let next = nextFreeDay else { return ask.free() }
            let left: Int = calendar.dateComponents([.day], from: today, to: next).day ?? 0
            return reply("\(DonneesText.capitalized(day(next))), \(left == 1 ? "demain" : "dans \(left) jours").", "D'après ton planning dans l'app.", "rest_alert")
        }
        return nil
    }

    /// « Quels soirs je suis libre la semaine prochaine ? » : rien après 19 h.
    private func freeEvenings() -> AskAnswer? {
        guard words.contains("libre") || words.contains("libres"), words.contains("soirs") || words.contains("soir") || has("soiree"), !words.contains("combien"), !words.contains(where: { DonneesText.weekdays.contains($0) }),
              words.contains("quel") || words.contains("quels") || words.contains("quelles") || words.contains("mes") || words.contains("quand") || words.contains("quoi") else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")
        guard period.interval.duration < 8 * 86_400, period.interval.end > now else { return nil }
        let first: Date = max(calendar.startOfDay(for: period.interval.start), today)
        if first > today, !facts.shifts.contains(where: { $0.activity == .work && $0.start >= first }) { return reply("Pas encore de planning \(period.label).", nil, "rest_alert") }
        var names: [String] = []
        var cursor: Date = first
        while cursor < period.interval.end {
            let next: Date = calendar.date(byAdding: .day, value: 1, to: cursor) ?? period.interval.end
            let evening: Date = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: cursor) ?? cursor
            if !facts.shifts.contains(where: { $0.start < next && $0.end > evening }) { names.append(DonneesText.weekdays[calendar.component(.weekday, from: cursor) - 1]) }
            cursor = next
        }
        if names.count == 7 { return reply("Tous tes soirs sont libres \(period.label).", "Rien après 19 h dans ton planning.", "rest_alert") }
        if names.isEmpty { return reply("Aucun soir libre \(period.label).", nil, "rest_alert") }
        return reply("\(DonneesText.plural(names.count, "soir libre", "soirs libres")) \(period.label) : \(names.joined(separator: ", ")).", "Rien après 19 h dans ton planning.", "rest_alert")
    }

    /// « Combien de jours de repos cette semaine ? » : les jours de la semaine sans taf ni cours.
    private func restDays() -> AskAnswer? {
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")
        guard period.interval.duration < 8 * 86_400 else { return nil }
        let worked: Set<Date> = Set(facts.sessions.filter { $0.activity != .personal }.map { calendar.startOfDay(for: $0.start) })
        var free: [Date] = []
        // « Je suis dispo quand cette semaine ? » : lundi passé n'intéresse plus personne.
        let first: Date = calendar.startOfDay(for: period.interval.start)
        var cursor: Date = words.contains("dispo") && period.interval.end > now ? max(first, today) : first
        while cursor < period.interval.end {
            if !worked.contains(cursor) && !isBusy(cursor) { free.append(cursor) }
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? period.interval.end
        }
        // Une semaine à venir sans rien de noté n'est pas sept jours libres : le planning manque.
        if first > today, !facts.shifts.contains(where: { $0.activity == .work && $0.start >= first }) { return reply("Pas encore de planning \(period.label).", nil, "rest_alert") }
        if free.isEmpty { return reply("Aucun jour libre \(period.label).", nil, "rest_alert") }
        let names: String = free.map { DonneesText.weekdays[calendar.component(.weekday, from: $0) - 1] }.joined(separator: ", ")
        return reply("\(DonneesText.plural(free.count, "jour libre", "jours libres")) \(period.label) : \(names).", "D'après tes heures et ton planning.", "rest_alert")
    }

    /// « Je peux sortir vendredi ? », « dispo samedi soir ? », « je peux aller au ciné ce soir ? »
    private func goingOut() -> AskAnswer? {
        guard !words.contains("combien"), !words.contains("heure"), !words.contains("quand") else { return nil }
        if words.contains("dispo") || has("disponible") { return ask.free() }
        let canGo: Bool = (words.contains("peux") || words.contains("peut") || says("j ai le temps", "moyen de")) &&
            ["sortir", "aller", "salle", "venir", "voir", "manger", "boire", "jouer", "chiller", "inviter", "dormir"].contains(where: { words.contains($0) })
            || (words.contains("peux") || says("j ai le temps")) && has("caler", "placer", "faire") && has("sport", "seance", "muscu", "foot", "piscine", "cine", "soiree", "course")
        guard canGo || says("je sors"), says("j ai le temps") || AskContext.nextDay(words, now: now, calendar: calendar) != nil || ask.weekend != nil else { return nil }
        return ask.free()
    }

    /// « Quel jour je bosse le plus ? » : une habitude. « J'ai le plus bossé » reste une date.
    private func usualDay() -> AskAnswer? {
        guard folded.contains("quel jour") && says("le plus") || says("jour prefere", "jour favori"), !words.contains("ai"), has("boss", "travail", "taf") else { return nil }
        let from: Date = calendar.date(byAdding: .day, value: -84, to: today) ?? today
        var minutes: [Int: Int] = [:]
        var days: [Int: Set<Date>] = [:]
        for s in facts.sessions where s.activity == .work && s.start >= from && s.start <= now {
            let index: Int = calendar.component(.weekday, from: s.start) - 1
            minutes[index, default: 0] += s.countedMinutes(base: facts.base, now: now, calendar: calendar)
            days[index, default: []].insert(calendar.startOfDay(for: s.start))
        }
        guard let best = minutes.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }), let seen = days[best.key]?.count, seen >= 2 else { return nil }
        return reply("Le \(DonneesText.weekdays[best.key]) : \(Formatting.duration(minutes: best.value / seen)) en moyenne.", "Sur tes trois derniers mois.", "heatmap")
    }
}
