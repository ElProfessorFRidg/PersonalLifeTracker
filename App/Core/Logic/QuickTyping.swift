import Foundation

/// Ce qu'on tape vite : « jdois », « ma rendu », « ctrl maths », « ajd ». Remis au propre avant d'être lu. Pur.
enum QuickTyping {
    private static let glued: Set<String> = ["dois", "peux", "veux", "vais", "suis", "bosse", "bossais", "travaille", "commence", "finis", "fini", "gagne", "fais", "prends", "pars", "rentre", "reprends", "rends", "mets",
                                             "note", "touche", "depense", "tiens", "reste", "perds", "sais", "sors", "passe", "pose"]
    private static let gluedVowel: Set<String> = ["ai", "arrete", "arrive", "annule", "ajoute", "echange", "avais", "etais", "irai", "aurai", "oublie", "embauche"]
    private static let verbs: Set<String> = ["appeler", "acheter", "aller", "envoyer", "imprimer", "ecrire", "amener", "emmener", "annuler", "arroser", "enlever", "apporter", "avoir", "etre", "ouvrir", "eteindre", "aider", "inscrire"]
    /// « Ma rendu » : un participe après « ma », jamais un nom.
    private static let given: Set<String> = ["rendu", "rembourse", "prete", "paye", "donne", "file", "avance", "doit", "vire", "pas"]
    private static let short: [String: String] = ["jen": "j'en", "dheure": "d'heure", "dheures": "d'heures", "dy": "d'y", "jy": "j'y", "fe": "fait", "jsp": "je sais pas", "chepa": "je sais pas", "ojd": "aujourd'hui", "jvais": "je vais", "mtn": "maintenant", "jsuis": "je suis", "tjr": "toujours", "tjrs": "toujours", "dja": "déjà", "vrmt": "vraiment",
                                                  "ajd": "aujourd'hui", "auj": "aujourd'hui", "ajrd": "aujourd'hui", "ajdh": "aujourd'hui", "aujourdhui": "aujourd'hui", "ctrl": "contrôle", "controle": "contrôle", "dmn": "demain", "2main": "demain", "dem1": "demain", "2m1": "demain", "vdr": "vendredi",
                                                  "chuis": "je suis", "chui": "je suis", "jsui": "je suis", "jvai": "je vais", "jveu": "je veux", "jpeu": "je peux", "sem": "semaine", "ya": "y a", "koi": "quoi", "kan": "quand", "kand": "quand", "qd": "quand", "kel": "quelle", "kelle": "quelle", "kestu": "qu'est-ce que tu", "tt": "tout", "jme": "je me", "pk": "pourquoi", "pq": "pourquoi", "slmt": "seulement", "cb": "combien", "cmb": "combien", "cbien": "combien", "kombien": "combien", "komb": "combien", "jgagn": "je gagne", "planing": "planning", "plannig": "planning", "pannel": "planning", "conger": "congé", "samdi": "samedi", "dimanch": "dimanche",
                                                  "dm1": "demain", "d1": "demain", "repo": "repos", "anule": "annule", "anuler": "annuler", "rapel": "rappelle", "rapele": "rappelle", "rapelle": "rappelle", "malad": "malade", "slt": "salut", "jss": "je suis",
                                                  "cest": "c'est", "creno": "créneau", "crenau": "créneau", "crenaux": "créneaux", "droi": "droit", "tps": "temps", "semene": "semaine", "orer": "horaire", "orere": "horaire", "orers": "horaires",
                                                  "jfai": "je fais", "jdoi": "je dois", "apeler": "appeler", "dapeler": "d'appeler", "vien": "viens", "bcp": "beaucoup",
                                                  "semain": "semaine", "smaine": "semaine", "demin": "demain", "deman": "demain", "dmin": "demain", "heur": "heure", "eure": "heure", "eur": "heure", "comence": "commence", "comencer": "commencer", "jcomence": "je commence", "jprend": "je prends", "jpe": "je peux",
                                                  "jve": "je veux", "ve": "veux", "ferier": "férié", "feries": "fériés", "congee": "congé", "vacance": "vacances", "travaill": "travaille", "jtravail": "je travaille", "merkredi": "mercredi", "vendredie": "vendredi",
                                                  "novanbre": "novembre", "desambre": "décembre", "fevrie": "février", "orair": "horaire", "oraire": "horaire", "oraires": "horaires", "salair": "salaire", "argen": "argent",
                                                  "annul": "annule", "decal": "décale", "pri": "pris", "doive": "doivent", "pay": "paie", "arive": "arrive"]
    /// « J'ai toucher 480 » : le participe après « j'ai ».
    private static let pasts: Set<String> = ["bosser", "toucher", "travailler", "commencer", "payer", "acheter", "oublier", "manger", "pointer", "badger", "noter", "demander", "reviser", "gagner", "rater", "terminer"]

    static func fixed(_ line: String) -> String {
        let parts: [String] = asked(SpokenNumbers.short(SpokenNumbers.digits(line))).components(separatedBy: " ")
        var out: [String] = []
        for (index, part) in parts.enumerated() {
            let word: String = DonneesText.fold(part)
            let before: String = index > 0 ? DonneesText.fold(parts[index - 1]) : ""
            let after: String = index + 1 < parts.count ? DonneesText.fold(parts[index + 1]) : ""
            if let long = short[word], !(word == "cb" && index > 0), !(word == "dheure" && (before == "plus" || before == "moins")) {
                out.append(long)
            } else if word == "cb", !["en", "par", "ma", "la", "sa", "une"].contains(before), ["de", "d", "d'heure", "d'heures", "dheure", "dheures", "samedi", "dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "hier", "par"].contains(after) || ["a", "à", "fait", "fais", "gagne", "touche", "reste", "de", "coute"].contains(before) {
                // « 1 pause de cb », « j'ai fait cb samedi ». « Payé en CB » reste une carte.
                out.append("combien")
            } else if word == "fais", ["ai", "j'ai", "jai", "g"].contains(before) {
                out.append("fait")
            } else if word == "boss", ["mon", "ma", "le", "la", "au", "du"].contains(before) {
                out.append("chef")
            } else if word == "payer", before == "pas", index >= 2, ["ma", "m'a", "mont", "m'ont"].contains(DonneesText.fold(parts[index - 2])) {
                out.append("payé")
            } else if word.count >= 3, word.count <= 6, word.hasSuffix("e"), word.dropLast().allSatisfy({ $0.isASCII && $0.isNumber }), !["le", "la", "du", "au", "dans"].contains(before), !["mois", "jour", "fois", "heure", "arr", "arrondissement", "etage", "place", "rang", "anniversaire"].contains(after) {
                // « Je veux gagner 200e ». « Le 20e » est un rang.
                out.append("\(word.dropLast()) €")
            } else if word.hasPrefix("j"), glued.contains(String(word.dropFirst())) {
                out.append("je " + part.dropFirst())
            } else if word.hasPrefix("j"), gluedVowel.contains(String(word.dropFirst())) {
                out.append("j'" + part.dropFirst())
            } else if word.hasPrefix("d"), verbs.contains(String(word.dropFirst())) {
                out.append("d'" + part.dropFirst())
            } else if word == "ma", index > 0, !["de", "sur", "avec", "a", "pour", "dans", "c'est", "et", "sous", "avant", "apres", "recu", "eu", "touche", "attends", "verse", "voir"].contains(before), given.contains(after) {
                out.append("m'a")
            } else if word == "h", ["quel", "quelle", "kel", "kelle"].contains(before) {
                out.append("heure")
            } else if word == "sa", after == "va" {
                out.append("ça")
            } else if word == "pose", before == "une" {
                // « J'ai droit à une pose ».
                out.append("pause")
            } else if pasts.contains(word), ["j'ai", "jai", "ai", "g"].contains(before) {
                out.append(part.dropLast(2) + "é")
            } else if word == "pose", before == "en" || before == "ma" && after == "est" || before == "de" && index >= 2 && ["min", "minutes", "mn", "h"].contains(DonneesText.fold(parts[index - 2])) {
                // « Chui en pose », « 20 min de pose ».
                out.append("pause")
            } else if word == "pose", before == "ma", index >= 2, ["prends", "prend", "fini", "en", "pendant", "de"].contains(DonneesText.fold(parts[index - 2])) {
                // « Je prends ma pose ».
                out.append("pause")
            } else if word == "rappel", after == "moi" || index == 0 && after.count > 3 && ["er", "ir", "re"].contains(where: { after.hasSuffix($0) }) {
                out.append("rappelle")
            } else if word == "veu" || word == "peu", before == "je" {
                out.append(part + "x")
            } else if word == "met", index == 0, ["un", "une", "mon", "moi", "le", "la"].contains(after) {
                out.append("mets")
            } else if ["horaire", "heure", "devoir", "conge", "note", "creneau"].contains(word), ["mes", "tes"].contains(before) {
                out.append(part + (word == "creneau" ? "x" : "s"))
            } else if ["pointe", "rentre", "bosse", "demande"].contains(word), part.hasSuffix("é"), ["de", "pour", "a", "peux", "veux", "dois"].contains(before) {
                // « J'ai oublié de pointé », « pour rentré ».
                out.append(part.dropLast() + "er")
            } else if ["dheure", "d'heure"].contains(word), ["plus", "moins"].contains(before) {
                out.append("d'heures")
            } else if word == "ferie", ["des", "les", "de"].contains(before) {
                out.append("fériés")
            } else if ["temp", "tem"].contains(word), before == "de" || before == "le" {
                // « Combien de temp ».
                out.append("temps")
            } else if word == "oublier", ["ai", "j'ai", "jai", "g"].contains(before) {
                out.append("oublié")
            } else if word == "pa", index > 0, !after.isEmpty {
                // « Jpeu pa venir ».
                out.append("pas")
            } else if word == "moi", ["ce", "du", "par", "un"].contains(before) {
                out.append("mois")
            } else if word == "c", ["quoi", "koi", "quand", "kan", "qd", "combien", "cb", "qui", "ki", "ou", "bon", "mort"].contains(after) {
                out.append("c'est")
            } else if word == "g", !after.isEmpty, before.last?.isNumber != true {
                out.append("j'ai")
            } else {
                out.append(part)
            }
        }
        return WorkVerbs.plain(alike(out.joined(separator: " ")))
    }

    /// « Tu peux noter que j'ai dépensé 15 € », « mets-moi en congé du 8 au 12 » : la demande sans sa politesse.
    private static let polite: [(said: String, read: String)] = [
        ("^(?:est[- ]ce que )?tu (?:peux|pourrais) (?:me |m['\u{2019}])?noter que (?=j['\u{2019}]ai )", ""),
        ("^(?:est[- ]ce que )?tu (?:peux|pourrais) (?:me |m['\u{2019}])?noter que ", "note que "),
        ("^(?:mets|pose|note)[- ]moi en (?=cong[ée]|vacances)", "en "),
        ("^je suis bien (?=arriv[ée])", "je suis "),
        ("^(?:ach[eè]te|prends?)[- ](?!.*(?:cong|repos|vacance|temps|pause|nouvelle|risque|forces?\\b))(?=(?:du|de la|des|de l['\u{2019}]) ?\\p{L})", "acheter "),
        // « Resto 12e50 », « 12€50 ».
        ("\\b(\\d{1,4}) ?(?:e|€)([0-9]{2})\\b", "$1,$2 €"),
        ("\\bpour?boir(s?)\\b", "pourboire$1")
    ]

    private static func asked(_ line: String) -> String {
        for one in polite where line.range(of: "(?i)" + one.said, options: .regularExpression) != nil {
            return line.replacingOccurrences(of: "(?i)" + one.said, with: one.read, options: .regularExpression)
        }
        return line
    }

    /// La même chose dite autrement : ramenée à la phrase que l'app sait déjà lire.
    private static let sameAs: [(said: String, read: String)] = [
        // « Taf demain 14 18h » : le premier « h » manque. Après un jour nommé, 14 pourrait être la date.
        ("^((?:je (?:bosse|travaille|taffe) |taff? |boulot )?(?:demain|hier|aujourd['’]hui|ce soir)(?: matin| soir)?)(?: de)? (\\d{1,2}) (\\d{1,2}) ?h? ?([0-5]\\d)?$", "$1 $2h $3h$4"),
        ("^(.{2,40}?) midi (?:à |a )?minuit$", "$1 12h à minuit"),
        ("^(?:corrige|rectifie|modifie|c'[ée]tait|en fait|finalement) (hier|avant[- ]hier),? (?:c'[ée]tait )?(?:de )?(\\d{1,2} ?h(?: ?\\d{2}(?! ?h))?) ?(?:[àa-] ?)?(\\d{1,2} ?h ?\\d{0,2})$", "j'ai bossé $1 de $2 à $3"),
        // « Mcdo 12 € ce midi » : une dépense du jour.
        ("^(?!combien|je |j['’]|il |on |tu |ma |mon )(\\p{L}[\\p{L}'’ -]{1,40} \\d{1,4}(?:[.,]\\d{1,2})? ?(?:€|euros?|balles)) (?:ce midi|ce matin|ce soir|tout [àa] l['’]heure)$", "$1"),
        ("^j['’]ai emprunt[ée] (\\d{1,5}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles)? [àa] (.{2,30})$", "je dois $1 € à $2"),
        ("^combien (?:en|de|pour) (bouffe|bouffes|restos?|repas|essence|transports?|fringues|sorties|courses)(?: j['’]ai d[ée]pens[ée])? (ce mois|cette semaine|cette ann[ée]e)$", "j'ai dépensé combien en $1 $2"),
        ("^(?:j['’]arrive|j['’]en suis|je serai|je finis) [àa] combien d['’]heures? (?:[àa] la |[àa] )?fin (?:du mois|janvier|f[ée]vrier|mars|avril|mai|juin|juillet|ao[ûu]t|septembre|octobre|novembre|d[ée]cembre) ?\\??$", "combien d'heures je vais faire ce mois"),
        // Une habitude à tenir : une résolution, comptée par semaine.
        ("^(?!je |j['’]|combien|on |il |mon |ma |rappelle|taff?\\b|boulot|cours\\b|r[ée]solution)(\\p{L}[\\p{L}'’ -]{2,30}?) (\\d|une|deux|trois|quatre|cinq) fois (?:par|/) ?semaine$", "résolution : $1 $2 fois par semaine"),
        ("^(?!je |j['’]|combien|on |il |mon |ma |rappelle|taff?\\b|boulot|cours\\b|r[ée]solution)(\\p{L}[\\p{L}'’ -]{2,30}?) (?:tous les jours|chaque jour)$", "résolution : $1 7 fois par semaine"),
        ("^(?:c['’]est )?quel(?:le)?s? jours? (?:est[- ]ce que )?(?:je|j['’]) ?(?:ne )?(?:bosse|travaille|taffe) pas(?: cette semaine)? ?\\??$", "c'est quand mes prochains jours libres"),
        ("^(?:un|une|des|le|la|mon|ma) (?:client|cliente|clients) (?:m['’]a|m['’]ont|vient de me) (?:donn[ée]e?r?|laiss[ée]e?r?|fil[ée]e?r?) (\\d{1,3}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles)$", "pourboire $1 €"),
        ("^(?:ma )?pause (?:est )?finie?$", "pause finie"),
        ("^(?:appelle|appeler) (?!le |la |les |un |une |mon |ma )(\\p{L}{2,20})$", "numéro de $1"),
        ("^((?:mon|ma|mes) (?:badge|cl[ée]s?|tenue|casquette|chaussures|papiers|carte|veste|gants|tablier|polo) (?:est|sont) (?:dans|sur|chez|sous|derri[èe]re) [^\\d?]{2,40})$", "mémo : $1"),
        // « 40 de pourboire ce midi » : aujourd'hui.
        ("^(?!combien)((?=.*\\d).*\\b(?:pourboires?|tips?)\\b.*?) (?:ce midi|ce matin|ce soir|cette nuit|aujourd['’]hui)$", "$1"),
        ("^(demain|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(?: je (?:bosse|travaille|taffe|fais))? que le soir$", "annule $1 midi"),
        ("^(demain|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(?: je (?:bosse|travaille|taffe|fais))? que le (?:midi|matin)$", "annule $1 soir"),
        ("^(?:je suis|j['’]en suis) [aà] (\\d{1,5}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles)$", "il me reste $1 € sur mon compte"),
        ("^rembours[eé]e? (?:de )?(\\d{1,4}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles)? par (\\p{L}{2,20})$", "$2 m'a rendu $1 €"),
        ("^j['’]ai (?:[ée]conomis[ée]|[ée]pargn[ée]) (\\d{1,5}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles)?$", "j'ai mis $1 € de côté"),
        ("^j['’]ai d[ée]pens[ée] (\\d{1,4}(?:[.,]\\d{1,2})?) (hier|aujourd['’]hui)$", "dépense $1 € $2"),
        ("^(?:est[- ]ce que )?je peux (?:prendre|faire|accepter) un (?:shift|cr[ée]neau|service) (demain|ce soir|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)$", "je suis libre $1"),
        // « Free 19,99 » : ces noms-là se paient tous les mois.
        ("^(netflix|spotify|deezer|disney\\+?|free|sfr|sosh|bouygues|icloud|basic[- ]?fit|canal\\+?|youtube premium|amazon prime|chatgpt) (\\d{1,3}(?:[.,]\\d{1,2})?) ?(?:€|euros?)?$", "$1 $2 par mois"),
        ("^j['’]ai (maths?|fran[çc]ais|philo|physique|chimie|svt|techno|sti2d) (?:à|a) (\\d{1,2} ?h ?\\d{0,2}) (lundi|mardi|mercredi|jeudi|vendredi|samedi|demain)$", "cours de $1 $3 $2"),
        ("^j['’]ai (anglais|espagnol|allemand|histoire|[ée]co|eps) (?:à|a) (\\d{1,2} ?h ?\\d{0,2}) (lundi|mardi|mercredi|jeudi|vendredi|samedi|demain)$", "cours d'$1 $3 $2"),
        ("^j['’]ai (\\p{L}{3,20}) (?:à|a) (\\d{1,2} ?h ?\\d{0,2}) (lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain)$", "$1 $3 $2"),
        ("^(?:qu['’]est[- ]ce que je peux faire|je fais quoi|on fait quoi) (ce soir|demain|ce week[- ]end)$", "je suis libre $1"),
        ("^c['’]est (?:du |des |les )?(taf|cours|courses|perso|trajet) en fait$", "c'était des $1"),
        ("^j['’]arrive (?:au taf|au boulot|au travail)$", "je suis arrivé au taf"),
        ("^expo (d['’]|de |en )([^\\d]+?)((?: pour| le)? (?:\\d{1,2}(?:er)? \\p{L}+|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain))?$", "exposé $1$2$3"),
        ("^(?:tkt |allez |bon |voil[aà] )?(?:c['’]est bon|[cç]a y est|voil[aà]|bon),? j['’]ai fini$", "j'ai fini"),
        ("^(?:mets|met|passe|change) (?:ma|la) pause [aà] (\\d{1,3} ?(?:min(?:utes?)?|mn))$", "pause de $1"),
        ("^(?:on m['’]a prolong[eé](?:e)?|on me prolonge|je suis prolong[eé]e?|je reste(?: au taf)?|je fais plus|je continue)(?: ce soir)? jusqu['’][aà] (\\d{1,2} ?h ?\\d{0,2})(?: ce soir)?$", "je finis à $1 aujourd'hui"),
        ("^(?:je suis plus au taf|je ne suis plus au taf|je suis rentr[eé]e?(?: du taf| chez moi)?|je suis sortie? du taf|j['’]ai quitt[eé] le taf)$", "je sors du taf"),
        ("^(?:mes )?(?:frais|d[eé]penses) (?:de la|cette) semaine$", "combien j'ai dépensé cette semaine"),
        ("^(?:mes )?(?:frais|d[eé]penses) (?:du|ce|de ce) mois(?:-ci)?$", "combien j'ai dépensé ce mois-ci"),
        ("^(?:mes )?(?:frais|d[eé]penses) (du \\d.+|en .+|d['’]hier)$", "combien j'ai dépensé $1"),
        ("^(?:ajoute|mets|rajoute) (\\d{1,5}(?:[.,]\\d{1,2})? ?(?:€|euros?|balles)) (?:à|a|dans|sur|pour) mon (?:objectif|épargne|epargne|projet) ?(.*)$", "j'ai mis $1 de côté pour $2"),
        // « Le ciné m'a coûté 9 € » : le frais, sans l'histoire.
        ("^[cç]a m['\u{2019}]a co[uû]t[eé] (\\d{1,4}(?:[.,]\\d{1,2})? ?(?:€|euros?|balles))(?: hier| aujourd['\u{2019}]hui)?$", "dépense $1"),
        ("^(?:le |la |l['\u{2019}]|les |mon |ma |mes )?([\\p{L} -]{2,25}?) (?:m['\u{2019}](?:a|ont)|a|ont) co[uû]t[eé]e?s? (\\d{1,4}(?:[.,]\\d{1,2})? ?(?:€|euros?|balles))$", "$1 $2"),
        ("^(?:mes |les )?(?:pourboires?|tips) (?:de la|cette) semaine$", "combien de pourboires cette semaine"),
        ("^(?:mes |les )?(?:pourboires?|tips) (?:du|ce|de ce) mois(?:-ci)?$", "combien de pourboires ce mois-ci"),
        ("^(?:mes |quels |les )?devoirs (?:pour|de) (demain|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|la semaine prochaine)$", "j'ai quoi comme devoirs $1"),
        ("^j['’]ai oubli[eé] de (?:pointer|badger)(?: ce matin| aujourd['’]hui)?,? (?:j['’]ai commenc[eé]|je suis arriv[eé]e?) [aà] (\\d{1,2} ?h ?\\d{0,2})$", "ce matin j'ai commencé à $1")
    ]

    private static func alike(_ line: String) -> String {
        let bare: String = line.trimmingCharacters(in: CharacterSet(charactersIn: " ?!."))
        guard bare.count <= 70 else { return line }
        for one in sameAs {
            if let range = bare.range(of: "(?i)" + one.said, options: .regularExpression), range == bare.startIndex..<bare.endIndex {
                return bare.replacingOccurrences(of: "(?i)" + one.said, with: one.read, options: .regularExpression)
            }
        }
        return line
    }

    /// Le jour à venir que dit la phrase : aujourd'hui, demain, samedi, le 14.
    static func day(_ words: [String], now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        if let index = words.firstIndex(of: "demain") { return calendar.date(byAdding: .day, value: index > 0 && words[index - 1] == "apres" ? 2 : 1, to: today) }
        if words.contains("aujourd") || words.contains("aujourdhui") { return today }
        return AskContext.namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true)
    }

    // MARK: Une seule heure

    /// « Taf demain 14h » : la fin manque, elle vient de tes journées d'avant. Nil sans trois journées notées, ou si ce jour a déjà du taf.
    static func workStart(_ line: String, facts: AppFacts, now: Date, calendar: Calendar) -> DateInterval? {
        guard isStartOnly(line) else { return nil }
        let words: [String] = DonneesText.words(line)
        guard DonneesText.hasStem(words, ["taf", "boss", "travail", "boulot", "embauch", "commenc", "shift"]), !DonneesText.hasStem(words, ["fini", "termin", "sort", "debauch", "arret", "rappel", "avant", "apres", "jusqu", "depuis"]),
              words.count <= 9, !AskReading.asks(line), !AskReading.isTold(line) else { return nil }
        guard let day = day(words, now: now, calendar: calendar),
              !facts.shifts.contains(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }) else { return nil }
        guard let time = times(line).first, let hour = Int(time[1]), hour < 24, let minute = Int(time[2].isEmpty ? "0" : time[2]), minute < 60,
              let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day), start > now else { return nil }
        let from: Date = calendar.date(byAdding: .day, value: -90, to: now) ?? now
        let done: [(weekday: Int, minutes: Int)] = facts.sessions.compactMap { (one: SessionFact) -> (weekday: Int, minutes: Int)? in
            guard one.activity == .work, one.start >= from, let end = one.end else { return nil }
            return (weekday: calendar.component(.weekday, from: one.start), minutes: Int(end.timeIntervalSince(one.start) / 60))
        }
        let same: [Int] = done.filter { $0.weekday == calendar.component(.weekday, from: day) }.map { $0.minutes }
        let sample: [Int] = same.count >= 3 ? same : done.map { $0.minutes }
        guard sample.count >= 3, let middle = QuoText.median(sample) else { return nil }
        let minutes: Int = min(10 * 60, max(60, (middle + 7) / 15 * 15))
        return calendar.date(byAdding: .minute, value: minutes, to: start).map { DateInterval(start: start, end: $0) }
    }

    /// « Aujourd'hui 14h 18h », dit le soir : c'est fait, pas à venir.
    static func isDoneToday(_ line: String, now: Date, calendar: Calendar) -> Bool {
        let words: [String] = DonneesText.words(line)
        guard !line.contains("?"), words.contains("aujourd") || words.contains("matin"), !words.contains("demain"), !DonneesText.hasStem(words, ["cours", "conge", "absent"]) else { return false }
        let found: [Int] = times(line).compactMap { (one: [String]) -> Int? in Int(one[1]).map { $0 * 60 + (Int(one[2]) ?? 0) } }
        guard found.count == 2, found[0] < found[1] else { return false }
        return found[1] <= calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
    }

    /// Une seule heure écrite, et sa fin nulle part.
    static func isStartOnly(_ line: String) -> Bool { return !line.contains("?") && times(line).count == 1 }

    private static func times(_ line: String) -> [[String]] { return DonneesText.matches("(?<!\\d)(\\d{1,2}) ?(?:h|:)(\\d{2})?(?!\\d)", in: DonneesText.fold(line)) }
}
