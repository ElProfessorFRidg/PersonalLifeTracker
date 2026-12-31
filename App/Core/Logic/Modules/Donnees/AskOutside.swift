import Foundation

/// Les questions autour du taf : l'inspection du travail, le service civique, le SMIC avant 18 ans, l'embauche. Pur.
/// Montants relus le 26 décembre 2026.
struct AskOutside {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    let birth: Date?

    /// Un taux ou quelques minutes : les centimes comptent.
    private func cents(_ euros: Double) -> String { return JobPerks.euros(Int((euros * 100).rounded())) }
    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", sheet: String? = nil, law: ContratSource? = nil) -> AskAnswer {
        let source: ContratSource? = law ?? sheet.map { ContratSource(title: "service-public \($0)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/\($0)") }
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, source: source)
    }

    func answer() -> AskAnswer? {
        for one in [inspection, civicService, youngEnd, youngWage, taxOn, hiring, letter, lateCost, gapAllowed, lastDayOfWeek, newTerms, saving, given, roadTime, leaving, cancelPause, goals, payPeriod] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Le numéro de l'inspection du travail », « c'est quoi l'inspection du travail ».
    private func inspection() -> AskAnswer? {
        guard says("inspection du travail", "inspecteur du travail", "inspectrice du travail") else { return nil }
        if says("sanction", "me virer") || has("risqu", "sanctionn") { return reply("Ton employeur peut pas te sanctionner pour ça.", "T'as pas à le prévenir non plus. À vérifier", sheet: "F107") }
        if has("numero", "contact", "telephon", "joindre") || says("comment appeler", "j appelle qui") {
            return reply("Une question de droit : 0 806 000 126, prix d'un appel normal.", "Pour l'inspection elle-même, le contact est affiché à ton taf. À vérifier", sheet: "F107")
        }
        return reply("Elle vérifie que ton employeur respecte la loi. Tu peux l'appeler sans lui dire.", "Son contact est affiché à ton taf. À vérifier", sheet: "F107")
    }

    private func civicService() -> AskAnswer? {
        guard says("service civique"), words.contains("combien") || has("pay", "gagn", "touch", "salaire", "indemn") else { return nil }
        return reply("619,83\u{00A0}€ net par mois, quelle que soit la durée de ta semaine.", "Montant de 2026, un peu plus pour certains boursiers. Pas imposable. À vérifier", sheet: "F13278")
    }

    /// « J'ai 16 ans, je peux finir à 23h ? » : l'heure limite, jamais un total d'heures.
    private func youngEnd() -> AskAnswer? {
        guard has("fini", "termin", "boss", "travail", "jusqu"), words.contains("peux") || words.contains("peut") || words.contains("peuvent") || has("droit"), !words.contains("combien"),
              let hour = DonneesText.matches("\\b(\\d{1,2}) ?h", in: folded).compactMap({ Int($0[1]) }).max(), hour >= 20, hour < 24 else { return nil }
        let said: Int? = words.indices.dropFirst().first(where: { words[$0] == "ans" }).flatMap { Int(words[$0 - 1]) }
        guard let years = said ?? birth.map({ ContratAge.age(birth: $0, on: now, calendar: calendar) }), years < 18 else { return nil }
        let limit: Int = years < 16 ? 20 : 22
        return reply(hour <= limit ? "Oui, jusqu'à \(limit) h." : "Non, pas après \(limit) h.", "Rares exceptions, par métier. À vérifier", "age_rules", sheet: "F1688")
    }

    /// « Le salaire à 16 ans », « le SMIC à 17 ans ».
    private func youngWage() -> AskAnswer? {
        guard has("salaire", "smic", "paye", "gagn", "touch"), let index = words.firstIndex(of: "ans"), index > 0, let years = Int(words[index - 1]), (14...17).contains(years),
              !has("apprenti", "alternan", "stage", "stagiaire", "contrat pro"), let smic = SmicReference.hourlyGross(on: now, calendar: calendar) else { return nil }
        let share: Int = years < 17 ? 80 : 90
        let full: Double = Double(PayMath.roundedCents(smic)) / 100
        let least: Double = Double(PayMath.roundedCents(smic * Decimal(share) / 100)) / 100
        return reply("Au moins \(cents(least)) brut de l'heure, soit \(share) % du SMIC.", "Après six mois dans le même métier, c'est le SMIC entier : \(cents(full)). À vérifier", sheet: "F2300")
    }

    /// « Combien d'impôt sur 500 € ? » : jamais lu comme une somme à gagner.
    private func taxOn() -> AskAnswer? {
        guard has("impot"), words.contains("sur"), words.contains("euros") || words.contains("euro") || folded.contains("€"), words.contains("combien") || has("pay") else { return nil }
        return reply("Rien tant que tu restes sous le seuil étudiant.", "Il se compte sur l'année, pas sur une paie. À vérifier", "tax_threshold")
    }

    /// « Que dire à un entretien ? », « je veux un job ».
    private func hiring() -> AskAnswer? {
        if says("entretien"), has("dire", "prepar", "question", "habill", "repond", "stress", "reuss"), !has("licenci", "annuel", "vire") {
            return reply("Entraîne-toi sur les questions qui reviennent, en cartes.", nil, "interview_prep")
        }
        // « Je veux bosser à Noël », « je veux bosser dimanche » : déjà un taf, tu te proposes.
        if says("je veux bosser", "je veux travailler", "j aimerais bosser"), !facts.contracts.isEmpty, has("noel", "ferie", "nouvel an") || words.contains(where: { DonneesText.weekdays.contains($0) }) {
            return AskAnswer(text: "Propose-toi, le message est prêt.", basis: nil, understood: true, moduleID: "work_messages", message: .moreHours)
        }
        guard words.count <= 8, says("je veux un job", "je veux un taf", "je cherche un taf", "je cherche du taf", "je cherche du travail", "je veux un travail", "je veux bosser", "je veux trouver un taf", "comment trouver un taf", "comment trouver un job", "comment trouver du travail") else { return nil }
        return reply("Note chaque candidature, je te dis quand relancer.", nil, "job_hunt")
    }

    private func letter() -> AskAnswer? {
        guard says("lettre de motivation", "lettre de motiv", "mail de motivation") else { return nil }
        return reply("Trois idées : le poste, ce que t'as déjà fait, tes jours libres.", "Tes heures et tes missions sont déjà comptées.", "experience_log")
    }

    /// « Combien me coûte une heure de retard ? » : au plus, ce temps-là.
    private func lateCost() -> AskAnswer? {
        guard has("retard"), has("coute", "perd", "enlev", "retir"), words.contains("combien") || words.contains("peut") || words.contains("peuvent"), !words.contains("prix"),
              let rate = facts.contract(on: now, calendar: calendar).flatMap({ facts.hourlyGross(on: now, contract: $0) }) else { return nil }
        var minutes: Int = 60
        if let found = DonneesText.matches("(\\d{1,3}) ?(?:min|mn|minutes?)\\b", in: folded).first, let value = Int(found[1]) { minutes = value }
        else if let found = DonneesText.matches("(\\d{1,2}) ?(?:h|heures?)\\b", in: folded).first, let value = Int(found[1]) { minutes = value * 60 }
        else if says("quart d heure") { minutes = 15 } else if says("demi heure") { minutes = 30 }
        return reply("\(Formatting.duration(minutes: minutes)) : \(cents(rate * Double(minutes) / 60)) brut, pas plus.", "Une amende en plus est interdite. À vérifier", "delay_log",
                     law: ContratSource(title: "article L1331-2", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000006901446"))
    }

    /// « Je peux enchaîner 23h et 7h ? » : le repos entre les deux.
    private func gapAllowed() -> AskAnswer? {
        guard has("enchain", "dors", "dormir", "repos"), let found = DonneesText.matches("(\\d{1,2}) ?h ?(\\d{2})?\\b.* (\\d{1,2}) ?h ?(\\d{2})?\\b", in: folded).first,
              let end = Int(found[1]), let start = Int(found[3]), end < 24, start < 24, end >= 17 || end <= 5, (4...14).contains(start) else { return nil }
        let from: Int = end * 60 + (Int(found[2]) ?? 0)
        let to: Int = start * 60 + (Int(found[4]) ?? 0)
        let gap: Int = (to - from + 24 * 60) % (24 * 60)
        guard gap > 0, gap <= 16 * 60 else { return nil }
        let length: String = Formatting.duration(minutes: gap)
        if says("combien de temps") { return reply("\(length) entre les deux, trajet et préparation compris.", nil, "short_night") }
        let years: Int = birth.map { ContratAge.age(birth: $0, on: now, calendar: calendar) } ?? 18
        let least: Int = years < 16 ? 14 : (years < 18 ? 12 : 11)
        return reply(gap >= least * 60 ? "Oui : \(length) de repos, il en faut \(least)." : "Non : \(length) de repos, il en faut \(least).",
                     "Des accords prévoient parfois moins. À vérifier", "short_night", sheet: "F990")
    }

    /// « Mon contrat passe à 15h », « je change de taf » : ça se note dans le contrat, à sa date.
    private func newTerms() -> AskAnswer? {
        if says("mon contrat passe", "mon contrat est passe", "mon contrat va passer"), has("heure") || folded.range(of: "\\d ?h\\b", options: .regularExpression) != nil, !words.contains("combien"), !words.contains("si") {
            var answer: AskAnswer = reply("Change-le dans ton contrat, avec sa date.")
            answer.page = .employment
            return answer
        }
        guard folded == "je change de taf" || folded == "je change de job" || folded == "je change de travail" else { return nil }
        return reply("Finis le premier proprement, puis ajoute le nouveau contrat.", nil, "leaving_job")
    }

    /// « Je pars plus tôt aujourd'hui », « une heure de plus ce soir » : il manque l'heure.
    private func leaving() -> AskAnswer? {
        let isEarly: Bool = says("je pars plus tot", "je pars en avance", "je finis plus tot", "je finis en avance", "on me libere plus tot")
        let isLate: Bool = says("je fais une heure de plus", "je reste plus tard", "je finis plus tard", "je reste une heure de plus", "on me garde plus tard")
        guard isEarly || isLate, !words.contains("veut"), !words.contains("veulent"), !words.contains("si"), !words.contains("peux"), !words.contains("combien"), !words.contains(where: { $0.first?.isNumber == true }) else { return nil }
        return reply("À quelle heure ? Dis « je finis à \(isEarly ? "16h" : "21h") ».")
    }

    /// « Annule ma pause ».
    private func cancelPause() -> AskAnswer? {
        guard ["annule ma pause", "enleve ma pause", "supprime ma pause", "retire ma pause"].contains(folded) else { return nil }
        return reply("Tes pauses se corrigent ici.", nil, "breaks")
    }

    /// « C'est quoi ma période de paie ? »
    private func payPeriod() -> AskAnswer? {
        guard says("periode de paie", "periode de paye"), !words.contains("combien") else { return nil }
        return reply("Elle se règle ici, ou dis « ma paie va du 21 au 20 ».", nil, "pay_period")
    }

    /// « C'est quoi mon objectif ? »
    private func goals() -> AskAnswer? {
        guard folded.hasSuffix("mon objectif") || folded.hasSuffix("mes objectifs"), words.count <= 6 else { return nil }
        return reply("Tes objectifs et leurs dates sont là.", nil, "savings")
    }

    /// « Quel temps pour aller au taf ? » : le trajet, pas la météo.
    private func roadTime() -> AskAnswer? {
        guard says("pour aller au taf", "pour aller au travail", "pour aller bosser", "pour aller au boulot"), says("quel temps", "ca prend combien") else { return nil }
        return reply("Tes trajets et leurs vrais temps sont là.", nil, "travel_calibration")
    }

    /// « Je veux économiser 200 € pour mars ».
    private func saving() -> AskAnswer? {
        guard has("econom", "epargn") || says("mettre de cote"), words.contains("veux") || words.contains("voudrais") || words.contains("dois") || words.contains("objectif"), words.contains(where: { Int($0) != nil }), !words.contains("combien") else { return nil }
        return reply("Pose-le dans Épargne, je te donne la date.", nil, "savings")
    }

    /// « J'ai donné 20 € à Tom » : prêté, ou rendu ?
    private func given() -> AskAnswer? {
        guard let found = DonneesText.matches("\\b(?:donne|file|note) (\\d{1,4}) ?(?:€|e|euros?|balles)? ?a (?!manger|la|ma|mon|un|une)([a-z]{2,20})$", in: folded.replacingOccurrences(of: "€", with: " €")).first, found.count > 2 else { return nil }
        let name: String = DonneesText.capitalized(found[2])
        return reply("Prêté ou rendu ? Dis « \(name) me doit \(found[1]) » ou « j'ai rendu \(found[1]) à \(name) ».", nil, "debts")
    }

    /// « Je finis à quelle heure le dernier jour de la semaine ? »
    private func lastDayOfWeek() -> AskAnswer? {
        guard says("dernier jour de la semaine", "dernier jour de taf de la semaine"), has("fini", "termin", "quel") else { return nil }
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        guard let last = facts.shifts.filter({ $0.activity == .work && $0.start >= week.start && $0.start < week.end }).max(by: { $0.end < $1.end }) else { return reply("Aucun taf cette semaine.", "D'après ton planning dans l'app.") }
        return reply("À \(Formatting.clock(last.end, calendar: calendar)), \(DonneesText.day(last.start, calendar: calendar)).", "D'après ton planning dans l'app.")
    }
}
