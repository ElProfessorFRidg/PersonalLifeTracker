import Foundation

/// Quelqu'un dit en une phrase : un contact du taf, un collègue, une boîte où t'as postulé. Pur.
enum PersonWish: Equatable {
    /// `name` vide : « le numéro de mon chef c'est 06… », celui qu'on connaît déjà.
    case contact(name: String, phone: String, role: String)
    case teammate(String)
    /// `daysAgo` : « j'ai postulé hier ».
    case applied(String, daysAgo: Int)

    private static let phone: String = "((?:\\+33\\s?|0)[1-9](?:[\\s.-]?\\d{2}){4})"
    private static let person: String = "(\\p{L}[\\p{L}'-]+(?: \\p{Lu}[\\p{L}'-]+)?)"
    private static let boss: String = "(?:chef|cheffe|patron|patronne|boss|manager|manageuse|responsable|g[ée]rante?|directeur|directrice)"
    private static let peer: String = "(?:coll[èe]gue|bin[ôo]me)"
    private static let rh: String = "(?:rh|drh)"
    private static let shop: String = "(?:taf|boulot|travail|magasin|resto|restaurant|bureau|accueil)"
    /// Ce qui suit « s'appelle » sans être un prénom.
    private static let notNames: Set<String> = ["comment", "pas", "plus", "quoi", "qui", "bien", "quand", "encore", "toujours", "moi", "toi", "lui", "elle", "nul", "relou", "sympa", "gentil", "malade", "absent",
                                                "chef", "taf", "boulot", "maman", "papa", "pourquoi", "combien", "un", "une", "le", "la", "les", "que", "personne", "quelqu'un", "spontanee", "envoyee", "nouveau", "nouvelle"]

    static func read(_ typed: String) -> PersonWish? {
        let text: String = typed.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
        if text.contains("?") || text.count > 90 || text.contains("\n") { return nil }
        return called(text) ?? number(text) ?? mate(text) ?? application(text)
    }

    /// « Mon chef s'appelle Karim », avec ou sans son numéro derrière.
    private static func called(_ text: String) -> PersonWish? {
        let who: String = "(?i:mon|ma|le|la|notre|mon nouveau|ma nouvelle) ((?i:\(boss)|\(peer)|\(rh)))"
        let tail: String = "(?:,? (?i:son )?(?i:num[ée]ro|tel|t[ée]l[ée]phone)?\\s*(?i:c'est |est )?\\s*:?\\s*\(phone))?$"
        // « C'est » tout seul demande une majuscule : « mon chef est malade » ne présente personne.
        for link in ["(?i:s'appell?e|se nomme) \(person)", "(?i:c'est|est) (?=\\p{Lu})\(person)"] {
            guard let m = groups("^\(who) \(link)\(tail)", text), let name = cleaned(m[2]) else { continue }
            return .contact(name: name, phone: spaced(m[3]), role: role(m[1]))
        }
        return nil
    }

    /// « Le numéro de Karim c'est 06 12 34 56 78 », « Karim 0612345678 ».
    private static func number(_ text: String) -> PersonWish? {
        let ask: String = "(?i:note |ajoute )?(?i:le |son )?(?i:num[ée]ro|num|tel|t[ée]l|t[ée]l[ée]phone)\\s*(?i:de |du |d')(?i:mon |ma |la |le |l')?"
        let link: String = "\\s*(?i::|c'est|est|,)?\\s*:?\\s*"
        let some: String = "((?i:\(boss)|\(peer)|\(rh)|\(shop)))"
        if let m = groups("^\(ask)\(some)\(link)\(phone)$", text) ?? groups("^(?i:mon |ma |la |le |l')?\(some)\(link)\(phone)$", text) {
            let isShop: Bool = m[1].range(of: "^(?i:\(shop))$", options: .regularExpression) != nil
            return .contact(name: isShop ? "Le \(m[1].lowercased())" : "", phone: spaced(m[2]), role: isShop ? "Autre" : role(m[1]))
        }
        guard let m = groups("^\(ask)\(person)\(link)\(phone)$", text) ?? groups("^(?=\\p{Lu})\(person)\(link)\(phone)$", text), let name = cleaned(m[1]) else { return nil }
        return .contact(name: name, phone: spaced(m[2]), role: "Collègue")
    }

    /// « Ajoute Tom à l'équipe », « Léa bosse avec moi ». Un jour derrière est une question sur le planning.
    private static func mate(_ text: String) -> PersonWish? {
        let team: String = "(?i:à|a|dans) (?i:l'|mon |notre )(?i:[ée]quipe)"
        for pattern in ["^(?i:ajoute|rajoute|mets) \(person) \(team)$", "^\(person) (?i:est) \(team)$", "^\(person) (?i:bosse|travaille|taffe) (?i:avec moi)$",
                        "^\(person) (?i:est|c'est) (?i:un|une|mon|ma) (?i:nouveau |nouvelle )?(?i:\(peer))$"] {
            if let m = groups(pattern, text), let name = cleaned(m[1]) { return .teammate(name) }
        }
        return nil
    }

    /// « J'ai postulé chez Fnac hier », « CV déposé chez Zara ».
    private static func application(_ text: String) -> PersonWish? {
        let deed: String = "(?i:(?:j'ai |je viens de )?(?:postul[ée]r?|candidat[ée]r?)|(?:j'ai )?(?:envoy[ée]|d[ée]pos[ée]|laiss[ée]) (?:mon |un |ma |une )?(?:cv|candidature)|(?:cv|candidature) (?:envoy[ée]e?|d[ée]pos[ée]e?|laiss[ée]e?)|candidature)"
        let place: String = "(?i:chez|à|a|au|aux|pour|dans)(?: (?i:la|le|les|l'))? ?"
        guard let m = groups("^\(deed) \(place)([\\p{L}\\d][\\p{L}\\d'&. -]{1,32}?)(?: (?i:(hier|aujourd'hui|ce matin|tout à l'heure|avant-hier)))?$", text) else { return nil }
        let name: String = m[1].trimmingCharacters(in: .whitespaces)
        if notNames.contains(DonneesText.fold(name)) || DonneesText.hasStem(DonneesText.words(name), ["job", "boulot", "taf", "poste", "stage", "alternance", "emploi", "offre", "endroit"]) { return nil }
        let when: String = DonneesText.fold(m[2])
        return .applied(name.prefix(1).uppercased() + name.dropFirst(), daysAgo: when == "hier" ? 1 : (when.hasPrefix("avant") ? 2 : 0))
    }

    // MARK: Ranger

    /// Le même contact est complété, jamais doublé. Sans nom, celui de ce rôle s'il est seul.
    static func adding(_ contacts: [CTContact], name: String, phone: String, role: String, employerID: UUID?) -> [CTContact] {
        var result: [CTContact] = contacts
        let sameRole: [Int] = contacts.indices.filter { contacts[$0].role == role }
        let known: Int? = name.isEmpty ? (sameRole.count == 1 ? sameRole.first : nil)
            : contacts.firstIndex { FieldHints.isSame($0.name, name) } ?? sameRole.first { contacts[$0].name == role }
        guard let index = known else {
            result.append(CTContact(name: name.isEmpty ? role : name, role: role, phone: phone, employerID: employerID))
            return result
        }
        if !name.isEmpty { result[index].name = name }
        if !phone.isEmpty { result[index].phone = phone }
        return result
    }

    // MARK: Petits outils

    private static func role(_ word: String) -> String {
        if word.range(of: "^(?i:\(peer))$", options: .regularExpression) != nil { return "Collègue" }
        return word.range(of: "^(?i:\(rh))$", options: .regularExpression) != nil ? "RH" : "Responsable"
    }

    private static func cleaned(_ name: String) -> String? {
        let plain: String = DonneesText.fold(name)
        let first: String = String(plain.split(separator: " ").first ?? "")
        if notNames.contains(first) || DonneesText.weekdays.contains(first) || DonneesText.months.contains(where: { DonneesText.fold($0) == first }) { return nil }
        return FirstName.cleaned(name)
    }

    /// « 0612345678 » se lit « 06 12 34 56 78 ».
    private static func spaced(_ number: String) -> String {
        var digits: String = number.filter { $0.isNumber }
        if number.hasPrefix("+33") { digits = "0" + digits.dropFirst(2) }
        guard digits.count == 10 else { return number.trimmingCharacters(in: .whitespaces) }
        return stride(from: 0, to: 10, by: 2).map { (at: Int) -> String in String(Array(digits)[at..<(at + 2)]) }.joined(separator: " ")
    }

    private static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { (index: Int) -> String in Range(match.range(at: index), in: text).map { String(text[$0]) } ?? "" }
    }
}
