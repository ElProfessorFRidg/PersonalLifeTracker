import Foundation

/// Alternance, intérim, bourse et allocations : ce qui change quand t'es pas en CDI.
/// Service-public, Boss et Légifrance, lus le 26 décembre 2026. Pur.
struct AskApprentice {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let classes: [ClassSlot]
    let birth: Date?
    let now: Date
    let calendar: Calendar

    /// Part du SMIC, en pour cent, par tranche d'âge puis par année de contrat (article D6222-26).
    private static let shares: [(from: Int, years: [Int])] = [(26, [100, 100, 100]), (21, [53, 61, 78]), (18, [43, 51, 67]), (15, [27, 39, 55])]
    private static let monthHours: Double = 151.67
    /// Trois jours font la semaine.
    private static let fullWeek: Int = 3

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", sheet: String? = nil) -> AskAnswer {
        let source: ContratSource? = sheet.map { ContratSource(title: "service-public \($0)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/\($0)") }
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, source: source)
    }

    /// « 1 267 € », sans coupure de ligne.
    private func euros(_ value: Int) -> String {
        let digits: String = value >= 1000 ? "\(value / 1000)\u{00A0}" + String(format: "%03d", value % 1000) : "\(value)"
        return digits + "\u{00A0}€"
    }

    private var namesIt: Bool { return has("apprenti", "alternan") || words.contains("cfa") }
    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }

    func answer() -> AskAnswer? {
        for one in [card, birthday, missed, onSchoolDay, days, week, licence, breakUp, taxes, atSchool, leave, wage, temp, grant, allowance] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: Le salaire

    /// Le minimum légal, en euros brut par mois à 35 h.
    static func minimum(age: Int, year: Int, hourly: Double) -> (percent: Int, euros: Int)? {
        guard let row = shares.first(where: { age >= $0.from }) else { return nil }
        let percent: Int = row.years[max(1, min(3, year)) - 1]
        return (percent, Int((hourly * monthHours * Double(percent) / 100).rounded()))
    }

    private var smic: Double { return Double(SmicReference.hourlyGross(on: now, calendar: calendar).map { PayMath.roundedCents($0) } ?? SmicReference.hourlyGrossCents) / 100 }

    private var age: Int? {
        for index in words.indices.dropLast() where words[index + 1] == "ans" {
            if let years = Int(words[index]), (15...40).contains(years) { return years }
        }
        return JobPerks.age(birth: birth, on: now, calendar: calendar)
    }

    /// L'année dite, sinon celle du contrat noté.
    private var year: Int? {
        let names: [(Int, [String])] = [(1, ["1ere", "1re", "premiere"]), (2, ["2e", "2eme", "deuxieme", "seconde"]), (3, ["3e", "3eme", "troisieme"])]
        if has("annee"), let said = names.first(where: { (pair: (Int, [String])) -> Bool in pair.1.contains(where: { words.contains($0) }) }) { return said.0 }
        guard let own = contract, own.kind == .apprentissage, own.start <= now else { return nil }
        return min(3, (calendar.dateComponents([.year], from: own.start, to: now).year ?? 0) + 1)
    }

    private func wage() -> AskAnswer? {
        guard namesIt, has("gagn", "salaire", "paye", "touch", "remuner"), !says("ce mois", "ce mois ci", "cette semaine") else { return nil }
        guard let age = age, let found = AskApprentice.minimum(age: age, year: year ?? 1, hourly: smic) else {
            return reply("Entre 27 % et 100 % du SMIC, selon ton âge et ton année.", "Dis-moi « apprenti 18 ans 2e année ». À vérifier", sheet: "F2918")
        }
        let turn: String = ["1re", "2e", "3e"][(year ?? 1) - 1]
        return reply("Au moins \(euros(found.euros)) brut par mois à \(age) ans, la \(turn) année.",
                     "\(found.percent) % du SMIC, à 35 h.\(age >= 21 ? " Ta convention peut donner plus." : "") À vérifier", sheet: "F2918")
    }

    private var isApprentice: Bool { return namesIt || contract?.kind == .apprentissage }

    /// « Je passe à 21 ans, mon salaire augmente ? »
    private func birthday() -> AskAnswer? {
        guard isApprentice, has("salaire", "paye", "paie", "gagn"), has("augment", "change", "monte"), words.contains("ans") || says("mon anniversaire", "mon anniv") else { return nil }
        guard let year = words.compactMap({ Int($0) }).first(where: { (15...40).contains($0) }), ![18, 21, 26].contains(year) else {
            return AskAnswer(text: "Oui, le 1er du mois qui suit ton anniversaire.", basis: "À 18, 21 et 26 ans. À vérifier", understood: true, moduleID: "",
                             source: ContratSource(title: "Code du travail, D6222-31", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000041770354"))
        }
        return AskAnswer(text: "Pas à \(year) ans : à 18, 21 et 26 ans, le 1er du mois d'après.", basis: "Ou quand tu passes en année suivante. À vérifier", understood: true, moduleID: "",
                         source: ContratSource(title: "Code du travail, D6222-31", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000041770354"))
    }

    private func card() -> AskAnswer? {
        guard says("carte etudiant des metiers", "carte d etudiant des metiers", "carte des metiers", "carte nationale des metiers") || isApprentice && says("carte etudiant", "carte d etudiant") else { return nil }
        return AskAnswer(text: "C'est ton CFA qui te la donne, dans les 30 jours après ton inscription.", basis: "Resto U et réductions, comme une carte étudiante. À vérifier", understood: true, moduleID: "",
                         source: ContratSource(title: "Code du travail, D6222-42", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000025072973"))
    }

    // MARK: L'école et l'entreprise

    private func missed() -> AskAnswer? {
        guard words.contains("cfa"), has("rate", "seche", "absent", "manque", "louper", "loupe") else { return nil }
        return reply("Préviens ton CFA et ton employeur, avec un justificatif.", "Un jour de CFA compte comme un jour de taf. À vérifier", sheet: "F2918")
    }

    /// « Mon patron peut me faire bosser un jour de CFA ? »
    private func onSchoolDay() -> AskAnswer? {
        guard words.contains("cfa"), has("patron", "chef", "employeur", "entreprise", "boite", "taf"), says("faire bosser", "faire travailler", "faire venir", "me demande de bosser", "a la place du cfa", "au lieu du cfa", "le droit") else { return nil }
        return reply("Non, ton temps au CFA est déjà du temps de travail.", "Il compte dans tes heures de la semaine. À vérifier", sheet: "F2918")
    }

    /// « Je suis au CFA quand ? », « je suis en entreprise demain ? », « mon prochain jour au garage » : d'après le planning.
    private func days() -> AskAnswer? {
        let isSchool: Bool = words.contains("cfa") || isApprentice && has("ecole")
        let isFirm: Bool = isApprentice && (has("entreprise") || words.contains("boite") || facts.places.contains { $0.type == .taf && !Set(DonneesText.words($0.name).filter { $0.count >= 4 }).isDisjoint(with: words) })
        guard isSchool != isFirm, words.count <= 8, !has("combien", "paye", "salaire", "gagn", "impot", "malade", "conge", "droit", "rompre", "arret", "quitt", "bosser") else { return nil }
        let kind: ActivityType = isSchool ? .education : .work
        let other: ActivityType = isSchool ? .work : .education
        func span(_ one: ShiftFact) -> String { return AskRules.span(one, calendar: calendar) }
        let lessons: [ShiftFact] = classes.map { ShiftFact(start: $0.start, end: $0.end, activity: .education) }
        let all: [ShiftFact] = (facts.shifts + lessons).filter { $0.end > now }.sorted { $0.start < $1.start }
        if let day = AskContext.nextDay(words, now: now, calendar: calendar) {
            let that: [ShiftFact] = all.filter { calendar.isDate($0.start, inSameDayAs: day) }
            if let one = that.first(where: { $0.activity == kind }) { return reply("Oui, \(span(one)).", "D'après ton planning.") }
            if let one = that.first(where: { $0.activity == other }) { return reply("Non, \(isSchool ? "taf" : "CFA") \(span(one)).", "D'après ton planning.") }
            return reply("Rien de prévu \(DonneesText.nearDay(day, now: now, calendar: calendar)).", "D'après ton planning.")
        }
        let own: [ShiftFact] = all.filter { $0.activity == kind }
        if let period = AskRules.period(words, now: now, calendar: calendar), period.interval.end > now {
            let found: [Date] = Array(Set(own.filter { period.interval.contains($0.start) }.map { calendar.startOfDay(for: $0.start) })).sorted()
            if found.isEmpty { return reply("Aucun jour \(isSchool ? "de CFA" : "en entreprise") \(period.label).", "D'après ton planning.") }
            let names: [String] = found.prefix(7).map { DonneesText.day($0, calendar: calendar) }
            let list: String = names.count > 1 ? names.dropLast().joined(separator: ", ") + " et " + (names.last ?? "") : names[0]
            return reply("\(DonneesText.capitalized(list)).", "D'après ton planning.")
        }
        guard words.contains("quand") || has("prochain") || words.contains("semaine") && isSchool && !words.contains("cours") else { return nil }
        guard let next = own.first(where: { $0.start > now }) else { return nil }
        return reply("\(DonneesText.capitalized(DonneesText.nearDay(next.start, now: now, calendar: calendar))), \(span(next)).", "D'après ton planning.")
    }

    private func atSchool() -> AskAnswer? {
        let isSchool: Bool = words.contains("cfa") || ((namesIt || contract?.kind == .apprentissage) && has("cours", "ecole", "formation"))
        guard isSchool, has("paye", "payee", "remuner") || says("temps de travail", "du travail", "comme du taf", "du taf"), !words.contains("combien") else { return nil }
        return reply("Oui, tes jours au CFA comptent comme du taf.", "Même salaire que les jours en entreprise. À vérifier", sheet: "F2918")
    }

    private func leave() -> AskAnswer? {
        guard namesIt, has("conge", "vacance", "revis") else { return nil }
        return reply("5 semaines par an, plus 5 jours payés pour préparer ton examen.", "Dans le mois avant les épreuves. À vérifier", "job_perks", sheet: "F2918")
    }

    private func breakUp() -> AskAnswer? {
        guard namesIt || isApprentice && says("changer de patron", "changer d employeur", "changer d entreprise", "changer de boite"), has("rompre", "romp", "rupture", "arret", "demission", "quitt", "partir", "changer") else { return nil }
        return reply("Oui, par écrit, dans les 45 premiers jours passés en entreprise. Après, tu passes d'abord par le médiateur.", "Ou d'accord avec ton employeur. À vérifier", sheet: "F31633")
    }

    /// L'aide de 500 € s'est arrêtée le 21 février 2026.
    private func licence() -> AskAnswer? {
        guard namesIt, has("permis"), has("aide", "500", "finance", "paye", "rembours") else { return nil }
        return AskAnswer(text: "L'aide de 500 € n'existe plus depuis février 2026.", basis: "À vérifier", understood: true, moduleID: "driving_licence",
                         source: ContratSource(title: "service-public A18840", url: "https://www.service-public.gouv.fr/particuliers/actualites/A18840"))
    }

    private func taxes() -> AskAnswer? {
        guard namesIt else { return nil }
        if has("impot", "impos") {
            return AskAnswer(text: "Seulement sur ce qui dépasse un SMIC sur l'année.", basis: "En dessous, ton salaire d'apprenti n'est pas imposé. À vérifier", understood: true, moduleID: "tax_threshold",
                             source: ContratSource(title: "Code général des impôts, 81 bis", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000029236245"))
        }
        guard has("cotis", "charges") else { return nil }
        let half: Int = Int((smic * AskApprentice.monthHours / 2).rounded())
        return AskAnswer(text: "Rien jusqu'à \(euros(half)) brut par mois, puis comme les autres au-dessus.", basis: "La moitié du SMIC, pour un contrat signé depuis mars 2025. À vérifier", understood: true, moduleID: "pay",
                         source: ContratSource(title: "boss.gouv.fr", url: "https://boss.gouv.fr/accueil/exonerations/exoneration-contrat-dapprentissa.html"))
    }

    /// « Semaine école ou entreprise ? », « ma prochaine semaine d'école » : ce que le planning et l'emploi du temps disent.
    private func week() -> AskAnswer? {
        guard words.contains("semaine") else { return nil }
        let asksSchool: Bool = has("ecole") || words.contains("cfa") || says("semaine de cours")
        let asksFirm: Bool = has("entreprise") || words.contains("boite")
        guard asksSchool || asksFirm, namesIt || has("prochain") || (asksSchool && asksFirm) else { return nil }
        let first: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        if asksSchool && asksFirm {
            let offset: Int = has("prochain") ? 1 : 0
            let monday: Date = PlanningRules.shiftWeek(first, by: offset, calendar: calendar)
            let name: String = offset == 1 ? "la semaine prochaine" : "cette semaine"
            let days: (school: Int, work: Int) = load(monday)
            if days.school == 0 && days.work == 0 { return reply("Rien de noté \(name).", "Ajoute ton planning, et je te dis.") }
            if days.school > 0 && days.work > 0 {
                return reply("Les deux \(name) : \(DonneesText.plural(days.school, "jour", "jours")) à l'école, \(days.work) en entreprise.", "D'après ton planning.")
            }
            return reply("\(days.school > 0 ? "École" : "Entreprise") \(name).", "D'après ton planning.")
        }
        for offset in 1...10 {
            let monday: Date = PlanningRules.shiftWeek(first, by: offset, calendar: calendar)
            let days: (school: Int, work: Int) = load(monday)
            if (asksSchool ? days.school : days.work) >= AskApprentice.fullWeek { return reply("Celle du \(DonneesText.day(monday, calendar: calendar)).", "D'après ton planning.") }
        }
        return reply("Aucune notée pour l'instant.", "Ajoute ton planning, et je te dis.")
    }

    private func load(_ monday: Date) -> (school: Int, work: Int) {
        let end: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
        func count(_ starts: [Date]) -> Int { return Set(starts.filter { $0 >= monday && $0 < end }.map { calendar.startOfDay(for: $0) }).count }
        return (count(facts.shifts.filter { $0.activity == .education }.map { $0.start } + classes.map { $0.start }), count(facts.shifts.filter { $0.activity == .work }.map { $0.start }))
    }

    // MARK: Intérim, bourse, allocations

    private func temp() -> AskAnswer? {
        guard has("interim") || says("fin de mission"), has("droit", "prime", "conge", "touch", "indemnite"), !words.contains("combien") || has("prime") else { return nil }
        return reply("10 % de prime à la fin de chaque mission, plus 10 % de congés payés.", "Pas de prime si l'entreprise t'embauche en CDI juste après. À vérifier", "leaving_job", sheet: "F11215")
    }

    private func grant() -> AskAnswer? {
        guard has("boursi") || words.contains("bourse"), has("boss", "travail", "taf", "job", "perd", "salaire", "cumul", "gagn") else { return nil }
        return reply("\(has("perd") ? "Non" : "Oui"), tu gardes ta bourse avec un job, si tu vas en cours et aux examens.", "Pas avec une alternance, ni inscrit à France Travail. À vérifier", sheet: "F18291")
    }

    private func allowance() -> AskAnswer? {
        guard says("les allocs", "les allocations", "allocations familiales", "la caf"), words.contains("parents") || has("mere", "pere", "daron") else { return nil }
        let limit: Int = JobPerks.bonusFloorCents(on: now, calendar: calendar) / 100
        return reply("Oui, jusqu'à tes 20 ans, tant que tu gagnes moins de \(euros(limit)) net par mois.", "Si t'étudies, c'est la moyenne sur six mois. À vérifier", sheet: "F16947")
    }
}
