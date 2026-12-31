import Foundation

/// Intérim, stage, froid et chaleur au taf, et « combien de samedis avant mars ».
/// Service-public et Légifrance, lus le 26 décembre 2026. Pur.
struct AskMission {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    var birth: Date? = nil

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func sheet(_ id: String) -> ContratSource {
        return ContratSource(title: "service-public \(id)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/\(id)")
    }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", source: ContratSource? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, source: source)
    }

    private var isMission: Bool { return has("interim") || words.contains("mission") || words.contains("missions") }
    private var isInternship: Bool { return words.contains("stage") || words.contains("stages") || has("stagiaire") }

    /// La mission en cours, sinon la prochaine.
    private var mission: ContractFact? {
        let today: Date = calendar.startOfDay(for: now)
        return facts.contracts.filter { (one: ContractFact) -> Bool in one.kind == .interim && (one.end.map { $0 >= today } ?? true) }.min { $0.start < $1.start }
    }

    func answer() -> AskAnswer? {
        for one in [bonusMeaning, missionTotal, samePay, missionBreak, missionCount, overLimit, missionTrial, missionRenewal, missionRefusal, missionEnd, internshipEnd, legalWeek, internshipTax, internshipPension, internshipAndJob, internshipDaysOff, cold, heat, daysBefore] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: Intérim

    private func bonusMeaning() -> AskAnswer? {
        guard words.contains("ifm") || words.contains("iccp"), !words.contains("combien") else { return nil }
        if words.contains("iccp") { return reply("Tes congés payés, versés en argent à la fin de la mission : 10 %.", "À vérifier", "leaving_job", source: sheet("F11215")) }
        return reply("La prime de fin de mission : au moins 10 % de ton brut.", "S'ajoutent 10 % de congés payés. À vérifier", "leaving_job", source: sheet("F11215"))
    }

    private func missionTrial() -> AskAnswer? {
        guard isMission, has("essai") else { return nil }
        let source: ContratSource = sheet("F11215")
        guard let one = mission, let end = one.end else {
            return reply("2 jours au plus pour un mois ou moins, 3 jours jusqu'à deux mois, 5 au-delà.", "Ta convention peut dire autre chose. À vérifier", "", source: source)
        }
        // Le dernier jour est travaillé : la mission du 1er au 31 dure un mois.
        let close: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)) ?? end
        func within(_ months: Int) -> Bool { return (calendar.date(byAdding: .month, value: months, to: calendar.startOfDay(for: one.start)) ?? end) >= close }
        let days: Int = within(1) ? 2 : within(2) ? 3 : 5
        return reply("\(days) jours au plus pour ta mission.", "Ta convention peut dire autre chose. À vérifier", "", source: source)
    }

    /// Les heures faites et prévues jusqu'au bout, avec la prime et les congés payés : 10 % puis 10 %.
    private func missionTotal() -> AskAnswer? {
        guard isMission, words.contains("combien"), has("aurai", "toucher", "touche", "gagn", "total"), !says("ce mois", "ce mois ci", "cette semaine", "en decembre") else { return nil }
        guard let one = mission, let end = one.end, let rate = facts.hourlyGross(on: max(now, one.start), contract: one) else { return nil }
        let span: DateInterval = DateInterval(start: calendar.startOfDay(for: one.start), end: max(one.start, calendar.startOfDay(for: end).addingTimeInterval(86_400)))
        let hours: Double = LivedShifts.real(facts, calendar: calendar).filter { span.contains($0.start) }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 3_600 }
        guard hours > 0 else { return nil }
        let base: Double = hours * rate
        return reply("Environ \(WorkMessage.euros(Int((base * 1.21 * 100).rounded()))) brut, prime et congés payés compris.",
                     "\(WorkMessage.euros(Int((base * 100).rounded()))) pour \(Formatting.duration(minutes: Int((hours * 60).rounded()))) à ton planning, plus 10 % et 10 %. À vérifier", "leaving_job", source: sheet("F11215"))
    }

    private func samePay() -> AskAnswer? {
        guard isMission || mission != nil, says("meme salaire", "meme paye", "meme paie", "paye pareil", "payee pareil", "paye comme les autres", "payee comme les autres") else { return nil }
        return reply("Oui, au moins comme un salarié qui fait le même poste.", "Primes comprises. À vérifier", "", source: sheet("F11215"))
    }

    private func missionBreak() -> AskAnswer? {
        guard isMission || mission != nil && words.contains("contrat"), has("rompre", "romp", "arreter", "quitter", "lacher", "demission", "abandon"), !words.contains("quand") else { return nil }
        return reply("Seulement pendant l'essai, ou si t'as signé un CDI ailleurs.", "Sinon l'agence peut te réclamer de l'argent, et tu perds la prime de 10 %. À vérifier", "", source: sheet("F11215"))
    }

    private func missionCount() -> AskAnswer? {
        guard words.contains("combien"), words.contains("missions"), !has("gagn", "touch", "refus") else { return nil }
        let count: Int = facts.contracts.filter { $0.kind == .interim && $0.start <= now }.count
        return reply(count == 0 ? "Aucune mission notée." : "\(DonneesText.plural(count, "mission notée", "missions notées")).", nil, "contract_journal")
    }

    /// « Je dépasse 48 h ? » : la plus grosse semaine entre celle-ci et la suivante.
    private func overLimit() -> AskAnswer? {
        guard has("depass"), let hours = DonneesText.matches("\\b(35|44|48|60) ?(?:h|heures?)\\b", in: folded).first.flatMap({ Int($0[1]) }) else { return nil }
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let all: [ShiftFact] = LivedShifts.real(facts, calendar: calendar)
        let totals: [Int] = (0...1).map { (offset: Int) -> Int in
            let first: Date = PlanningRules.shiftWeek(monday, by: offset, calendar: calendar)
            let span: DateInterval = DateInterval(start: first, end: PlanningRules.shiftWeek(first, by: 1, calendar: calendar))
            return Int(all.compactMap { DateInterval(start: $0.start, end: max($0.start, $0.end)).intersection(with: span)?.duration }.reduce(0, +) / 60)
        }
        let isNext: Bool = says("semaine prochaine") || totals[0] <= hours * 60 && totals[1] > hours * 60
        let minutes: Int = totals[isNext ? 1 : 0]
        return reply("\(minutes > hours * 60 ? "Oui" : "Non"), \(Formatting.duration(minutes: minutes)) \(isNext ? "la semaine prochaine" : "cette semaine").", "Heures faites et planning, tous tes jobs.", "contract_hours")
    }

    private func missionRenewal() -> AskAnswer? {
        // « Ma mission est renouvelée » : jusqu'à quand ?
        if isMission, says("est renouvelee", "est prolongee", "a ete renouvelee", "a ete prolongee") { return reply("Jusqu'à quand ? Dis « ma mission finit le 29 janvier ».") }
        guard isMission, has("renouvel", "prolong"), !words.contains("quand"), !has("refus") else { return nil }
        return reply("Deux fois, et 18 mois en tout dans la plupart des cas.", "Ta convention peut dire autre chose. À vérifier", "contract_journal", source: sheet("F11215"))
    }

    private func missionRefusal() -> AskAnswer? {
        guard isMission, has("refuser", "refuse", "dire non", "oblige", "accepter"), !has("paye", "payer", "salaire") else { return nil }
        return reply("Oui, tant que t'as pas signé. Rien t'oblige à la prendre.", "En CDI intérimaire, seulement si elle sort de ton contrat. À vérifier", "",
                     source: ContratSource(title: "Accord du 11 mars 2022, article 2.5.1", url: "https://www.legifrance.gouv.fr/conv_coll/article/KALIARTI000045972038"))
    }

    private func missionEnd() -> AskAnswer? {
        if isMission, says("prochaine mission", "nouvelle mission", "mission suivante") {
            guard let next = facts.contracts.filter({ $0.kind == .interim && $0.start > now }).min(by: { $0.start < $1.start }) else { return reply("Pas de prochaine mission notée.", nil, "contract_journal") }
            let there: String? = facts.place(next.placeIDs.first)?.name
            return reply("\(DonneesText.capitalized(DonneesText.nearDay(next.start, now: now, calendar: calendar))).", there, "contract_journal")
        }
        guard isMission, has("fin", "termine", "arrete"), words.contains("quand") || has("date") || says("quel jour", "combien de temps", "combien de jours", "il reste combien"),
              !has("prime", "touch", "pay", "droit") else { return nil }
        guard let one = mission, let end = one.end else { return reply("Pas de fin de mission notée.", nil, "contract_journal") }
        let place: String = facts.place(one.placeIDs.first).map { " chez \($0.name)" } ?? ""
        return reply("\(DonneesText.capitalized(DonneesText.nearDay(end, now: now, calendar: calendar))).", "Ta mission\(place)", "contract_journal")
    }

    // MARK: Stage

    private func internshipEnd() -> AskAnswer? {
        guard isInternship, has("fin", "termine", "arrete"), words.contains("quand") || says("combien de temps", "quel jour", "il reste combien"), !has("pay", "prime") else { return nil }
        guard let end = facts.contracts.filter({ $0.kind == .stage }).compactMap({ $0.end }).filter({ $0 >= calendar.startOfDay(for: now) }).min() else {
            return reply("Pas de fin de stage notée.", nil, "contract_journal")
        }
        return reply("\(DonneesText.capitalized(DonneesText.nearDay(end, now: now, calendar: calendar))).", nil, "contract_journal")
    }

    /// « Je bosse 48 h cette semaine, c'est légal ? », « 11 h par jour, ils ont le droit ? »
    private func legalWeek() -> AskAnswer? {
        // « Je peux bosser 12h ? » : une durée collée au verbe. « Bosser 9h 18h » donne des horaires.
        let isLength: Bool = !DonneesText.matches("\\b(?:boss|travaill|taff)[a-z]* [0-9]{1,2} ?(?:h|heures?)\\b(?! ?[0-9])", in: folded).isEmpty && !has("etudiant", "etranger", "sejour", "contrat", "apres", "avant") && !words.contains("ans")
        let asksCan: Bool = isLength && !words.contains("si") && !words.contains("combien") && !words.contains("quand") && (words.contains("peux") || words.contains("peut") || words.contains("peuvent")) && AskContext.nextDay(words, now: now, calendar: calendar) == nil
        guard asksCan || has("legal", "autorise", "interdit") || says("le droit"), let hours = DonneesText.matches("\\b([0-9]{1,2}) ?(?:h|heures?)\\b", in: folded).first.flatMap({ Int($0[1]) }) else { return nil }
        let isWeek: Bool = has("semaine") || hours > 24
        guard isWeek || isLength || says("par jour", "aujourd'hui", "la journee", "de suite", "dans la journee", "une journee") else { return nil }
        let isMinor: Bool = JobPerks.age(birth: birth, on: now, calendar: calendar).map { $0 < 18 } ?? false
        let limit: Int = isWeek ? (isMinor ? 35 : 48) : (isMinor ? 8 : 10)
        let span: String = isWeek ? "par semaine" : "par jour"
        let detail: String = isMinor ? "Avant 18 ans. À vérifier" : isWeek ? "44 h en moyenne sur 12 semaines. À vérifier" : "Un accord peut monter à 12 h. À vérifier"
        return reply(hours > limit ? "Non, \(limit) h \(span) au plus." : hours == limit ? "Oui, c'est tout juste le maximum." : "Oui, la limite est à \(limit) h \(span).", detail, "age_rules", source: sheet("F1945"))
    }

    private func internshipTax() -> AskAnswer? {
        guard isInternship, has("impot", "impos", "declar") else { return nil }
        return reply("Non, jusqu'à un SMIC annuel gagné en stage.", "Le reste est imposable. À vérifier", "tax_threshold", source: sheet("F32131"))
    }

    private func internshipPension() -> AskAnswer? {
        guard isInternship, has("retraite", "trimestre") else { return nil }
        return reply("Pas tout seul. Un stage payé de deux mois peut se racheter : 481 € le trimestre.", "En études supérieures, deux trimestres au plus. À vérifier", "", source: sheet("F32743"))
    }

    private func internshipAndJob() -> AskAnswer? {
        guard isInternship, says("a cote", "en meme temps", "en plus", "et un job", "et mon job", "et un taf", "garder mon job", "garder mon taf", "cumuler"),
              has("bosser", "travailler", "job", "taf", "cumul"), !words.contains("combien") else { return nil }
        return reply("Oui, tu gardes les deux paies.", "Relis ta convention de stage, au cas où. À vérifier", "age_rules",
                     source: ContratSource(title: "Stages : le point sur tes droits", url: "https://www.etudiant.gouv.fr/fr/faq-stages-le-point-sur-vos-droits-589"))
    }

    private func internshipDaysOff() -> AskAnswer? {
        guard isInternship, has("conge", "vacances", "absent", "absence") || says("jour off", "jours off", "jour de repos", "un jour"), !words.contains("combien") || says("droit") else { return nil }
        return reply("Oui si ton stage dépasse deux mois : c'est écrit dans ta convention.", "Pas forcément payés. À vérifier", "",
                     source: ContratSource(title: "service-public F20559", url: "https://www.service-public.gouv.fr/entreprendre/vosdroits/F20559"))
    }

    // MARK: Froid, chaleur

    private var isAtWork: Bool { return has("taf", "travail", "boulot", "job", "bosse", "bosser", "cuisine", "caisse", "entrepot", "magasin", "resto", "stage", "patron", "chef") }

    private func cold() -> AskAnswer? {
        guard has("froid", "gele", "caille", "degre") || says("pas de chauffage", "chauffage en panne"), isAtWork, !has("chambre", "plat", "boisson"), !has("vetement", "habit", "mettre", "diplome", "chaud"), !words.contains(where: { (Int($0) ?? 0) >= 16 }) else { return nil }
        return reply("Dis-le à ton chef : il doit chauffer, ou te fournir de quoi te couvrir.", "La loi donne pas de température. À vérifier", "",
                     source: ContratSource(title: "Travailler par grand froid", url: "https://entreprendre.service-public.gouv.fr/actualites/A16982"))
    }

    private func heat() -> AskAnswer? {
        guard has("chaud", "canicule", "chaleur"), isAtWork, !has("eau", "plat", "boisson") || has("canicule", "chaleur"), !has("chaudiere") else { return nil }
        return reply("Ton patron doit te donner de l'eau fraîche et adapter le taf : pauses, horaires, ombre.", "Dès la vigilance jaune. Un malaise : le 15. À vérifier", "",
                     source: ContratSource(title: "Chaleur : les obligations de l'employeur", url: "https://www.service-public.gouv.fr/particuliers/actualites/A18326"))
    }

    // MARK: « Combien de samedis avant mars »

    private func daysBefore() -> AskAnswer? {
        guard words.contains("combien"), let limit = limitAfterWord, let index = DonneesText.weekdays.firstIndex(where: { words.contains($0 + "s") || words.contains($0) }) else { return nil }
        let name: String = DonneesText.weekdays[index]
        var days: [Date] = []
        var day: Date = calendar.startOfDay(for: now)
        while day < limit.date && days.count < 60 {
            if calendar.component(.weekday, from: day) == index + 1 { days.append(day) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        if days.isEmpty { return reply("Aucun avant \(limit.name).", nil) }
        let atWork: Int = days.filter { (one: Date) -> Bool in facts.shifts.contains { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: one) } }.count
        let basis: String = atWork == 0 ? "Pas de taf noté ces jours-là" : "Dont \(atWork) au taf dans ton planning"
        return reply("\(days.count) \(name)\(days.count > 1 ? "s" : "") avant \(limit.name).", basis, "", source: nil)
    }

    /// Le mois nommé après « avant » ou « jusqu'en ».
    private var limitAfterWord: (date: Date, name: String)? {
        guard let at = words.firstIndex(where: { $0 == "avant" || $0 == "jusqu" }) else { return nil }
        let after: ArraySlice<String> = words[(at + 1)...].prefix(3)
        for word in after {
            guard let month = DonneesText.months.firstIndex(where: { DonneesText.fold($0) == word }) else { continue }
            let this: Int = calendar.component(.month, from: now)
            let year: Int = calendar.component(.year, from: now) + (month + 1 > this ? 0 : 1)
            guard let date = calendar.date(from: DateComponents(year: year, month: month + 1, day: 1)) else { return nil }
            return (date, DonneesText.months[month])
        }
        return nil
    }
}
