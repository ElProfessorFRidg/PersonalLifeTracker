import Foundation

/// Ce que d'autres fonctions gardent déjà et que « Demande-moi » lit : échanges, temps en plus, seuil fiscal de l'année.
struct AskKeptData {
    /// Nil : la fonction est éteinte.
    var swaps: [EchSwap]? = nil
    var extra: [CTExtraEntry] = []
    /// Tes retards notés, le dernier d'abord.
    var delays: [QuoDelay] = []
    /// Ce que tu as gagné cette année et le seuil étudiant, en centimes. Calculé seulement si la question le demande.
    var tax: (() -> (income: Int, threshold: Int)?)? = nil
    /// Net attendu, en centimes, sur les jours sans planning de la période : le même calcul que Fin de mois.
    var usualNet: ((AppFacts, DateInterval) -> Int)? = nil
    /// Le net reçu d'un mois fini, fiche ou montant noté.
    var received: ((DateInterval) -> Int?)? = nil
}

/// Les réponses sur ces données. Pur.
struct AskKept {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let blocks: [HorBlock]
    let kept: AskKeptData
    let now: Date
    let calendar: Calendar
    /// Le montant est en euros.
    let money: (Double) -> String

    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", example: String? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, example: example)
    }
    private func day(_ date: Date) -> String { return DonneesText.ordinal(DonneesText.day(date, calendar: calendar)) }

    func answer() -> AskAnswer? {
        for one in [swaps, stage, extraTime, blockedList, tax, numbers, late] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Qui me doit un créneau ? », « à qui je dois un service ? », « j'ai un échange en cours ? »
    private func swaps() -> AskAnswer? {
        guard let all = kept.swaps, !has("argent", "euro", "sous") else { return nil }
        let isShift: Bool = has("creneau", "echange", "service", "shift", "remplacement")
        let toMe: Bool = says("me doit", "me doivent", "m a pas rendu", "me rendre")
        let mine: Bool = says("je dois", "dois je", "je dois rendre")
        let open: Bool = has("echange") && (says("en cours", "mes echanges", "quels echanges") || words.contains("prevu") || words.contains("prevus"))
        guard isShift, toMe || (mine && (words.contains("qui") || words.contains("rendre") || words.contains("combien"))) || open else { return nil }
        let list: [EchSwap] = all.filter { (one: EchSwap) -> Bool in
            guard one.status.isOpen else { return false }
            return toMe ? one.direction == .took : (mine ? one.direction == .gave : true)
        }.sorted { ($0.dueDate ?? $0.date) < ($1.dueDate ?? $1.date) }
        if list.isEmpty { return reply(toMe ? "Personne te doit de créneau." : (mine ? "Tu dois aucun créneau." : "Aucun échange en cours."), nil, "shift_swaps") }
        let lines: [String] = list.prefix(3).map { (one: EchSwap) -> String in
            let length: String = Formatting.duration(minutes: one.minutes)
            let limit: String = one.dueDate.map { ", avant \(day($0))" } ?? ""
            switch one.direction {
            case .took: return "\(one.person) te doit \(length)\(limit)."
            case .gave: return "Tu dois \(length) à \(one.person)\(limit)."
            case .crossed: return "Échange croisé avec \(one.person), \(day(one.date))."
            }
        }
        return reply(lines.joined(separator: "\n"), list.count > 3 ? "Et \(list.count - 3) de plus dans Échanges." : nil, "shift_swaps")
    }

    /// « Combien de jours de stage il me reste ? » : les jours faits, puis les jours de semaine jusqu'à la fin.
    private func stage() -> AskAnswer? {
        guard words.contains("stage"), has("jour"), words.contains("combien"), !has("conge", "repos", "paye", "droit") else { return nil }
        guard let contract = InternPay.current(facts, now: now, calendar: calendar) else { return reply("Pas de stage noté.", nil, "employment") }
        let today: Date = calendar.startOfDay(for: now)
        let start: Date = calendar.startOfDay(for: contract.start)
        func isHere(_ place: UUID?) -> Bool { return contract.placeIDs.isEmpty || place.map { contract.placeIDs.contains($0) } ?? true }
        let after: Date? = contract.end.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        let done: Int = Set(facts.sessions.filter { $0.activity == .work && isHere($0.placeID) && $0.start >= start && $0.start < (after ?? Date.distantFuture) }.map { calendar.startOfDay(for: $0.start) }).count
        let doneText: String = done == 0 ? "Aucun jour noté pour l'instant." : "\(DonneesText.plural(done, "jour fait", "jours faits"))."
        guard has("rest"), !words.contains("fait") else { return reply(doneText, contract.end.map { "Fin \(day($0))." }, "internship_log") }
        guard let last = contract.end else { return reply("Ton stage n'a pas de date de fin notée.", doneText, "employment") }
        if calendar.startOfDay(for: last) < today { return reply("Il est fini depuis \(day(last)).", doneText, "internship_log") }
        var left: Int = 0
        var cursor: Date = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        while cursor <= last, left < 400 {
            if !calendar.isDateInWeekend(cursor), !HorNoticeRules.isHoliday(cursor, calendar: calendar) { left += 1 }
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? Date.distantFuture
        }
        if left == 0 { return reply("C'est ton dernier jour.", doneText, "internship_log") }
        return reply("Il te reste \(DonneesText.plural(left, "jour", "jours")), jusqu'à \(day(last)).", "Du lundi au vendredi, sans les fériés. \(doneText)", "internship_log")
    }

    /// « J'ai combien de temps en plus pas payé ? » : le briefing, l'habillage, le rangement notés.
    private func extraTime() -> AskAnswer? {
        guard !kept.extra.isEmpty, words.contains("combien"), says("temps en plus", "temps annexe", "temps annexes", "heures en plus", "heures pas payees", "heures non payees", "minutes en plus") || has("briefing", "habillage") else { return nil }
        let unpaid: Int = kept.extra.filter { $0.paid == "no" }.reduce(0) { $0 + $1.minutes }
        let all: Int = CTExtraSummary.of(kept.extra, in: FactPeriods.month(now, calendar: calendar)).total
        let month: String = all > 0 ? "\(Formatting.duration(minutes: all)) notées ce mois-ci." : "Rien de noté ce mois-ci."
        if unpaid == 0 { return reply(month, nil, "extra_time") }
        return reply("\(Formatting.duration(minutes: unpaid)) pas payées en tout.", month, "extra_time")
    }

    /// « J'ai été en retard combien de fois ? » : les retards notés ce mois-ci, puis en tout.
    private func late() -> AskAnswer? {
        guard words.contains("retard") || words.contains("retards"), words.contains("combien") || words.contains("souvent"), !has("paie", "salaire", "coute", "perd", "train", "bus", "virement"),
              !kept.delays.isEmpty, words.contains("fois") || words.contains("retards") || words.contains("souvent") else { return nil }
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let recent: Int = kept.delays.filter { month.contains($0.date) }.count
        let last: String = kept.delays.map { $0.date }.max().map { "Le dernier : \(day($0))." } ?? ""
        let total: String = kept.delays.count > recent ? " \(kept.delays.count) en tout." : ""
        return reply(recent == 0 ? "Aucun retard noté ce mois-ci." : "\(DonneesText.plural(recent, "retard noté", "retards notés")) ce mois-ci.", last + total, "delay_log")
    }

    /// « J'ai quoi de bloqué ? » : les prochaines fois.
    private func blockedList() -> AskAnswer? {
        guard has("bloqu"), !has("compte", "carte", "badge", "porte", "metro", "train", "app", "taf"), says("quoi", "quels", "quelles", "mes", "qu est ce que", "quand", "ai je") else { return nil }
        let range: DateInterval = DateInterval(start: now, end: calendar.date(byAdding: .day, value: 60, to: now) ?? now)
        let next: [(start: Date, block: HorBlock)] = blocks.compactMap { (one: HorBlock) in
            HorBlockedRules.intervals(one, in: range, calendar: calendar).filter { $0.end > now }.map { $0.start }.min().map { ($0, one) }
        }.sorted { $0.start < $1.start }
        if next.isEmpty { return reply("Rien de bloqué.", nil, "blocked_periods") }
        let lines: [String] = next.prefix(3).map { (one: (start: Date, block: HorBlock)) -> String in
            let name: String = one.block.reason.isEmpty ? DonneesText.capitalized(day(one.start)) : "\(one.block.reason) : \(day(one.start))"
            guard let from = one.block.startMinute, let to = one.block.endMinute else { return name + "." }
            return "\(name), de \(Formatting.clock(minutesFromMidnight: from)) à \(Formatting.clock(minutesFromMidnight: to))."
        }
        return reply(lines.joined(separator: "\n"), nil, "blocked_periods")
    }

    /// « Je suis imposable ? », « je peux gagner combien sans payer d'impôts ? » : tes salaires de l'année face au seuil.
    private func tax() -> AskAnswer? {
        let isAsked: Bool = words.contains("imposable") || has("impot") && (words.contains("combien") && has("gagn", "sans") || has("seuil", "depass"))
        guard isAsked, !words.contains("parents"), !words.contains("stage"), !has("apprenti", "altern") else { return nil }
        guard let found = kept.tax?(), found.threshold > 0, found.income > 0 else {
            return words.contains("imposable") ? reply("Pas tant que tu restes sous le seuil étudiant.", "Je compte tes salaires de l'année. À vérifier", "tax_threshold") : nil
        }
        let year: Int = calendar.component(.year, from: now)
        let left: Int = found.threshold - found.income
        let basis: String = "Environ \(money(Double(found.income) / 100)) gagnés en \(year), seuil étudiant \(money(Double(found.threshold) / 100)). Jusqu'à 25 ans. À vérifier"
        if left < 0 { return reply("T'es au-dessus du seuil étudiant de \(money(Double(-left) / 100)).", basis, "tax_threshold") }
        return reply("Non, il te reste \(money(Double(left) / 100)) avant le seuil étudiant.", basis, "tax_threshold")
    }

    /// « C'est quoi mon numéro de casier ? » : un mémo le remplace dès qu'il est noté (`AskMemos`).
    private func numbers() -> AskAnswer? {
        guard let word = words.first(where: { ["casier", "vestiaire", "digicode", "wifi"].contains($0) }), words.contains("quoi") || words.contains("quel") || words.contains("combien"),
              !words.contains("perdu"), !words.contains("caisse") else { return nil }
        let phrase: String = word == "casier" ? "casier 42" : (word == "wifi" ? "wifi du taf : azerty12" : "\(word) 8812")
        return reply("Pas encore noté. Dis « \(phrase) ».", nil, "place_memos", example: phrase)
    }
}
