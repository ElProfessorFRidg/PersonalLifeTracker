import Foundation

/// Ce qui se raconte plus que ça ne se demande : « je suis pas dispo mardi soir », « j'ai fait la fermeture hier », « super journée ». Pur.
struct AskSaid {
    let words: [String]
    let folded: String
    /// Tout ce qui est vu, même pas encore confirmé.
    let facts: AppFacts
    let blocks: [HorBlock]
    let hasMarks: Bool
    let now: Date
    let calendar: Calendar

    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", page: AppPage? = nil, example: String? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, page: page, example: example)
    }

    func answer() -> AskAnswer? {
        for one in [blocked, unavailable, noClass, workedThen, feeling, atSchool, holidays, marks, money] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Je suis libre mardi soir ? » alors que tu l'as bloqué. S'il y a du taf ce jour-là, la réponse habituelle le dit.
    private func blocked() -> AskAnswer? {
        guard !blocks.isEmpty, words.contains("libre") || words.contains("dispo") || words.contains("disponible"), !words.contains("pas"), !words.contains("combien"), !words.contains("quand"),
              let day = AskContext.nextDay(words, now: now, calendar: calendar) else { return nil }
        let span: DateInterval = FactPeriods.day(day, calendar: calendar)
        let hours: (from: Int, to: Int) = words.contains("soir") ? (18, 24) : (words.contains("matin") ? (0, 12) : (words.contains("aprem") || says("apres midi") ? (12, 18) : (0, 24)))
        let from: Date = calendar.date(byAdding: .hour, value: hours.from, to: span.start) ?? span.start
        let to: Date = calendar.date(byAdding: .hour, value: hours.to, to: span.start) ?? span.end
        guard !facts.shifts.contains(where: { $0.start < to && $0.end > from }),
              let hit = HorBlockedRules.blocks(blocks, touching: from, end: to, hardOnly: false, calendar: calendar).first else { return nil }
        let why: String = hit.reason.isEmpty ? "" : " : \(hit.reason)"
        let what: String = hit.isHard ? "Tu l'as bloqué" : "Tu préfères éviter"
        let when: String = DonneesText.capitalized(DonneesText.ordinal(DonneesText.day(day, calendar: calendar)))
        guard let start = hit.startMinute, let end = hit.endMinute else { return reply("\(what)\(why).", "\(when), toute la journée.", "blocked_periods") }
        return reply("\(what) de \(Formatting.clock(minutesFromMidnight: start)) à \(Formatting.clock(minutesFromMidnight: end))\(why).", "\(when). Rien d'autre de prévu.", "blocked_periods")
    }

    /// « Je suis pas dispo mardi soir » : ce que t'as déjà ce jour-là, et où le bloquer.
    private func unavailable() -> AskAnswer? {
        guard !DonneesText.hasStem(words, ["control", "examen", "malad", "neige", "greve"]), says("je suis pas dispo", "je suis pas disponible", "je suis plus dispo", "je serai pas dispo", "je peux pas bosser", "je peux pas travailler"), !says("pourquoi", "si") else { return nil }
        guard let day = AskContext.nextDay(words, now: now, calendar: calendar) else { return reply("Quel jour ? Bloque-le ici.", nil, "blocked_periods") }
        let planned: ShiftFact? = facts.shifts.first { $0.activity == .work && $0.end > now && calendar.isDate($0.start, inSameDayAs: day) }
        guard let shift = planned else { return reply("T'as pas de taf \(DonneesText.ordinal(DonneesText.day(day, calendar: calendar))). Bloque-le ici.", "D'après ton planning dans l'app.", "blocked_periods") }
        return reply("T'es prévu de \(Formatting.clock(shift.start, calendar: calendar)) à \(Formatting.clock(shift.end, calendar: calendar)). Fais-toi remplacer, le message est prêt.", "D'après ton planning dans l'app.", "shift_swaps")
    }

    /// « J'ai pas cours vendredi » : le vendredi qui vient. Rien à enlever, sinon ce serait déjà proposé.
    private func noClass() -> AskAnswer? {
        let isOff: Bool = says("pas cours", "cours annule", "cours annules", "cours saute", "cours sautent")
        guard isOff, words.count <= 7, !says("si", "hier", "quand", "quel", "quels", "pourquoi", "j avais", "combien"), !words.contains("est") || words.contains("annule") else { return nil }
        guard let day = AskContext.nextDay(words, now: now, calendar: calendar) else { return nil }
        let when: String = DonneesText.ordinal(DonneesText.day(day, calendar: calendar))
        let shifts: [ShiftFact] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }
        guard let first = shifts.first, let last = shifts.last else { return reply("Aucun cours noté \(when), et pas de taf non plus.", "D'après ton planning dans l'app.") }
        return reply("Aucun cours noté \(when). T'as taf de \(Formatting.clock(first.start, calendar: calendar)) à \(Formatting.clock(last.end, calendar: calendar)).", "D'après ton planning dans l'app.")
    }

    /// « J'ai fait la fermeture hier », « j'ai bossé dimanche alors que c'était pas prévu » : déjà noté, ou les heures à dire.
    private func workedThen() -> AskAnswer? {
        let isTold: Bool = says("j ai fait la fermeture", "j ai fait l ouverture", "j ai ferme", "j ai ouvert") || says("j ai bosse", "j ai travaille") && says("pas prevu", "pas au planning", "pas sur le planning", "imprevu")
        guard isTold, !says("combien") else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        var day: Date? = says("hier") ? calendar.date(byAdding: .day, value: -1, to: today) : (says("ce matin", "aujourd hui", "ce midi", "ce soir") ? today : nil)
        if day == nil, let index = words.compactMap({ (word: String) -> Int? in DonneesText.weekdays.firstIndex(of: word) }).first {
            day = (1...7).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.first { calendar.component(.weekday, from: $0) == index + 1 }
        }
        guard let wanted = day else { return nil }
        let when: String = calendar.isDate(wanted, inSameDayAs: today) ? "aujourd'hui" : (says("hier") ? "hier" : DonneesText.day(wanted, calendar: calendar))
        if let one = facts.sessions.last(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: wanted) }) {
            let hours: String = one.end.map { "de \(Formatting.clock(one.start, calendar: calendar)) à \(Formatting.clock($0, calendar: calendar))" } ?? "depuis \(Formatting.clock(one.start, calendar: calendar))"
            return reply("C'est noté, \(hours).")
        }
        return reply("Rien de noté \(when). De quelle heure à quelle heure ?", example: "j'ai bossé \(said(when)) de 14h à 18h")
    }

    /// « samedi 9 janvier » se dit « samedi ».
    private func said(_ when: String) -> String { return when.split(separator: " ").first.map { String($0) } ?? when }

    private func feeling() -> AskAnswer? {
        if says("je kiffe mon taf", "j adore mon taf", "j aime mon taf", "je kiffe mon boulot", "j adore mon boulot") { return reply("Ça fait plaisir. Garde-le.") }
        let isGood: Bool = says("super journee", "bonne journee aujourd hui", "trop bonne journee", "journee parfaite", "c etait calme", "c etait tranquille", "c etait bien", "ca s est bien passe")
        let isFull: Bool = says("trop de monde", "c etait blinde", "c etait plein", "le rush", "gros rush", "c etait chaud")
        guard isGood || isFull, words.count <= 6, !says("si", "quand", "combien", "note") else { return nil }
        let text: String = isGood ? "Tant mieux." : "Bien joué d'avoir tenu."
        return reply(text, example: "note : \(isGood ? "bonne journée" : "gros rush")")
    }

    /// « Je suis arrivé au lycée » : tes heures de cours se notent quand t'y es.
    private func atSchool() -> AskAnswer? {
        guard says("je suis arrive au lycee", "je suis arrivee au lycee", "je suis au lycee", "je suis en cours", "je suis plus au lycee", "je suis sorti du lycee", "je suis a la fac", "j arrive au lycee", "je sors du lycee"), words.count <= 7 else { return nil }
        if let now = facts.running, now.activity == .education { return reply("C'est noté depuis \(Formatting.clock(now.start, calendar: calendar)).") }
        let isKnown: Bool = facts.places.contains { $0.type == .cours }
        return isKnown ? reply("Ça se note tout seul quand t'y es.", nil, "", page: .places) : reply("Ajoute ton lycée dans Lieux, ça se note tout seul.", nil, "", page: .places)
    }

    private func holidays() -> AskAnswer? {
        // « Je rentre de vacances quand ? » : le dernier jour noté, puis la reprise.
        if words.contains("quand") || words.contains("quel"), says("je rentre de vacances", "je reviens de vacances", "mes vacances finissent", "mes vacances se terminent", "finissent mes vacances", "se terminent mes vacances") {
            let today: Date = calendar.startOfDay(for: now)
            guard let leave = facts.leaves.filter({ $0.isVacation && $0.endDay >= today }).min(by: { $0.startDay < $1.startDay }) else { return reply("Aucun congé noté.", nil, "leave") }
            let next: ShiftFact? = facts.shifts.first { $0.activity == .work && $0.start > leave.endDay && !calendar.isDate($0.start, inSameDayAs: leave.endDay) }
            return reply("\(DonneesText.capitalized(DonneesText.ordinal(DonneesText.day(leave.endDay, calendar: calendar)))) au soir.", next.map { "Tu reprends \(DonneesText.ordinal(DonneesText.day($0.start, calendar: calendar))) à \(Formatting.clock($0.start, calendar: calendar))." }, "leave")
        }
        // « Je pars en vacances le 13 février » : il manque la fin.
        guard says("je pars en vacances le", "je suis en vacances le", "mes vacances commencent le"), !says("quand", "combien", "si"), let month = words.last, let index = DonneesText.months.firstIndex(where: { DonneesText.fold($0) == month }) else { return nil }
        guard let day = words.compactMap({ Int($0) }).first else { return nil }
        return reply("Jusqu'à quand ?", example: day < 21 ? "vacances du \(day) au \(day + 7) \(DonneesText.months[index])" : nil)
    }

    private func marks() -> AskAnswer? {
        guard says("au prochain controle", "au prochain ds", "a la prochaine interro", "a la prochaine note"), says("faut", "dois avoir", "besoin") else { return nil }
        return hasMarks ? reply("Dans quelle matière ?", nil, "grades", example: "il me faut combien en maths pour avoir 12") : reply("Donne-moi tes notes d'abord.", nil, "grades", example: "14 en maths")
    }

    private func money() -> AskAnswer? {
        if says("j ai recu ma fiche de paie", "j ai recu ma fiche de paye", "j ai ma fiche de paie", "ma fiche de paie est arrivee"), !says("pas", "combien", "manque") { return reply("Prends-la en photo, je la compare à tes heures.", nil, "payslip_check") }
        if ["retire", "enleve", "j ai retire", "j ai pris", "reprends"].contains(where: { folded.hasPrefix($0 + " ") }), says("de l epargne", "de mon epargne", "dans mon epargne", "de cote", "dans l epargne"), words.contains(where: { Int($0) != nil }) {
            return reply("Ça se retire sur ton objectif, dans Épargne.", nil, "savings")
        }
        return nil
    }
}
