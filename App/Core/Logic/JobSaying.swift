import Foundation

/// « Virement reçu 612,40 », « je gagne 12,50 de l'heure », « code du casier 4512 » : trois choses du taf qui se notent d'une phrase. Pur.
enum JobSaying {
    // MARK: La paie reçue

    private static let payWords: Set<String> = ["paie", "paye", "salaire", "virement"]
    private static let payDeeds: Set<String> = ["recu", "recue", "touche", "tombe", "tombee", "arrive", "arrivee", "verse", "versee", "vire", "viree"]

    /// « Ma paie tombe le 5 », « je suis payé en fin de mois » : le jour du virement. 0 : le dernier du mois.
    static func payDay(_ text: String) -> Int? {
        let who: String = "(?:je suis |on est |t'es )?(?:toujours )?paye(?:e|es|s)?|(?:ma |la |le |mon )?(?:paie|paye|salaire|virement)(?: du taf)? (?:tombe|arrive|est verse|est versee|passe|vient)"
        let day: String = "(?:le (\\d{1,2})(?:er)?|le (dernier jour|dernier)|(?:a la |en )?(fin))"
        guard let found = DonneesText.matches("^(?:\(who)) (?:toujours |chaque mois |tous les mois )?\(day)(?: du mois(?: suivant| d'apres)?| de chaque mois| de mois| chaque mois| tous les mois)?$", in: text).first else { return nil }
        guard found.count > 1, let number = Int(found[1]) else { return 0 }
        return (1...31).contains(number) ? (number == 31 ? 0 : number) : nil
    }

    /// Un seul montant, dit avec « paie », « salaire », « virement », ou « j'ai touché … ce mois ».
    static func paid(_ text: String) -> Int? {
        if let whole = plainPay(text) { return whole }
        // « 432 € de paie ».
        if let found = DonneesText.matches("^(\\d{2,5}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles) de (?:paie|paye|salaire)$", in: text).first, found.count > 1, let cents = ArgentParse.cents(found[1]), cents >= 2_000 { return cents }
        let words: [String] = DonneesText.words(text)
        let set: Set<String> = Set(words)
        // « Paie 620 € » : le mot et le montant, rien d'autre. « Paie 2027 » parle d'une année.
        let isLabel: Bool = words.count <= 4 && payWords.contains(words.first ?? "") && words.dropFirst().allSatisfy { (word: String) -> Bool in ["de", "euros", "euro", "e", "balles"].contains(word) || Int(word) != nil }
            && DonneesText.matches("\\b20[2-3]\\d\\b(?! ?(?:€|e))", in: text).isEmpty
        guard words.count <= 12, isLabel || !set.isDisjoint(with: payDeeds), set.isDisjoint(with: ["pourboire", "pourboires", "tips", "tip", "heure", "avance", "acompte", "pas", "prime", "manque", "manquent", "manquait", "moins"]) else { return nil }
        // « J'ai touché 612 euros », et rien d'autre.
        let isBareTouch: Bool = words.allSatisfy { (word: String) -> Bool in ["j", "ai", "touche", "euros", "euro", "balles", "€"].contains(word) || word.contains { $0.isNumber } }
        guard !set.isDisjoint(with: payWords) || set.contains("touche") && (set.contains("mois") || set.contains("taf") || isBareTouch) else { return nil }
        let found: [[String]] = DonneesText.matches("(?<![\\d.,])(\\d{1,2} \\d{3}|\\d{2,5})(?:[.,](\\d{1,2}))?(?![\\d.,/h])", in: text)
        guard found.count == 1, let cents = ArgentParse.cents(found[0][0].replacingOccurrences(of: " ", with: "")), (2_000...1_500_000).contains(cents) else { return nil }
        return cents
    }

    /// « J'ai reçu 480 € », « on m'a payé 480 euros » : une grosse somme, et rien d'autre.
    private static func plainPay(_ text: String) -> Int? {
        let line: String = DonneesText.fold(text).replacingOccurrences(of: "\u{2019}", with: "'")
        let deed: String = "j'ai recu|j'ai ete payee?|je viens d'etre payee?|on m'a (?:paye|vire|verse)|ils m'ont (?:paye|vire|verse)|ma (?:paie|paye) (?:est|etait) de|ma (?:paie|paye) c'est"
        guard let found = DonneesText.matches("^(?:\(deed))(?: de| a)? (\\d{1,2} \\d{3}|\\d{3,4})(?:[.,](\\d{1,2}))? ?(?:€|e|euros?|balles)(?: ce mois(?:-| )?(?:ci)?)?$", in: line).first, found.count > 1 else { return nil }
        let whole: Int = (Int(found[1].replacingOccurrences(of: " ", with: "")) ?? 0) * 100
        let decimals: String = found.count > 2 ? found[2] : ""
        return whole < 10_000 ? nil : whole + (decimals.count == 1 ? (Int(decimals) ?? 0) * 10 : (Int(decimals) ?? 0))
    }

    /// Le mois que cette paie règle : ta date de paie, sinon le mois d'avant jusqu'au 15.
    static func paidMonth(rule: ArgentPayDayRule?, now: Date, calendar: Calendar) -> Date {
        guard let rule = rule else {
            let month: Date = ArgentPeriod.monthStart(now, calendar: calendar)
            return calendar.component(.day, from: now) <= 15 ? ArgentPeriod.addMonths(-1, to: month, calendar: calendar) : month
        }
        let next = ArgentPayDay.next(after: now, rule: rule, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        // Deux jours d'avance : le virement arrive parfois avant la date.
        let days: Int = calendar.dateComponents([.day], from: today, to: next.date).day ?? 0
        return days <= 2 ? next.closingMonth : ArgentPeriod.addMonths(-1, to: next.closingMonth, calendar: calendar)
    }

    // MARK: Le taux

    /// Le brut de l'heure. Un net ne se note pas : le taux du contrat est en brut.
    static func hourly(_ text: String) -> Int? {
        if DonneesText.words(text).contains("net") { return nil }
        let amount: String = "(\\d{1,3}(?:[.,]\\d{1,2})?)"
        // « Je suis payé 12,80 » : avec des centimes, c'est un taux.
        let patterns: [String] = ["^(?:(?:je suis|on m'a|ils m'ont|j'ai ete) )?(?:augmentee?|(?:mon |une )?augmentation(?: :)?) a \(amount) ?(?:€|e|euros?)?(?: brut)?(?: ?(?:de l'|par |/ ?|l')(?:h|heure))?$", "^(?:je suis |on m'a |ils m'ont |j'ai ete )?augmentee? \(amount) ?(?:€|e|euros?)(?: brut)?(?: ?(?:de l'|par |/ ?|l')(?:h|heure))?$", "^je suis payee?(?: a)? (\\d{1,2}[.,]\\d{1,2}) ?(?:€|e|euros?)?(?: brut)?$", "\(amount) ?(?:€|e|euros?)? ?(?:brut )?(?:de l'|par |/ ?|l')(?:h|heure)(?: maintenant| desormais)?$", "^(?:mon )?(?:nouveau )?taux(?: horaire)?(?: brut)?(?: est| c'est| passe| est passe)?(?: a| de| :|:)? ?\(amount) ?(?:€|e|euros?)?(?: brut)?$"]
        for pattern in patterns {
            if let found = DonneesText.matches(pattern, in: text).first, found.count > 1, let cents = ArgentParse.cents(found[1]) { return (300...10_000).contains(cents) ? cents : nil }
        }
        return nil
    }

    // MARK: Le terme du contrat

    /// « Mon contrat finit le 28 février », « mon CDD est prolongé jusqu'au 31 mars » : la date, si ton contrat peut en avoir une. Un CDI n'a pas de terme.
    static func contractEnd(_ text: String, contract: ContractFact?, now: Date, calendar: Calendar) -> Date? {
        guard let contract = contract, contract.kind != .cdi, !text.contains("?") else { return nil }
        let job: String = "(?:mon |ma |le |la |ce |cette )?(?:contrat|cdd|stage|interim|mission|alternance|saison)"
        let ends: String = "(?:(?:se |s')?(?:finit|fini|termine|arrete|finira|terminera|arretera)|prend fin|va jusqu|court jusqu|est jusqu|dure jusqu|jusqu)"
        let longer: String = "(?:a ete |est |va etre )?(?:prolongee?|renouvelee?|reconduite?|rallongee?)(?: jusqu)?"
        let patterns: [String] = ["^\(job) (?:\(ends)|\(longer))\\b ?'?(?:a |au |le |du |l')*(.{3,20})$",
                                  "^(?:c'est )?mon dernier jour(?: de taf| de boulot| au taf| de contrat)?(?: c'est| est| sera| tombe)? ?(?:le |l')?(.{3,20})$",
                                  "^(?:on m'a |ils m'ont |j'ai ete |je suis )?(?:prolongee?|renouvelee?|prolonge mon contrat|renouvele mon contrat|prolonge mon cdd|renouvele mon cdd)(?: jusqu)?'?(?:a |au |le )*(.{3,20})$"]
        let folded: String = DonneesText.fold(text).replacingOccurrences(of: "\u{2019}", with: "'")
        for pattern in patterns {
            guard let found = DonneesText.matches(pattern, in: folded).first, found.count > 1 else { continue }
            let said: String = found[1].trimmingCharacters(in: .whitespaces)
            // Un jour et son mois, rien d'autre : « finit vendredi » ou « finit le 28 » restent à préciser.
            let month: String = "(?:" + DonneesText.months.map { DonneesText.fold($0) }.joined(separator: "|") + ")"
            guard let date = DonneesText.matches("^(\\d{1,2})(?:er)?(?:/(\\d{1,2})| (\(month)))(?:[/ ](\\d{2,4}))?$", in: said).first, let day = Int(date[1]) else { return nil }
            let number: Int? = Int(date[2]) ?? DonneesText.months.firstIndex { DonneesText.fold($0) == date[3] }.map { $0 + 1 }
            guard let number = number, (1...12).contains(number), (1...31).contains(day) else { return nil }
            let today: Date = calendar.startOfDay(for: now)
            var year: Int = Int(date[4]).map { $0 < 100 ? 2000 + $0 : $0 } ?? calendar.component(.year, from: now)
            var end: Date? = calendar.date(from: DateComponents(year: year, month: number, day: day))
            // Sans année, la prochaine : « finit le 28 février », dit en juin, est l'an prochain.
            if date[4].isEmpty, let early = end, early < today {
                // Fini il y a peu : c'est du passé, pas l'an prochain.
                if today.timeIntervalSince(early) < 60 * 86_400 { return nil }
                year += 1
                end = calendar.date(from: DateComponents(year: year, month: number, day: day))
            }
            guard let end = end, calendar.component(.day, from: end) == day, end >= today, end > contract.start, year <= calendar.component(.year, from: now) + 3 else { return nil }
            return end
        }
        return nil
    }

    // MARK: Un code

    /// « Note que Karim me doit 2h » : ce qui suit « note que ».
    static func afterNote(_ query: String) -> String? {
        let text: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains("?"), let found = DonneesText.matches("(?i)^(?:note|noter|retiens|souviens-toi) (?:bien )?(?:que |qu['’])(.{6,80})$", in: text).first, found.count > 1 else { return nil }
        return found[1].trimmingCharacters(in: .whitespaces)
    }

    /// « Code du casier 4512 » : un mémo du taf.
    static func memo(_ query: String) -> String? {
        let text: String = query.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "^(?:note|noter|ajoute)\\s*:?\\s+(?:le\\s+|la\\s+|que\\s+)?", with: "", options: [.regularExpression, .caseInsensitive])
        if let found = wifi(text) { return found }
        // « Mémo pour le taf : prendre mon badge » : c'est demandé, le reste se garde tel quel.
        if let found = DonneesText.matches("(?i)^(?:m[ée]mo|pense[- ]b[êe]te)\\s*:?\\s+(?:pour (?:le|la|mon|ma) (?:magasin|taf|boulot|travail|boite)\\s*:?\\s+)?(?!de |du |des )(.{3,80})$", in: text).first, found.count > 1, !text.contains("?") {
            return DonneesText.capitalized(found[1].trimmingCharacters(in: .whitespaces))
        }
        // « Mon matricule c'est 88123 », « mon numéro de badge est 4512 ».
        if let found = DonneesText.matches("(?i)^(?:mon |le )?((?:num[ée]ro (?:de |du )?)?(?:badge|matricule|salari[ée]|vestiaire|identifiant))(?: du taf| salari[ée])?\\s*(?:c['’]est|est|:)?\\s+(?:le )?([a-z]{0,3}\\d{3,10})$", in: text).first, found.count > 2 {
            return DonneesText.capitalized(found[1]) + " " + found[2]
        }
        // « Idée cadeau pour maman : écharpe » se garde telle quelle.
        if !text.contains("?"), DonneesText.matches("(?i)^id[ée]e(?:s)? (?:de |pour |cadeaux? |resto |film |s[ée]rie |:).{4,70}$", in: text).count == 1 { return DonneesText.capitalized(text) }
        let words: [String] = DonneesText.words(text)
        let set: Set<String> = Set(words)
        guard words.count >= 2, words.count <= 9, text.count <= 80, !set.isDisjoint(with: ["code", "digicode", "casier", "cadenas", "alarme"]),
              set.isDisjoint(with: ["promo", "postal", "route", "reduction", "heure", "mets", "sonne", "combien"]), !text.contains("€"), !text.contains("?"), !text.contains("="),
              DonneesText.matches(set.contains("casier") && !set.contains("code") ? "(?i)\\b[a-z]?\\d{1,8}[a-z]?\\b" : "(?i)\\b[a-z]?\\d{3,8}[a-z]?\\b", in: text).count == 1 else { return nil }
        return DonneesText.capitalized(text)
    }

    /// « Wifi du taf : azerty12 » : après les deux-points, le mot de passe reste tel quel.
    private static func wifi(_ text: String) -> String? {
        // « Le wifi du taf c'est azerty12 » : comme avec deux-points.
        let text: String = text.replacingOccurrences(of: "(?i)^((?:le )?(?:code |mot de passe )?(?:du )?wi-?fi [\\p{L}' ]{0,30}?)\\s*\\b(?:c['’]est|est)\\s+(?!quoi|quel|lequel|combien|nul|mort|lent)(?=\\S{4,40}$)", with: "$1 : ", options: .regularExpression)
        guard let colon = text.firstIndex(of: ":") else {
            // « Wifi du taf azerty12 » : le dernier mot mêle lettres et chiffres, c'est le mot de passe.
            guard !text.contains("?"), text.count <= 80,
                  DonneesText.matches("(?i)^(?:le )?(?:code |mot de passe )?(?:du )?wi-?fi (?:du |de la |de l'|au )?[\\p{L} ]{2,30} (?=\\S*\\d)(?=\\S*\\p{L})(?!\\d{1,2}h\\d{0,2}$)\\S{6,40}$", in: text).count == 1 else { return nil }
            return DonneesText.capitalized(text)
        }
        let name: [String] = DonneesText.words(String(text[..<colon]))
        let secret: String = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard name.count <= 7, !Set(name).isDisjoint(with: ["wifi", "wi"]), secret.count >= 4, text.count <= 80, !text.contains("?") else { return nil }
        return DonneesText.capitalized(text)
    }

    /// Le lieu du mémo : là où tu bosses.
    static func memoPlace(_ facts: AppFacts) -> UUID? {
        let work: [PlaceFact] = facts.places.filter { $0.type == .taf }
        if let here = facts.running?.placeID, work.contains(where: { $0.id == here }) { return here }
        return work.first?.id
    }

    // MARK: Oublié de pointer

    private static let forgotten: [String] = ["oublie de pointer", "oublie de badger", "oublie de lancer", "oublie de demarrer", "oublie de noter mes heures", "oublie mon pointage", "pas pointe"]

    static func isForgotten(_ query: String) -> Bool {
        let text: String = DonneesText.words(query).joined(separator: " ")
        return !query.contains("?") && forgotten.contains { text.contains($0) }
    }

    /// Ce qui est dit après l'oubli : « hier 14h 18h ».
    static func afterForgotten(_ query: String) -> String? {
        let plain: String = query.replacingOccurrences(of: "\u{2019}", with: "'")
        guard let said = plain.range(of: "(?:oubli[ée]|omis|pas) (?:de |mon |de mon )?(?:pointer|badger|lancer|d[ée]marrer|noter mes heures|pointage|point[ée])", options: [.regularExpression, .caseInsensitive]) else { return nil }
        let rest: String = plain[said.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;"))
        return rest.isEmpty ? nil : rest
    }

    /// Le dernier créneau de taf fini, resté sans heures notées depuis une semaine.
    static func forgottenShift(_ facts: AppFacts, now: Date, calendar: Calendar) -> ShiftFact? {
        let from: Date = now.addingTimeInterval(-7 * 86_400)
        let ended: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work && $0.end <= now && $0.start >= from }
        return ended.sorted { $0.start > $1.start }.first { (shift: ShiftFact) -> Bool in
            !facts.sessions.contains { $0.start < shift.end && ($0.end ?? now) > shift.start }
        }
    }
}
