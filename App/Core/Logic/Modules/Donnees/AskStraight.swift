import Foundation

/// Des questions courantes qui tombaient à côté : la fin du contrat, la pause d'aujourd'hui, le jour de paie, deux choses à la même heure. Pur.
struct AskStraight {
    let words: [String]
    let folded: String
    let facts: AppFacts
    var classes: [ClassSlot] = []
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, page: AppPage? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, page: page)
    }

    func answer() -> AskAnswer? {
        for one in [tillTheEnd, monthTotal, monthMissing, nextOnes, trueRate, pauseTime, takenHours, payDay, elsewhere, homeTonight, sameTime, wifi, edgeDay, moreHours, beforeDay, restBetween, readSlip, otherHours, contractOver, kilometres, sleepEnough, forgottenBreak] {
            if let found = one() { return found }
        }
        return nil
    }

    private func workMinutes(in span: DateInterval) -> (done: Int, ahead: Int) {
        let ahead: Int = facts.shifts.filter { $0.activity == .work && $0.end > now && $0.start >= span.start && $0.start < span.end }.reduce(0) { $0 + $1.minutesLeft(now) }
        return (facts.minutes(in: span, activity: .work, now: now, calendar: calendar), ahead)
    }

    /// « J'aurai fait combien d'heures fin janvier ? » : ce qui est fait, plus ce qui est prévu.
    private func monthTotal() -> AskAnswer? {
        guard says("j aurai fait", "je vais faire", "je ferai", "j aurai bosse"), words.contains("combien"), has("heure"), !has("gagn", "touch", "paye", "cours", "sup") else { return nil }
        let isMonth: Bool = says("fin du mois", "ce mois", "ce mois ci") || DonneesText.months.contains { words.contains(DonneesText.fold($0)) }
        guard isMonth, let named = AskRules.namedSpan(words.filter { $0 != "fin" }, now: now, calendar: calendar) ?? monthNow, named.interval.end > now else { return nil }
        let sum: (done: Int, ahead: Int) = workMinutes(in: named.interval)
        guard sum.done + sum.ahead > 0 else { return nil }
        return reply("\(Formatting.duration(minutes: sum.done + sum.ahead)) \(named.label).", "\(DonneesText.doneAndAhead(sum.done, sum.ahead)).")
    }

    private var monthNow: AskPeriod? {
        return calendar.dateInterval(of: .month, for: now).map { AskPeriod(interval: $0, label: "ce mois-ci") }
    }

    /// « Combien d'heures il me manque ce mois ? » : contre les heures du contrat sur un mois.
    private func monthMissing() -> AskAnswer? {
        guard says("il me manque", "me manque", "il me reste a faire"), words.contains("combien"), has("heure"), says("ce mois", "ce mois ci", "fin du mois"), !has("gagn", "paie", "fiche", "euro") else { return nil }
        guard let month = calendar.dateInterval(of: .month, for: now), let contract = facts.weekContract(on: now, calendar: calendar), contract.weeklyHours > 0, contract.start <= month.start else { return nil }
        let target: Int = Int((contract.weeklyHours * 60 * 52 / 12).rounded())
        let sum: (done: Int, ahead: Int) = workMinutes(in: month)
        let basis: String = "\(DonneesText.doneAndAhead(sum.done, sum.ahead)), sur \(Formatting.duration(minutes: target)) par mois."
        let left: Int = target - sum.done - sum.ahead
        return reply(left <= 0 ? "Rien, ton planning couvre ton contrat ce mois-ci." : "\(Formatting.duration(minutes: left)) pas encore au planning ce mois-ci.", basis, "contract_hours")
    }

    /// « Combien d'heures il me reste avant la fin du contrat ? » : pas celles de la semaine.
    private func tillTheEnd() -> AskAnswer? {
        guard says("fin du contrat", "fin de mon contrat", "fin du cdd", "fin de mon cdd", "fin de la mission", "fin de ma mission"), words.contains("combien"), has("rest", "avant", "encore"),
              has("heure", "jour", "semaine", "creneau", "shift", "service"), !has("prime", "conge", "gagn", "touch"),
              let contract = facts.job(on: now, calendar: calendar) else { return nil }
        guard let end = contract.end else { return has("jour") && has("contrat") ? nil : reply("Ton contrat n'a pas de fin notée.", nil, page: .employment) }
        let left: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: end)).day ?? 0
        if left < 0 { return nil }
        let day: String = DonneesText.day(end, calendar: calendar)
        let after: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)) ?? end
        let coming: [ShiftFact] = facts.only(contract, on: now, calendar: calendar).shifts.filter { $0.activity == .work && $0.start > now && $0.start < after }
        let time: String = left == 0 ? "C'est aujourd'hui" : left < 14 ? DonneesText.plural(left, "jour", "jours") : "\(left / 7) semaines"
        // « Combien d'heures » sans planning : celles du contrat.
        if coming.isEmpty, left > 6, has("heure"), contract.weeklyHours > 0 {
            let total: Int = Int((contract.weeklyHours * Double(left + 1) / 7).rounded())
            return reply("Environ \(Formatting.duration(minutes: total * 60)), jusqu'au \(day).", "Avec les \(Formatting.duration(minutes: Int((contract.weeklyHours * 60).rounded()))) de ton contrat.", page: .employment)
        }
        if coming.isEmpty || left == 0 { return reply("\(time)\(left == 0 ? "" : ", jusqu'au \(day)").", "Rien au planning d'ici là.", page: .employment) }
        return reply("\(time), et \(Formatting.duration(minutes: coming.reduce(0) { $0 + $1.minutes })) de taf notées.", "Jusqu'au \(day). \(DonneesText.plural(coming.count, "créneau", "créneaux")) au planning.", page: .employment)
    }

    /// « C'est quoi mes prochains créneaux ? », « mes 3 prochains shifts », « mes prochains jours de taf ».
    private func nextOnes() -> AskAnswer? {
        guard words.count <= 9, words.contains("prochains") || words.contains("prochaines"), !words.contains("combien"),
              has("shift", "creneau", "service", "garde", "vacation") || says("jours de taf", "jours de boulot", "jours de travail"), !has("cours", "gagn", "pay", "envoi", "partag", "supprim", "annul", "chang") else { return nil }
        let ahead: [ShiftFact] = ShiftChain.merged(facts.withoutLeaveShifts(calendar: calendar).shifts).filter { $0.activity == .work && $0.start > now }.sorted { $0.start < $1.start }
        if ahead.isEmpty { return reply("Aucun créneau à venir.", "D'après ton planning dans l'app.") }
        let wanted: Int = words.compactMap { Int($0) }.first(where: { (1...9).contains($0) }) ?? 5
        let lines: [String] = ahead.prefix(wanted).map { "\(DonneesText.capitalized(DonneesText.day($0.start, calendar: calendar))) : \(AskRules.span($0, calendar: calendar))" }
        return reply(lines.joined(separator: "\n"), ahead.count > wanted ? "Et \(ahead.count - wanted) après." : "D'après ton planning dans l'app.")
    }

    /// « Je gagne combien par heure en comptant les trajets ? »
    private func trueRate() -> AskAnswer? {
        guard has("trajet", "transport", "deplacement"), says("par heure", "de l heure", "l heure", "taux horaire", "vrai taux", "mon taux"), has("gagn", "touch", "taux", "rapport", "paye", "vaut") else { return nil }
        return reply("Trajets et frais comptés, ton vrai taux est là.", nil, "true_hourly_rate")
    }

    /// « Quand est-ce que je peux prendre ma pause ? » : la règle, avec le créneau du jour.
    private func pauseTime() -> AskAnswer? {
        guard words.contains("pause"), says("ma pause", "une pause", "la pause"), words.contains("quand") || says("quelle heure"), has("prend", "pris", "droit", "avoir", "faire") || words.count <= 7, !has("dernier", "hier", "fini") else { return nil }
        let limit: Date? = AskNight.ahead(facts, now: now, calendar: calendar).filter { $0.minutes >= 6 * 60 }
            .map { $0.start }.min().flatMap { calendar.date(byAdding: .hour, value: 6, to: $0) }
        return reply(limit.map { "Aujourd'hui, avant \(Formatting.clock($0, calendar: calendar))." } ?? "Ton taf choisit le moment, avant 6 h de suite.", "20 minutes au moins, dès 6 h de taf. Avant 18 ans, 30 minutes dès 4 h 30. À vérifier", "breaks")
    }

    /// « Ils m'ont enlevé une heure sur ma paie. »
    private func takenHours() -> AskAnswer? {
        // « Mon chef m'a mis des heures en moins ».
        if says("heures en moins", "heure en moins"), has("mis", "compt", "not", "pay") || has("paie", "salaire", "fiche"), !words.contains("combien"), !words.contains("je") {
            return reply("Compare avec les heures que t'as notées. Le message est prêt.", "T'as 3 ans pour réclamer. À vérifier", "work_messages", message: .pay)
        }
        guard says("m ont enleve", "m a enleve", "ont enleve", "m ont retire", "m a retire", "ont retire", "m ont sucre", "m a sucre", "m ont pas compte", "m a pas compte", "ont pas compte"),
              has("heure", "jour", "dimanche", "minute"), has("paie", "paye", "salaire", "fiche", "bulletin") else { return nil }
        return reply("Compare avec les heures que t'as notées. Le message est prêt.", "T'as 3 ans pour réclamer. À vérifier", "work_messages", message: .pay)
    }

    /// « C'est normal d'être payé le 10 ? »
    private func payDay() -> AskAnswer? {
        guard says("c est normal", "normal que", "normal d etre", "ont le droit", "a le droit", "pas le droit", "me paye le", "me payer le"), !has("retard", "moins", "ferie", "dimanche"),
              !DonneesText.matches("\\b(?:pay\\w*|salaire|virement) (?:\\w+ )?le \\d{1,2}\\b", in: folded).isEmpty else { return nil }
        return reply("\(words.contains("pas") ? "Si" : "Oui"), tant que c'est la même date chaque mois.", "La paie tombe une fois par mois, le jour est au choix du taf. À vérifier", "until_payday")
    }

    /// « Je peux bosser dans un autre magasin en même temps ? »
    private func elsewhere() -> AskAnswer? {
        guard says("un autre magasin", "une autre boite", "un autre endroit", "un autre resto", "une autre enseigne", "une autre entreprise", "chez un autre"), has("boss", "travail", "taf"),
              words.contains("peux") || words.contains("puis") || has("droit") else { return nil }
        return reply("Oui, mais 10 h par jour et 48 h par semaine en tout.", "Avant 18 ans : 8 h et 35 h. Regarde si ton contrat a une clause d'exclusivité. À vérifier", "age_rules")
    }

    /// « J'arrive à quelle heure chez moi ce soir ? »
    private func homeTonight() -> AskAnswer? {
        guard says("chez moi", "a la maison"), says("quelle heure"), has("arriv", "rentr"), !words.contains("demain"), !words.contains(where: { DonneesText.weekdays.contains($0) }) else { return nil }
        let today: [ShiftFact] = AskNight.ahead(facts, now: now, calendar: calendar)
        guard let last = today.max(by: { $0.end < $1.end }) else { return reply("Rien de prévu en taf d'ici ce soir.", nil, "going_home") }
        return reply("Tu finis à \(Formatting.clock(last.end, calendar: calendar)), puis le trajet.", nil, "going_home")
    }

    /// « J'ai cours et taf en même temps mardi ? » : les deux créneaux, à la même heure ou pas.
    private func sameTime() -> AskAnswer? {
        guard says("en meme temps", "a la meme heure", "se chevauchent", "ca se chevauche"), words.contains("cours"), has("taf", "travail", "boulot", "boss", "job"),
              let day = AskContext.nextDay(words, now: now, calendar: calendar) else { return nil }
        let name: String = DonneesText.nearDay(day, now: now, calendar: calendar)
        func isThatDay(_ date: Date) -> Bool { return calendar.isDate(date, inSameDayAs: day) }
        let work: [DateInterval] = facts.shifts.filter { $0.activity == .work && isThatDay($0.start) }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        let lessons: [DateInterval] = facts.shifts.filter { $0.activity == .education && isThatDay($0.start) }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
            + classes.filter { isThatDay($0.start) }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        if work.isEmpty { return reply("Pas de taf noté \(name).", "D'après ton planning dans l'app.") }
        if lessons.isEmpty { return reply("Pas de cours noté \(name).", "D'après ton emploi du temps.") }
        for one in work {
            guard let clash = lessons.compactMap({ one.intersection(with: $0) }).first(where: { $0.duration > 0 }) else { continue }
            return reply("Oui, \(name) de \(Formatting.clock(clash.start, calendar: calendar)) à \(Formatting.clock(clash.end, calendar: calendar)).", "Tes cours passent avant : le message est prêt.", "work_messages", message: .schedule)
        }
        return reply("Non, rien ne se chevauche \(name).", "D'après ton planning et ton emploi du temps.")
    }

    /// « Combien de jours de taf avant Noël ? », « combien d'heures avant le 25 ? » : ce qui est prévu d'ici là.
    private func beforeDay() -> AskAnswer? {
        guard words.contains("combien"), words.contains("avant"), has("jour", "heure", "service", "creneau", "shift"), has("taf", "boss", "travail", "boulot", "service", "creneau", "shift"), !has("contrat", "conge", "vacance", "prevenir", "delai"),
              let index = words.firstIndex(of: "avant"), let day = AskContext.namedDay(Array(words[(index + 1)...]), now: now, calendar: calendar, future: true), day > now else { return nil }
        let work: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now }
        let ahead: [ShiftFact] = work.filter { $0.start < day }
        let limit: String = "avant le \(DonneesText.day(day, calendar: calendar))"
        // Un planning s'arrête souvent bien avant : le dire, sinon le compte paraît faux.
        let basis: String = work.map { $0.start }.max().map { $0 < day ? "Ton planning s'arrête le \(DonneesText.day($0, calendar: calendar))." : "D'après ton planning dans l'app." } ?? "Aucun planning noté."
        if ahead.isEmpty { return reply("Aucun jour de taf prévu \(limit).", basis) }
        let days: Int = Set(ahead.map { calendar.startOfDay(for: $0.start) }).count
        return reply("\(DonneesText.plural(days, "jour", "jours")) de taf \(limit), \(Formatting.duration(minutes: ahead.reduce(0) { $0 + $1.minutesLeft(now) })).", basis)
    }

    /// « Je peux bosser plus cette semaine ? » : où t'en es, face au maximum d'une semaine.
    private func moreHours() -> AskAnswer? {
        guard words.contains("peux") || words.contains("puis"), words.contains("plus"), has("boss", "travail", "heure"), !has("gagn", "paye", "chef", "patron", "contrat", "pas", "combien", "suppl", "complem", "refus", "non"),
              let week = Optional(AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")),
              week.interval.duration > 6 * 86_400, week.interval.duration < 8 * 86_400, week.interval.end > now else { return nil }
        let sum: (done: Int, ahead: Int) = workMinutes(in: week.interval)
        let total: Int = sum.done + sum.ahead
        // À temps partiel, c'est le contrat qui limite, bien avant les 48 h.
        if let contract = facts.weekContract(on: max(now, week.interval.start), calendar: calendar), contract.weeklyHours > 0, contract.weeklyHours < 35 {
            let signed: Int = Int((contract.weeklyHours * 60).rounded())
            var answer: AskAnswer = reply("\(total == 0 ? "Rien de prévu" : "T'es à \(Formatting.duration(minutes: total))") \(week.label), sur \(Formatting.duration(minutes: signed)) de contrat.",
                                          "À temps partiel : un dixième en plus, jusqu'à un tiers si un accord le dit. À vérifier", "age_rules")
            answer.source = ContratSource(title: "service-public F32428", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F32428")
            return answer
        }
        let detail: String = "Avant 18 ans, 35 h par semaine au plus. À vérifier"
        if total >= 48 * 60 { return reply("Non : t'es à \(Formatting.duration(minutes: total)) \(week.label), le maximum est 48 h.", detail, "age_rules") }
        if total == 0 { return reply("Oui, t'as rien \(week.label). 48 h au plus.", detail, "age_rules") }
        return reply("\(total < 35 * 60 ? "Oui : t'es" : "T'es") à \(Formatting.duration(minutes: total)) \(week.label), 48 h au plus.", detail, "age_rules")
    }

    /// « Je finis tard quel jour ? », « je commence tôt quand ? », « je finis tard cette semaine ? » : parmi les jours prévus.
    private func edgeDay() -> AskAnswer? {
        let isLate: Bool = has("fini", "termin", "ferm") && words.contains("tard")
        let isEarly: Bool = has("commenc", "embauch") && words.contains("tot")
        let period: AskPeriod? = words.contains("semaine") || words.contains("mois") || words.contains("week") ? AskRules.period(words, now: now, calendar: calendar) : nil
        guard isLate != isEarly, period != nil || words.contains("quand") || says("quel jour", "quels jours"), !has("plus", "combien", "contrat") else { return nil }
        if let end = period?.interval.end, end <= now { return nil }
        let ahead: [ShiftFact] = ShiftChain.merged(facts.shifts).filter { (one: ShiftFact) -> Bool in
            one.activity == .work && one.start > now && period.map { one.start >= $0.interval.start && one.start < $0.interval.end } ?? true
        }
        func minutes(_ date: Date) -> Int { return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }
        // Fini à 2 h du matin : plus tard que 23 h.
        func end(_ shift: ShiftFact) -> Int { return minutes(shift.end) + (calendar.isDate(shift.end, inSameDayAs: shift.start) ? 0 : 1440) }
        guard let found = isLate ? ahead.max(by: { end($0) < end($1) }) : ahead.min(by: { minutes($0.start) < minutes($1.start) }) else {
            return reply(period.map { "Plus rien de prévu en taf \($0.label)." } ?? "Aucun créneau à venir.", "D'après ton planning dans l'app.")
        }
        let day: String = DonneesText.capitalized(DonneesText.day(found.start, calendar: calendar))
        return reply(isLate ? "\(day) : tu finis à \(Formatting.clock(found.end, calendar: calendar))." : "\(day) : tu commences à \(Formatting.clock(found.start, calendar: calendar)).",
                     "Le plus \(isLate ? "tard" : "tôt") \(period?.label ?? "de ton planning").")
    }

    /// « Combien d'heures entre samedi et dimanche ? » : le repos entre les deux services.
    private func restBetween() -> AskAnswer? {
        let days: [String] = words.filter { DonneesText.weekdays.contains($0) }
        guard words.contains("entre"), days.count == 2, days[0] != days[1], words.contains("combien"), !has("boss", "taf", "gagn", "travail"),
              let first = DonneesText.weekdayDate([days[0]], now: now, calendar: calendar, future: true),
              let second = (1...6).compactMap({ calendar.date(byAdding: .day, value: $0, to: first) }).first(where: { DonneesText.weekdays[calendar.component(.weekday, from: $0) - 1] == days[1] }) else { return nil }
        let work: [ShiftFact] = facts.shifts.filter { $0.activity == .work }
        // Un des deux jours sans taf : le dire, pas compter les heures d'un seul.
        for day in [first, second] where !work.contains(where: { calendar.isDate($0.start, inSameDayAs: day) }) {
            return reply("Rien de prévu en taf \(DonneesText.day(day, calendar: calendar)).", "D'après ton planning dans l'app.", "rest_alert")
        }
        guard let end = work.filter({ calendar.isDate($0.start, inSameDayAs: first) }).map({ $0.end }).max(),
              let start = work.filter({ calendar.isDate($0.start, inSameDayAs: second) }).map({ $0.start }).min(), start > end else { return nil }
        let rest: Int = Int(start.timeIntervalSince(end) / 60)
        return reply("\(Formatting.duration(minutes: rest)) de repos, de \(Formatting.clock(end, calendar: calendar)) à \(Formatting.clock(start, calendar: calendar)).",
                     rest < 11 * 60 ? "Il faut 11 h entre deux jours, 12 h avant 18 ans. À vérifier" : "D'après ton planning dans l'app.", "rest_alert")
    }

    /// « Comment je lis ma fiche de paie ? »
    private func readSlip() -> AskAnswer? {
        guard says("fiche de paie", "fiche de paye", "bulletin de paie", "bulletin de salaire"), has("lire", "lis", "compren", "expliqu"), !words.contains("pourquoi") else { return nil }
        return reply("Compare-la à tes heures, ligne par ligne.", nil, "payslip_check")
    }

    /// « Je veux changer d'horaires » : ça se demande.
    private func otherHours() -> AskAnswer? {
        guard says("changer d horaires", "changer d horaire", "changer mes horaires", "d autres horaires", "changer mes heures"), words.contains("veux") || words.contains("voudrais") || words.contains("aimerais") || says("comment je", "comment", "je peux") else { return nil }
        return reply("Demande par écrit, avec tes jours libres.", nil, "availability_planner")
    }

    /// « J'ai fini mon contrat, je fais quoi ? »
    private func contractOver() -> AskAnswer? {
        guard says("fini mon contrat", "contrat est fini", "contrat est termine", "cdd est fini", "fini mon cdd", "termine mon contrat"), says("quoi", "comment", "et apres", "et maintenant") else { return nil }
        return AskAnswer(text: "Récupère tes trois papiers : certificat de travail, attestation France Travail, solde de tout compte.", basis: "Vérifie aussi tes congés pas pris. À vérifier",
                         understood: true, moduleID: "leaving_job", source: ContratSource(title: "service-public F2867", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F2867"))
    }

    /// « Combien de km je fais par semaine ? »
    private func kilometres() -> AskAnswer? {
        guard words.contains("km") || has("kilometre"), words.contains("combien"), !folded.contains(where: { $0.isNumber }), !has("rembours", "indemni", "bareme") else { return nil }
        return reply("Ta distance et son prix sont dans ton trajet.", nil, "travel_cost")
    }

    /// « Est-ce que je dors assez ? »
    private func sleepEnough() -> AskAnswer? {
        guard says("dors assez", "dors pas assez", "dormir assez", "assez de sommeil", "manque de sommeil") else { return nil }
        return reply("Je regarde quand tes nuits sont trop courtes.", nil, "short_night")
    }

    /// « J'ai oublié ma pause » : oublié de la noter, pas de la prendre.
    private func forgottenBreak() -> AskAnswer? {
        guard says("oublie ma pause", "oublie de noter ma pause", "pas note ma pause", "oublie la pause"), !folded.contains(where: { $0.isNumber }) else { return nil }
        return reply("Dis-moi sa durée.", "« J'ai pris 20 min de pause »", "breaks")
    }

    private func wifi() -> AskAnswer? {
        guard words.contains("wifi"), !words.contains("code"), !words.contains("passe"), !words.contains(where: { $0.count >= 4 && $0.contains(where: { $0.isNumber }) }), words.contains("quoi") || has("quel", "code", "mot") else { return nil }
        return reply("Note-le une fois, « wifi du taf : azerty12 ».", nil, "place_memos")
    }
}
