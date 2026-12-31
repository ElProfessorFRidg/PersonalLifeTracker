import Foundation

/// Les questions de chiffres : plus que le mois dernier, ma plus grosse semaine, 3 h ça fait combien, depuis quand. Pur.
struct AskNumbers {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    /// Part du brut gardée en net, en pour cent.
    let netRatio: Double?
    let money: (Double) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", page: AppPage? = nil, bars: [AskBar] = []) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, page: page, bars: bars)
    }
    private func hours(_ minutes: Int) -> String { return Formatting.duration(minutes: minutes) }
    private func capital(_ date: Date) -> String { return DonneesText.capitalized(DonneesText.day(date, calendar: calendar)) }
    private var worked: [SessionFact] { return facts.sessions.filter { $0.activity == .work && $0.start <= now } }
    private func minutes(_ s: SessionFact) -> Int { return s.countedMinutes(base: facts.base, now: now, calendar: calendar) }
    private var rate: Double? { return facts.contract(on: now, calendar: calendar).flatMap { facts.hourlyGross(on: now, contract: $0) } }
    private func pay(_ gross: Double) -> String {
        guard let ratio = netRatio else { return "\(money(gross)) brut" }
        return "\(money(gross * ratio / 100)) net (\(money(gross)) brut)"
    }

    func answer() -> AskAnswer? {
        for one in [tillTheEnd, everyWeek, rights, afterBill, lastDay, ifHours, ifIWork, worth, usual, compare, seniority, record, lateNights, perWeek, usualHours, everything, holiday, rich] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Combien je vais gagner jusqu'à la fin de mon contrat ? » : le planning, ou les heures du contrat quand elles sont plus longues.
    private func tillTheEnd() -> AskAnswer? {
        guard says("fin du contrat", "fin de mon contrat", "fin du cdd", "fin de mon cdd", "fin de la mission", "fin de ma mission"), has("gagn", "touch", "rapport"),
              says("jusqu a la", "d ici la", "avant la", "d ici a la"), !has("prime", "conge"),
              let one = facts.job(on: now, calendar: calendar), let end = one.end, let rate = facts.hourlyGross(on: now, contract: one), one.weeklyHours > 0 else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let after: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)) ?? end
        let days: Int = calendar.dateComponents([.day], from: today, to: after).day ?? 0
        if days <= 1 { return nil }
        let planned: Int = facts.only(one, on: now, calendar: calendar).shifts.filter { $0.activity == .work && $0.start > now && $0.start < after }.reduce(0) { $0 + $1.minutes }
        let total: Double = max(Double(planned) / 60, one.weeklyHours * Double(days) / 7)
        let extra: String = one.kind == .cdd || one.kind == .interim ? "Prime de fin et congés pas pris en plus." : "Congés pas pris en plus."
        return reply("Environ \(pay(total * rate)) d'ici le \(DonneesText.day(end, calendar: calendar)).",
                     "\(hours(Int(total.rounded()) * 60)) de taf. \(extra) Estimation, sans majoration", "leaving_job")
    }

    // MARK: Ce que l'app sait dire en une ligne

    private func rights() -> AskAnswer? {
        if words.contains("smic"), words.contains("net"), let ratio = netRatio, let gross = SmicReference.hourlyGross(on: now, calendar: calendar) {
            let amount: Double = NSDecimalNumber(decimal: gross).doubleValue
            return reply("Le SMIC : environ \(money(amount * ratio / 100)) net de l'heure.", "\(money(amount)) brut. Estimation, à vérifier", "pay")
        }
        if words.contains("964") || words.contains("964h") || (has("etudiant", "etudiante") && has("heure") && has("peux", "droit", "limite", "max", "etranger", "etrangere", "titre", "sejour")) {
            return reply("Pas de limite spéciale, sauf si t'as un titre de séjour étudiant : 964 h par an.", "À vérifier", "age_rules")
        }
        if has("precarite") || says("prime de fin de cdd", "prime de fin de contrat", "prime fin de cdd", "prime de cdd") {
            guard let one = facts.contract(on: now, calendar: calendar) else { return reply("10 % de ta paie, à la fin d'un CDD.", "Pas pour un job de vacances. À vérifier", "leaving_job") }
            return one.kind == .cdd || one.kind == .interim
                ? reply("10 % de tout ce que t'as gagné, à la fin du contrat.", "Pas pour un job de vacances, ni si tu refuses un CDI. À vérifier", "leaving_job")
                : reply("Pas de prime de fin : elle va avec un CDD ou l'intérim.", one.kind == .cdi ? "Le tien est noté en CDI. À vérifier" : "À vérifier", "leaving_job")
        }
        if words.contains("apl") || words.contains("bourse") || says("aide au logement", "aides au logement") { return reply("Ça dépend de tes revenus : la simulation officielle est sur \(!words.contains("bourse") ? "caf.fr" : "messervices.etudiant.gouv.fr").", nil) }
        if has("dispo", "disponibilite"), has("envoy", "envoi", "donner", "transmet") || says("mes dispos", "mes disponibilites"), !words.contains("combien") { return reply("Tes créneaux libres sont prêts à envoyer.", nil, "availability_planner") }
        let isBreak: Bool = [["vacances", "de", "fevrier"], ["vacances", "de", "paques"], ["vacances", "de", "printemps"], ["vacances", "d", "hiver"], ["vacances", "de", "noel"], ["vacances", "de", "toussaint"], ["vacances", "de", "la", "toussaint"]].contains(words)
        if isBreak || says("vacances scolaires", "les vacances de noel", "les vacances de fevrier", "les vacances de paques", "les vacances de la toussaint", "les grandes vacances") {
            return reply("Les dates de ta zone sont dans le calendrier scolaire.", nil, "school_calendar")
        }
        if says("la nuit", "heures de nuit", "heure de nuit", "travail de nuit", "heures du dimanche", "le dimanche", "les dimanches", "les feries", "un ferie", "le jour ferie"), has("paye", "gagn", "touch", "major"), !words.contains("ai"), !words.contains("mois"), !words.contains("semaine") {
            return reply("Souvent plus, selon ta convention. Tes majorations se règlent dans Paie.", "À vérifier", "pay")
        }
        if says("l heure", "de l heure"), has("augment", "maintenant", "desormais", "passe"), folded.contains(where: { $0.isNumber }) { return reply("Ton nouveau taux se note dans Paie.", nil, "pay") }
        if words.contains("prime") || words.contains("primes"), folded.contains(where: { $0.isNumber }), !words.contains("combien") { return reply("Tes primes se notent dans Paie.", nil, "pay") }
        if says("augmentation"), !has("demand"), has("j", "ai", "eu", "obtenu") { return reply("Ton nouveau taux se note dans Paie.", nil, "pay") }
        if says("quoi de neuf") { return reply("Les nouveautés sont dans les Réglages.", nil, page: .settings) }
        if says("fini mes heures") || says("j ai fait mes heures", "assez d heures"), !words.contains("dernier"), !words.contains("derniere"), !has("chomage", "secu", "conge", "are") { return AskContext(words: words, folded: folded, facts: facts, now: now, calendar: calendar).contractLeft() }
        return nil
    }

    /// « Il me reste combien après mon loyer de 400 ? » : le mois, fait et prévu, moins ce qui part.
    private func afterBill() -> AskAnswer? {
        guard words.contains("combien"), has("rest"), has("apres", "loyer"), rate != nil,
              let bill = words.compactMap({ Double($0) }).filter({ $0 >= 10 && $0 < 100_000 }).max() else { return nil }
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let ahead: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start > now && $0.start < month.end }
        let gross: Double = (facts.grossEstimate(in: month, now: now, calendar: calendar) ?? 0) + (facts.gross(of: ahead, now: now, calendar: calendar) ?? 0)
        let earned: Double = netRatio.map { gross * $0 / 100 } ?? gross
        if earned <= 0 { return nil }
        let left: Double = earned - bill
        let kind: String = netRatio == nil ? "brut" : "net"
        return reply(left >= 0 ? "Environ \(money(left)), sur \(money(earned)) \(kind) ce mois-ci." : "Il manque environ \(money(-left)) : ton mois fait \(money(earned)) \(kind).",
                     "Estimation, avec ton planning du mois.", "month_forecast")
    }

    /// « C'est quand mon dernier jour de taf ? » : la fin du contrat, pas le prochain créneau.
    private func lastDay() -> AskAnswer? {
        guard says("dernier jour"), has("taf", "travail", "boulot", "job", "contrat", "boss"), !words.contains("mois"), !words.contains("semaine"), let contract = facts.job(on: now, calendar: calendar) else { return nil }
        guard let end = contract.end else { return reply("Ton contrat n'a pas de fin notée.", nil, page: .employment) }
        let left: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: end)).day ?? 0
        return reply("\(capital(end))\(left > 0 ? ", dans \(DonneesText.plural(left, "jour", "jours"))" : "").", "La fin de ton contrat.", page: .employment)
    }

    /// « Combien si je bosse dimanche de 9h à 13h ? » : les heures dites, à ton taux.
    private func ifHours() -> AskAnswer? {
        guard words.contains("combien"), !words.contains("ai"), has("gagn", "touch", "paye", "rapport", "fait", "boss", "travail"), let rate = rate,
              let found = DonneesText.matches(" (\\d{1,2}) ?h(?: ?(\\d{2}))? (?:a |jusqu a )?(\\d{1,2}) ?h(?: ?(\\d{2}))? ", in: " " + folded + " ").first, found.count > 4,
              let from = Int(found[1]), let to = Int(found[3]), from < 24, to <= 24 else { return nil }
        let start: Int = from * 60 + (Int(found[2]) ?? 0)
        let end: Int = to * 60 + (Int(found[4]) ?? 0)
        let length: Int = end > start ? end - start : end + 24 * 60 - start
        guard length > 0, length <= 14 * 60 else { return nil }
        // Un jour nommé : ses vraies majorations.
        if facts.payRules != .none, let day = AskContext.nextDay(words, now: now, calendar: calendar), let from = calendar.date(byAdding: .minute, value: start, to: day),
           let gross = facts.gross(of: [ShiftFact(start: from, end: from.addingTimeInterval(Double(length) * 60))], now: now, calendar: calendar) {
            return reply("Environ \(pay(gross)), pour \(hours(length)).", facts.dayNote(day, calendar: calendar), "simulator")
        }
        let isSpecial: Bool = words.contains("dimanche") || has("ferie") || end < start
        return reply("Environ \(pay(rate * Double(length) / 60)), pour \(hours(length)).", isSpecial ? "Sans ta majoration, qui s'ajoute." : "Sans majoration ni prime.", "simulator")
    }

    /// « Si je bosse tous les samedis, je gagne combien ? » : par mois, avec ta journée de ce jour-là.
    private func everyWeek() -> AskAnswer? {
        guard words.contains("si"), words.contains("combien"), says("tous les", "chaque"), has("boss", "travail", "taf"), let rate = rate, !folded.contains(where: { $0.isNumber }),
              let index = DonneesText.weekdays.firstIndex(where: { words.contains($0) || words.contains($0 + "s") }) else { return nil }
        let ends: [SessionFact] = worked.filter { $0.end != nil }
        let same: [Int] = ends.filter { calendar.component(.weekday, from: $0.start) == index + 1 }.suffix(10).map { minutes($0) }.sorted()
        let past: [Int] = same.isEmpty ? ends.suffix(20).map { minutes($0) }.sorted() : same
        guard !past.isEmpty, past[past.count / 2] > 0 else { return nil }
        let length: Int = past[past.count / 2]
        let one: (gross: Double, note: String) = typical(index, length: length, rate: rate)
        return reply("Environ \(pay(one.gross * 52 / 12)) par mois, à \(hours(length)) chaque \(DonneesText.weekdays[index]).", one.note, "simulator")
    }

    /// Une journée type de ce nom, avec ses majorations.
    private func typical(_ index: Int, length: Int, rate: Double) -> (gross: Double, note: String) {
        let day: Date = AppFacts.plainDay(index, after: now, calendar: calendar)
        let same: [SessionFact] = worked.filter { calendar.component(.weekday, from: $0.start) == index + 1 }
        let shift: ShiftFact = facts.imagined(on: day, minutes: length, like: same.isEmpty ? worked.suffix(20) : same.suffix(10), calendar: calendar)
        return (facts.gross(of: [shift], isAlone: true, now: now, calendar: calendar) ?? rate * Double(length) / 60, facts.dayNote(day, calendar: calendar))
    }

    /// « Combien je vais toucher si je bosse samedi ? » : tes heures prévues ce jour-là, sinon une journée habituelle.
    private func ifIWork() -> AskAnswer? {
        guard words.contains("si"), words.contains("combien"), has("gagn", "touch", "paye", "rapport"), has("boss", "travail", "taf", "viens", "vais"), let rate = rate, !folded.contains(where: { $0.isNumber }),
              let day = AskContext.nextDay(words, now: now, calendar: calendar) else { return nil }
        let slots: [ShiftFact] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }
        let planned: Int = slots.reduce(0) { $0 + $1.minutes }
        let past: [Int] = worked.filter { $0.end != nil }.suffix(20).map { minutes($0) }.sorted()
        let length: Int = planned > 0 ? planned : (past.isEmpty ? 0 : past[past.count / 2])
        guard length > 0 else { return nil }
        let shifts: [ShiftFact] = planned > 0 ? slots : [facts.imagined(on: day, minutes: length, like: worked.suffix(20), calendar: calendar)]
        let gross: Double = facts.gross(of: shifts, now: now, calendar: calendar) ?? rate * Double(length) / 60
        return reply("Environ \(pay(gross)) \(DonneesText.day(day, calendar: calendar)), pour \(hours(length)).",
                     facts.payRules == .none ? (planned > 0 ? "D'après ton planning, sans majoration." : "Ta journée habituelle, sans majoration.") : facts.dayNote(day, calendar: calendar), "simulator")
    }

    /// « Combien je gagne en 3h ? », « 8h de taf ça fait combien ? »
    private func worth() -> AskAnswer? {
        guard words.contains("combien"), has("gagn", "touch", "rapport", "fait", "vaut", "paye"), !words.contains("ai"), !says("de plus", "en plus"), !has("sup"),
              AskRules.period(words, now: now, calendar: calendar) == nil,
              let found = DonneesText.matches(" (\\d{1,3}) ?(?:h|heures?)(?: ?(\\d{2}))? ", in: " " + folded + " ").first, let whole = Int(found[1]), whole > 0, found.count > 2 else { return nil }
        // « Si je finis à 18h je gagne combien » : une heure de la journée, pas une durée.
        if says("a \(found[1])h", "a \(found[1]) h", "a \(found[1]) heures") { return nil }
        guard let rate = rate else { return nil }
        let length: Int = whole * 60 + (Int(found[2]) ?? 0)
        return reply("\(hours(length)), environ \(pay(rate * Double(length) / 60)).", "Sans majoration ni prime.", "simulator")
    }

    /// « Je bosse plus que d'habitude ? » : cette semaine, prévu compris, face à tes semaines finies.
    private func usual() -> AskAnswer? {
        guard says("plus que d habitude", "moins que d habitude", "plus que la normale", "moins que la normale"), has("boss", "travail", "taf", "heure"), !words.contains("pourquoi") else { return nil }
        func total(_ week: DateInterval) -> Int { return worked.filter { $0.start >= week.start && $0.start < week.end }.reduce(0) { $0 + minutes($1) } }
        let weeks: [Int] = (1...8).map { total(FactPeriods.week(now, calendar: calendar, offset: -$0)) }.filter { $0 > 0 }
        if weeks.isEmpty { return reply("Il me faut au moins une semaine complète.", nil, "regularity") }
        let this: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 0)
        let ahead: Int = facts.shifts.filter { $0.activity == .work && $0.start > now && $0.start < this.end }.reduce(0) { $0 + $1.minutes }
        let mine: Int = total(this) + ahead
        let mean: Int = weeks.reduce(0, +) / weeks.count
        let word: String = abs(mine - mean) < 30 ? "Pareil" : (mine > mean ? "Plus" : "Moins")
        return reply("\(word) : \(hours(mine)) cette semaine, \(hours(mean)) d'habitude.", ahead > 0 ? "Avec ce qui est prévu. Moyenne sur \(weeks.count) semaines." : "Moyenne sur \(weeks.count) semaines.", "regularity")
    }

    /// Les deux périodes au même point : le 12 du mois se compare au 12 du mois d'avant.
    private func compare() -> AskAnswer? {
        guard has("compar") || (words.contains("plus") || words.contains("moins")) && words.contains("que"), has("mois", "semaine", "annee") else { return nil }
        let isWeek: Bool = has("semaine")
        let isYear: Bool = !isWeek && has("annee")
        func period(_ offset: Int) -> DateInterval {
            if isWeek { return FactPeriods.week(now, calendar: calendar, offset: offset) }
            return isYear ? FactPeriods.year(now, calendar: calendar, offset: offset) : FactPeriods.month(now, calendar: calendar, offset: offset)
        }
        let this: DateInterval = DateInterval(start: period(0).start, end: now)
        let before: DateInterval = period(-1)
        let then: DateInterval = DateInterval(start: before.start, end: min(before.end, before.start.addingTimeInterval(this.duration)))
        func done(_ p: DateInterval) -> Int { return worked.filter { $0.start >= p.start && $0.start < p.end }.reduce(0) { $0 + minutes($1) } }
        let a: Int = done(this)
        let b: Int = done(then)
        let last: String = isWeek ? "la semaine dernière" : (isYear ? "l'année dernière" : "le mois dernier")
        let name: String = isWeek ? "cette semaine" : (isYear ? "cette année" : "ce mois-ci")
        func pair(_ one: Double, _ two: Double, _ text: (Double) -> String) -> [AskBar] {
            return [AskBar(label: name, spoken: name, value: one, text: text(one), isMain: true), AskBar(label: last, spoken: last, value: two, text: text(two))]
        }
        if a == 0 && b == 0 { return reply("Rien de noté sur les deux.", nil, "self_compare") }
        let word: String = a == b ? "Pareil" : (a > b ? "Plus" : "Moins")
        if has("gagn", "touch", "salaire", "argent"), let one = facts.grossEstimate(in: this, now: now, calendar: calendar), let two = facts.grossEstimate(in: then, now: now, calendar: calendar) {
            return reply("\(one > two ? "Plus" : (one < two ? "Moins" : "Pareil")) : \(pay(one)), contre \(pay(two)) \(last) au même moment.", "\(DonneesText.capitalized(facts.payNote)).", "self_compare",
                         bars: pair(one, two, { (value: Double) -> String in money(netRatio.map { value * $0 / 100 } ?? value) }))
        }
        return reply("\(word) : \(a == 0 ? "rien" : hours(a)), contre \(b == 0 ? "rien" : hours(b)) \(last) au même moment.", "Tes heures notées.", "self_compare", bars: pair(Double(a), Double(b), { hours(Int($0)) }))
    }

    /// « Ça fait combien de temps que je bosse là ? », « mon premier jour ? »
    private func seniority() -> AskAnswer? {
        let isStart: Bool = ["j ai commence quand", "quand j ai commence", "quand est ce que j ai commence", "j ai commence a bosser quand", "j ai commence ce taf quand", "quand j ai commence ce taf", "quand j ai commence ici", "j ai commence quand ici", "j ai commence quand ce taf", "quand est ce que j ai commence ce taf", "quand est ce que j ai commence ici", "quand j ai commence a bosser", "quand j ai commence a bosser ici", "quand j ai commence mon taf"].contains(folded) || folded.hasPrefix("j ai commence quand chez") || folded.hasPrefix("quand j ai commence chez") || folded.hasPrefix("je bosse depuis quand")
        guard isStart || says("premier jour", "combien de temps que", "depuis combien de temps", "depuis quand") || has("anciennete"), isStart || has("boss", "travail", "taf", "jour", "anciennete", "job", "la") else { return nil }
        guard let start = facts.job(on: now, calendar: calendar)?.start ?? worked.map({ $0.start }).min() else { return nil }
        // « Mon premier jour de taf en 2027 » : celui de l'année demandée, fait ou prévu.
        if says("premier jour"), let span = AskRules.namedSpan(words, now: now, calendar: calendar) {
            let days: [Date] = worked.map { $0.start } + facts.shifts.filter { $0.activity == .work && $0.start > now }.map { $0.start }
            guard let first = days.filter({ $0 >= span.interval.start && $0 < span.interval.end }).min() else { return reply("Aucun jour de taf \(span.label).", "D'après tes heures et ton planning.") }
            return reply("\(DonneesText.capitalized(DonneesText.day(first, calendar: calendar))), à \(Formatting.clock(first, calendar: calendar)).", "Ton premier jour de taf \(span.label).", first > now ? "" : "day_replay")
        }
        let gap: DateComponents = calendar.dateComponents([.year, .month, .day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now))
        let parts: [String] = [(gap.year ?? 0) > 0 ? DonneesText.plural(gap.year ?? 0, "an", "ans") : nil, (gap.month ?? 0) > 0 ? "\(gap.month ?? 0) mois" : nil].compactMap { $0 }
        let age: String = parts.isEmpty ? DonneesText.plural(gap.day ?? 0, "jour", "jours") : parts.joined(separator: " et ")
        if isStart || says("premier jour") { return reply("\(capital(start)), il y a \(age).", nil, "employment") }
        return reply("\(DonneesText.capitalized(age)), depuis le \(DonneesText.day(start, calendar: calendar)).", nil, "employment")
    }

    // MARK: Les records

    private func record() -> AskAnswer? {
        let isRecord: Bool = has("record") || ((words.contains("plus") || has("pire", "meilleur")) && has("grosse", "gros", "long", "chargee", "pire", "meilleur"))
            || says("quel mois", "quelle semaine") && words.contains("plus") && has("boss", "travail", "taf") && !has("gagn", "dimanche", "nuit")
        // « Le mois où j'ai le moins bossé » : le mois en cours n'est pas fini, il ne compte pas.
        let isLeast: Bool = says("le moins") && words.contains("mois") && words.contains("ai") && has("boss", "travail", "taf")
        guard isRecord || isLeast, !has("affile", "suite", "conge", "vacance", "pose", "repos", "pont", "date", "moment") else { return nil }
        // « Mon meilleur mois de 2026 » : seulement cette année-là.
        let span: AskPeriod? = AskRules.namedSpan(words, now: now, calendar: calendar)
        let list: [SessionFact] = worked.filter { (s: SessionFact) -> Bool in span.map { s.start >= $0.interval.start && s.start < $0.interval.end } ?? true }
        if list.isEmpty { return span.map { reply("J'ai aucune heure de taf notée \($0.label).") } }
        let isDay: Bool = has("journee", "jour", "shift", "service")
        let isMonth: Bool = words.contains("mois")
        var totals: [Date: Int] = [:]
        for s in list {
            let key: Date = isDay ? calendar.startOfDay(for: s.start) : (isMonth ? FactPeriods.month(s.start, calendar: calendar).start : FactPeriods.week(s.start, calendar: calendar).start)
            totals[key, default: 0] += minutes(s)
        }
        let ranked: [(key: Date, value: Int)] = totals.sorted { ($0.value, $0.key) > ($1.value, $1.key) }
        if isLeast {
            let done: [(key: Date, value: Int)] = ranked.filter { (one: (key: Date, value: Int)) -> Bool in
                // Le premier mois noté, pris en route, n'est pas entier non plus.
                guard one.key < FactPeriods.month(now, calendar: calendar).start, let first = worked.map({ $0.start }).min() else { return false }
                return first < one.key || calendar.component(.day, from: first) <= 7 || !calendar.isDate(first, equalTo: one.key, toGranularity: .month)
            }
            guard done.count > 1, let least = done.last else { return reply("Il me faut au moins deux mois finis.", nil, "recaps") }
            return reply("\(hours(least.value)) en \(DonneesText.months[calendar.component(.month, from: least.key) - 1]) \(calendar.component(.year, from: least.key)).", "Sur \(done.count) mois finis.", "recaps")
        }
        guard let best = ranked.first else { return nil }
        // Le podium : les trois premières, la meilleure en haut.
        let podium: [AskBar] = ranked.count < 2 ? [] : ranked.prefix(3).enumerated().map { (index: Int, one: (key: Date, value: Int)) -> AskBar in
            let name: String = isMonth ? "\(DonneesText.months[calendar.component(.month, from: one.key) - 1]) \(calendar.component(.year, from: one.key))"
                : "\(isDay ? "" : "semaine du ")\(DonneesText.day(one.key, calendar: calendar))"
            return AskBar(label: name, spoken: name, value: Double(one.value), text: hours(one.value), isMain: index == 0)
        }
        let year: Int = calendar.component(.year, from: best.key)
        let day: String = DonneesText.day(best.key, calendar: calendar) + (year == calendar.component(.year, from: now) ? "" : " \(year)")
        if isDay { return reply("\(hours(best.value)), le \(day).", nil, "day_replay", bars: podium) }
        if isMonth { return reply("\(hours(best.value)) en \(DonneesText.months[calendar.component(.month, from: best.key) - 1]) \(year).", nil, "recaps", bars: podium) }
        return reply("\(hours(best.value)), la semaine du \(day).", nil, "recaps", bars: podium)
    }

    /// « Combien de fois j'ai fini après 21h ? » Une fin après minuit est encore le soir.
    private func lateNights() -> AskAnswer? {
        guard words.contains("combien"), words.contains("fois") || words.contains("soirs"), has("fini", "termin", "sort"),
              let found = DonneesText.matches(" apres (\\d{1,2}) ?h(?: ?(\\d{2}))? ", in: " " + folded + " ").first, let hour = Int(found[1]), hour < 24 else { return nil }
        let limit: Int = (hour < 5 ? hour + 24 : hour) * 60 + (Int(found[2]) ?? 0)
        let from: Date = calendar.date(byAdding: .month, value: -3, to: now) ?? now
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: DateInterval(start: from, end: now), label: "en trois mois")
        let ends: [Int] = worked.filter { $0.start >= period.interval.start && $0.start < period.interval.end }.compactMap { (s: SessionFact) -> Int? in
            guard let end = s.end else { return nil }
            let minute: Int = calendar.component(.hour, from: end) * 60 + calendar.component(.minute, from: end)
            return minute < 5 * 60 ? minute + 24 * 60 : minute
        }
        let count: Int = ends.filter { $0 > limit }.count
        return reply(count == 0 ? "Jamais \(period.label)." : "\(count) fois \(period.label), sur \(DonneesText.plural(ends.count, "session", "sessions")).", nil, "regularity")
    }

    // MARK: Les habitudes

    /// « Je fais combien d'heures par semaine ? » : une moyenne, pas la semaine en cours.
    private func perWeek() -> AskAnswer? {
        // « Je gagne combien par semaine ? » : ton contrat, pas la semaine en cours.
        if says("par semaine", "par mois", "par an"), has("gagn", "touch", "paye"), !words.contains("ai"), !words.contains(where: { Int($0) != nil }), let one = facts.contract(on: now, calendar: calendar), one.weeklyHours > 0, let rate = facts.hourlyGross(on: now, contract: one) {
            let weeks: Double = says("par semaine") ? 1 : (says("par mois") ? 52.0 / 12 : 52)
            return reply("Environ \(pay(one.weeklyHours * rate * weeks)), avec les \(hours(Int((one.weeklyHours * 60).rounded()))) de ton contrat.", "Sans majoration ni heures en plus. Estimation", "pay")
        }
        // « Combien me rapporte un dimanche ? » : tes heures d'habitude ce jour-là.
        if let index = DonneesText.weekdays.firstIndex(where: { words.contains($0) }), says("un \(DonneesText.weekdays[index])", "le \(DonneesText.weekdays[index])", "chaque \(DonneesText.weekdays[index])"), has("rapport", "vaut"), let one = facts.contract(on: now, calendar: calendar), let rate = facts.hourlyGross(on: now, contract: one) {
            let since: Date = calendar.date(byAdding: .month, value: -6, to: now) ?? now
            let same: [SessionFact] = worked.filter { $0.start >= since && $0.end != nil && calendar.component(.weekday, from: $0.start) == index + 1 }
            let count: Int = Set(same.map { calendar.startOfDay(for: $0.start) }).count
            if count == 0 { return reply("Aucun \(DonneesText.weekdays[index]) bossé depuis six mois.", nil, "simulator") }
            let mean: Int = same.reduce(0) { $0 + minutes($1) } / count
            let day: (gross: Double, note: String) = typical(index, length: mean, rate: rate)
            return reply("Environ \(pay(day.gross)), pour \(hours(mean)).",
                         facts.payRules == .none ? (index == 0 ? "Ta moyenne du dimanche, sans ta majoration." : "Ta moyenne du \(DonneesText.weekdays[index]).") : day.note, "simulator")
        }
        // « Je gagne combien par jour ? » : ta journée moyenne, à ton taux.
        if says("par jour", "par journee", "en une journee", "une journee de taf", "une journee de travail"), has("gagn", "touch", "vaut", "rapport", "paye"), !words.contains("ai"), let one = facts.contract(on: now, calendar: calendar), let rate = facts.hourlyGross(on: now, contract: one) {
            let since: Date = calendar.date(byAdding: .month, value: -2, to: now) ?? now
            let recent: [SessionFact] = worked.filter { $0.start >= since && $0.end != nil }
            let count: Int = Set(recent.map { calendar.startOfDay(for: $0.start) }).count
            if count > 0 {
                let mean: Double = Double(recent.reduce(0) { $0 + minutes($1) }) / Double(count)
                return reply("Environ \(money(mean / 60 * rate)) brut, pour \(hours(Int(mean.rounded()))).", "Ta journée moyenne sur deux mois, sans majoration.", "pay")
            }
        }
        if says("par semaine"), says("je dois faire", "je dois bosser", "je suis cense faire", "je dois travailler") {
            return AskContext(words: words, folded: folded, facts: facts, now: now, calendar: calendar).contractHours()
        }
        if says("au contrat"), has("suis", "est"), !words.contains("quand") { return AskContext(words: words, folded: folded, facts: facts, now: now, calendar: calendar).contractLeft() }
        guard !has("contrat", "gagn", "paye", "touch", "droit", "max"), !words.contains("ai") else { return nil }
        if says("par semaine"), has("fais", "boss", "travail", "heure") {
            return AskContext(words: words + ["moyenne"], folded: folded + " moyenne", facts: facts, now: now, calendar: calendar).special()
        }
        guard says("par jour"), has("fais", "boss", "travail", "heure", "moyenne") else { return nil }
        let from: Date = calendar.date(byAdding: .month, value: -2, to: now) ?? now
        let list: [SessionFact] = worked.filter { $0.start >= from && $0.end != nil }
        let days: Int = Set(list.map { calendar.startOfDay(for: $0.start) }).count
        if days == 0 { return nil }
        return reply("\(hours(list.reduce(0) { $0 + minutes($1) } / days)) par jour de taf en moyenne.", "Sur tes deux derniers mois.", "regularity")
    }

    /// « Je finis à quelle heure d'habitude ? » : l'heure du milieu, un soir raté ne la bouge pas.
    private func usualHours() -> AskAnswer? {
        guard has("habitude", "generalement", "normalement", "souvent") || says("en general", "en moyenne"), words.contains("heure") || words.contains("quand") else { return nil }
        let isEnd: Bool = has("fini", "termin", "sort", "debauch")
        guard isEnd || has("commenc", "arriv", "embauch", "debut") else { return nil }
        let from: Date = calendar.date(byAdding: .month, value: -3, to: now) ?? now
        let index: Int? = DonneesText.weekdays.firstIndex { words.contains($0) || words.contains($0 + "s") }
        let list: [Int] = worked.filter { $0.start >= from && $0.end != nil && (index == nil || calendar.component(.weekday, from: $0.start) == (index ?? 0) + 1) }.map { (s: SessionFact) -> Int in
            let date: Date = isEnd ? s.end ?? s.start : s.start
            let minute: Int = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            return minute < 5 * 60 ? minute + 24 * 60 : minute
        }.sorted()
        if list.count < 3 { return reply("Il me faut au moins trois fois pour te dire.", nil, "regularity") }
        let middle: Int = Int((Double(list[list.count / 2]) / 5).rounded()) * 5 % (24 * 60)
        let clock: String = String(format: "%02d:%02d", middle / 60, middle % 60)
        return reply("Vers \(clock)\(index.map { " le \(DonneesText.weekdays[$0])" } ?? "").", "Sur tes \(list.count) dernières sessions.", isEnd ? "end_prediction" : "regularity")
    }

    /// « Combien d'heures j'ai fait en tout ? »
    private func everything() -> AskAnswer? {
        let isBare: Bool = ["total depuis le debut", "mes heures en tout", "total de mes heures", "toutes mes heures", "mes heures depuis le debut", "mon total", "mon total depuis le debut", "heures en tout", "total en tout", "combien en tout"].contains(folded)
        if isBare, worked.isEmpty { return reply("Rien de noté pour l'instant.") }
        guard isBare || words.contains("combien") && (words.contains("ai") || words.contains("heures")), isBare || says("en tout", "au total", "depuis le debut", "depuis que je bosse", "depuis que je travaille", "depuis que je suis ici", "depuis que j ai commence", "depuis mon arrivee", "depuis mon premier jour", "depuis que je suis la"), !words.contains("cours"),
              AskRules.period(words, now: now, calendar: calendar) == nil, let first = worked.map({ $0.start }).min() else { return nil }
        let since: String = "depuis le \(DonneesText.day(first, calendar: calendar)) \(calendar.component(.year, from: first))"
        if has("gagn", "touch") {
            guard let gross = facts.grossEstimate(in: DateInterval(start: first, end: now), now: now, calendar: calendar) else { return nil }
            return reply("Environ \(pay(gross)) \(since).", "\(DonneesText.capitalized(facts.payNote)).", "recaps")
        }
        return reply("\(hours(worked.reduce(0) { $0 + minutes($1) })) de taf \(since).", DonneesText.plural(worked.count, "session notée", "sessions notées") + ".", "recaps")
    }

    /// « Je bosse le jour férié ? » : le prochain, et ce que dit le planning.
    private func holiday() -> AskAnswer? {
        if has("ferie"), !has("paye", "boss", "travail", "taf", "droit", "gagn", "major"), !says("pont"),
           DonneesText.months.contains(where: { words.contains(DonneesText.fold($0)) }) || says("ce mois"),
           let p = AskRules.period(words, now: now, calendar: calendar) {
            return holidays(in: p)
        }
        guard has("ferie"), has("boss", "travail", "taf"), !has("paye", "combien", "droit", "gagn"), !words.contains("ai") else { return nil }
        let year: Int = calendar.component(.year, from: now)
        let today: Date = calendar.startOfDay(for: now)
        let all: [PublicHoliday] = [year, year + 1].flatMap { SchoolCalendarRules.publicHolidays(year: $0, calendar: calendar) }.filter { $0.day >= today }
        guard let next = all.min(by: { $0.day < $1.day }) else { return nil }
        let name: String = "\(next.name), \(DonneesText.day(next.day, calendar: calendar))"
        let list: [String] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: next.day) }.map { AskRules.span($0, calendar: calendar) }
        return reply(list.isEmpty ? "\(name) : rien de prévu en taf." : "\(name) : \(list.joined(separator: ", puis ")).", "D'après ton planning dans l'app.", "holiday_outlook")
    }

    /// « Y a des fériés en mai ? » : le mois qui vient, pas celui d'il y a six mois.
    private func holidays(in p: AskPeriod) -> AskAnswer? {
        let isGone: Bool = p.interval.end <= now && !words.contains("dernier") && !words.contains(where: { $0.count == 4 && Int($0) != nil })
        let from: Date = isGone ? calendar.date(byAdding: .year, value: 1, to: p.interval.start) ?? p.interval.start : p.interval.start
        let to: Date = isGone ? calendar.date(byAdding: .year, value: 1, to: p.interval.end) ?? p.interval.end : p.interval.end
        let list: [PublicHoliday] = SchoolCalendarRules.publicHolidays(year: calendar.component(.year, from: from), calendar: calendar).filter { $0.day >= from && $0.day < to }.sorted { $0.day < $1.day }
        if list.isEmpty { return reply("Aucun férié \(p.label).", nil, "holiday_outlook") }
        let names: [String] = list.map { "\($0.name), \(DonneesText.day($0.day, calendar: calendar))" }
        return reply(names.joined(separator: "\n"), nil, "holiday_outlook")
    }

    /// « Je serai riche quand ? » : à ce rythme, l'année du premier million.
    private func rich() -> AskAnswer? {
        guard words.contains("riche") || words.contains("millionnaire") || says("un million"), let rate = rate else { return nil }
        let from: Date = calendar.date(byAdding: .month, value: -3, to: now) ?? now
        let recent: Int = worked.filter { $0.start >= from }.reduce(0) { $0 + minutes($1) }
        let yearly: Double = Double(recent) / 60 * 4 * rate
        guard yearly > 100 else { return reply("Il faudrait déjà bosser un peu.") }
        let year: Int = calendar.component(.year, from: now) + Int((1_000_000 / yearly).rounded(.up))
        return reply("À ce rythme, ton premier million tombe en \(year). Patience.", "Sans manger ni dormir, sans dépenser un centime.", "savings")
    }
}

/// « Demain », « et dimanche ? », « ma semaine » : trois mots qui veulent dire « j'ai quoi ».
enum AskShort {
    static func full(_ words: [String], now: Date, calendar: Calendar) -> String? {
        // « C'est quoi ma paie ? » : ma paie. « Mon jour de paie » : sa date, pas la somme.
        let isAsked: Bool = words.count == 5 && words.starts(with: ["c", "est", "quoi"]) && ["salaire", "paie", "paye", "droits"].contains(words[4])
        let said: [String] = isAsked ? Array(words.dropFirst(3)) : words
        if words.joined(separator: " ").hasSuffix("ma prochaine paie"), words.count <= 6, !words.contains("combien") { return "c'est quand la paie" }
        if said == ["mon", "jour", "de", "paie"] || said == ["mon", "jour", "de", "paye"] { return "c'est quand la paie" }
        if isAsked { return full(said, now: now, calendar: calendar) ?? said.joined(separator: " ") }
        if ["encore combien de temps", "plus que combien", "encore combien", "plus que combien de temps", "c est bientot fini"].contains(words.joined(separator: " ")) { return "je finis dans combien de temps" }
        let plain: String = words.joined(separator: " ")
        if ["encore combien d heures", "plus que combien d heures"].contains(plain) { return "il me reste combien d'heures" }
        if ["et apres", "c est quoi apres", "apres c est quoi", "c est quoi la suite", "la suite", "le prochain c est quand", "c est quand le prochain", "le prochain"].contains(plain) { return "c'est quand mon prochain service" }
        if ["vivement ce soir", "vivement la fin", "vivement que je finisse"].contains(plain) { return "je finis dans combien de temps" }
        if ["je mange quand", "je mange a quelle heure", "a quelle heure je mange", "quand est ce que je mange"].contains(plain) { return "c'est quand ma pause" }
        if ["combien depuis ce matin", "depuis ce matin combien"].contains(plain) { return "combien j'ai fait aujourd'hui" }
        if ["je pars dans combien de temps", "dans combien de temps je pars"].contains(plain) { return "je pars quand" }
        let bare: [String] = words.filter { !["et", "ce", "le", "ma", "mon", "la", "alors", "du", "coup", "pour"].contains($0) }
        guard !bare.isEmpty, bare.count <= 3 else { return nil }
        if bare == ["resume", "semaine"] || bare == ["bilan", "semaine"] { return "combien j'ai bossé cette semaine" }
        if bare == ["resume", "mois"] || bare == ["bilan", "mois"] { return "combien j'ai bossé ce mois" }
        if bare == ["raconte", "semaine"] || bare == ["raconte", "moi", "semaine"] { return "combien j'ai bossé cette semaine" }
        if bare == ["raconte", "mois"] || bare == ["raconte", "moi", "mois"] { return "combien j'ai bossé ce mois" }
        if bare == ["prochaine", "semaine"] || bare == ["semaine", "prochaine"], words.contains("ma") { return "j'ai quoi la semaine prochaine" }
        if bare == ["ferie"] || bare == ["feries"] || bare == ["prochain", "ferie"] { return "c'est quand le prochain férié" }
        if bare == ["journee"], words.contains("ma") { return "j'ai quoi aujourd'hui" }
        if bare == ["semaine"], words.contains("ma") { return "j'ai quoi cette semaine" }
        if bare == ["week", "end"] || bare == ["weekend"] { return "j'ai quoi ce week-end" }
        if bare == ["programme"] || bare == ["quoi", "programme"] { return "mon programme" }
        // Un jour tout seul : celui qui vient. « Dimanche dernier » reste un bilan.
        let isDay: Bool = bare.allSatisfy { ["demain", "apres", "aujourd", "hui", "soir", "prochain", "aprem", "matin"].contains($0) || DonneesText.weekdays.contains($0) } && bare != ["matin"] && bare != ["aprem"]
        return isDay && bare != ["prochain"] && bare != ["apres"] ? "j'ai quoi \(bare.joined(separator: " "))" : nil
    }
}
