import Foundation

// Le lexique : des phrases tirées de tes horaires, « 50 % de tes samedis au taf, les sorties attendront ». Pur.
// Une phrase ne sort que si tes sessions la rendent vraie : chaque thème dit quand, et donne les chiffres. Règles d'écriture de l'Accueil :
// tutoiement, aucun accord au masculin ou au féminin, pas de reproche, pas de montant, pas de lieu.

/// Quand un thème tombe bien.
enum LexiqueMoment: Equatable {
    /// Parle de ce jour de la semaine : passe devant, et change d'une semaine à l'autre.
    case week
    /// Tombe bien maintenant : passe juste après.
    case now
    /// Vrai n'importe quand.
    case any
    /// Vrai, mais d'un autre jour : passe en dernier.
    case off
}

/// Les chiffres d'un thème, et quand le dire.
struct Fait {
    let values: [String: String]
    let moment: LexiqueMoment

    init(_ values: [String: String], _ moment: LexiqueMoment) {
        self.values = values
        self.moment = moment
    }
}

struct LexiqueTheme {
    let id: String
    let phrases: [String]
    /// Nil : ce n'est pas vrai pour toi, ou pas maintenant.
    let fact: (Habitudes) -> Fait?
}

enum Lexique {
    /// Tout ce qui est vrai maintenant, ce qui parle d'aujourd'hui d'abord. Un thème ne revient qu'après tous les autres.
    static func lines(facts: AppFacts, now: Date, calendar: Calendar) -> [String] {
        // Contrat fini et plus rien de prévu : ces habitudes sont celles d'un taf passé.
        if FinishedContract.last(facts, now: now, calendar: calendar) ?? FinishedContract.afterLastService(facts, now: now, calendar: calendar) != nil { return [] }
        guard let habits = Habitudes(facts: facts, now: now, calendar: calendar) else { return [] }
        return lines(habits)
    }

    static func lines(_ h: Habitudes) -> [String] {
        let day: Int = AccueilMots.dayNumber(h.now, calendar: h.calendar)
        let found: [(phrases: [String], fact: Fait)] = themes.compactMap { (theme: LexiqueTheme) -> (phrases: [String], fact: Fait)? in
            theme.fact(h).map { (theme.phrases, $0) }
        }
        var ordered: [(phrases: [String], fact: Fait)] = []
        for moment in [LexiqueMoment.week, .now, .any, .off] {
            let group: [(phrases: [String], fact: Fait)] = found.filter { $0.fact.moment == moment }
            for i in group.indices { ordered.append(group[(i + day) % group.count]) }
        }
        var result: [String] = []
        for round in 0..<(ordered.map { $0.phrases.count }.max() ?? 0) {
            for item in ordered where round < item.phrases.count {
                let start: Int = item.fact.moment == .week || item.fact.moment == .off ? day / 7 : day
                result.append(filled(item.phrases[(start + round) % item.phrases.count].replacingOccurrences(of: "3 mois", with: h.spanText), item.fact.values))
            }
        }
        return result
    }

    static var count: Int { return themes.reduce(0) { $0 + $1.phrases.count } }

    /// Pose les chiffres. Un nombre et son unité, un mot et sa ponctuation ne se séparent jamais en fin de ligne.
    static func filled(_ phrase: String, _ values: [String: String]) -> String {
        var text: String = phrase
        for (key, value) in values { text = text.replacingOccurrences(of: "{\(key)}", with: value) }
        text = text.replacingOccurrences(of: "([0-9]) (%|h\\b)", with: "$1\u{00A0}$2", options: .regularExpression)
        text = text.replacingOccurrences(of: "\u{00A0}h ([0-9])", with: "\u{00A0}h\u{00A0}$1", options: .regularExpression)
        return text.replacingOccurrences(of: " ([?!:])", with: "\u{00A0}$1", options: .regularExpression)
    }

    // MARK: Chiffres

    /// p : pourcentage, q : le reste, n sur t, et o : t moins n.
    static func share(_ part: Part, day weekday: Int? = nil) -> [String: String] {
        let values: [String: String] = ["p": "\(part.percent)", "q": "\(part.rest)", "n": "\(part.count)", "t": "\(part.total)", "o": "\(part.total - part.count)"]
        return weekday.map { day($0, values) } ?? values
    }

    /// j : « samedi », J : « Samedi », js : « samedis ».
    static func day(_ weekday: Int, _ values: [String: String]) -> [String: String] {
        let name: String = DonneesText.weekdays[max(0, min(6, weekday - 1))]
        return values.merging(["j": name, "J": DonneesText.capitalized(name), "js": name + "s"]) { $1 }
    }

    private static func month(_ h: Habitudes) -> String { return DonneesText.months[h.calendar.component(.month, from: h.now) - 1] }
    private static func hours(_ minutes: Int) -> String { return DonneesText.glued(ContractHoursText.hours(minutes)) }

    /// 1470 donne « 00:30 ».
    private static func clock(_ minutes: Int) -> String {
        let hour: Int = minutes / 60 % 24
        let rest: Int = minutes % 60
        return "\(hour < 10 ? "0" : "")\(hour):\(rest < 10 ? "0" : "")\(rest)"
    }

    // MARK: Phrases

    static let themes: [LexiqueTheme] = [
        LexiqueTheme(id: "samediSoir", phrases: [
            "{p} % de tes samedis soir, t'as pas pu sortir.",
            "{p} % de tes samedis soir au taf. Les sorties attendront.",
            "{n} samedis soir sur {t} au taf. La piste de danse t'attend.",
            "Le samedi soir, t'es au taf {p} % du temps. Respect.",
            "Les autres sortent, toi tu bosses : {p} % de tes samedis soir.",
            "{n} samedis soir au taf sur {t}. Ça mérite une vraie soirée.",
            "Le samedi soir, {p} % du temps, c'est toi qui tiens le fort.",
            "{p} % de tes samedis soir au taf. Le canapé fait la fête sans toi."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.evenings(7)
            return part.total >= 4 && part.percent >= 30 && part.count >= 2 ? Fait(share(part), h.isDay(7) || h.isEve(7) ? .week : .off) : nil
        },
        LexiqueTheme(id: "samediSoirLibre", phrases: [
            "Samedi soir de libre. Chez toi, ça arrive {q} % du temps.",
            "Ce samedi soir est à toi. {p} % des autres partent au taf.",
            "Pas de taf ce soir. Un samedi comme ça, ça se garde.",
            "Samedi soir sans taf : sortie, canapé, ou les deux."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.evenings(7)
            guard h.isDay(7), h.isPlanned, !h.hasWorkTonight, !h.today.isEvening, part.total >= 4, part.percent >= 30, part.percent <= 95 else { return nil }
            return Fait(share(part), .week)
        },
        LexiqueTheme(id: "samedi", phrases: [
            "{p} % de tes samedis au taf. Le week-end, c'est pour les autres.",
            "{n} samedis sur {t} au taf. T'as déjà vu un samedi en vrai ?",
            "Ton samedi type : {p} % taf, le reste en rattrapage.",
            "Samedi rime avec taf {p} % du temps. Bon, ça rime pas.",
            "{n} de tes {t} derniers samedis au taf. T'assures.",
            "Le samedi, t'es au taf {p} % du temps. Une habitude."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(7)
            return part.total >= 4 && part.percent >= 40 ? Fait(share(part), h.isDay(7) || h.isEve(7) ? .week : .off) : nil
        },
        LexiqueTheme(id: "samediLibre", phrases: [
            "{q} % de tes samedis sans taf. Garde-les bien.",
            "Tes samedis sont à toi {q} % du temps. Jolie moyenne.",
            "{q} % de samedis sans taf. Y en a qui paieraient pour ça.",
            "Le samedi et le taf, ça fait deux : {q} % sans."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(7)
            return part.total >= 6 && part.percent <= 15 ? Fait(share(part), h.isDay(7) || h.isEve(7) ? .week : .off) : nil
        },
        LexiqueTheme(id: "dimanche", phrases: [
            "Tu bosses {p} % des dimanches. La sieste, c'est pour les autres.",
            "{p} % de tes dimanches au taf. Le repas de famille t'en veut pas.",
            "{n} dimanches sur {t} au taf. Même le dimanche se repose, lui.",
            "Le dimanche, t'es au taf {p} % du temps. Chapeau.",
            "{p} % de dimanches travaillés. Regarde si c'est majoré.",
            "Dimanche au taf {p} % du temps. Le pyjama attendra.",
            "{n} de tes {t} derniers dimanches au taf. Ça compte, et je compte.",
            "{p} % de tes dimanches au taf. Ton plaid te cherche."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(1)
            return part.total >= 4 && part.percent >= 25 && part.count >= 2 ? Fait(share(part), h.isDay(1) || h.isEve(1) ? .week : .off) : nil
        },
        LexiqueTheme(id: "dimancheLibre", phrases: [
            "{q} % de tes dimanches sans taf. Sacrés dimanches.",
            "Le dimanche, c'est sacré : {q} % sans taf.",
            "Tes dimanches sont à toi {q} % du temps. Sieste autorisée.",
            "{q} % de dimanches sans taf. Le plaid te connaît par cœur."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(1)
            return part.total >= 6 && part.percent <= 10 && !h.endsOnSundayMorning ? Fait(share(part), h.isDay(1) || h.isEve(1) ? .week : .off) : nil
        },
        LexiqueTheme(id: "vendrediSoir", phrases: [
            "{p} % de tes vendredis soir au taf. Le week-end patiente.",
            "Le vendredi soir, t'es au taf {p} % du temps. Les potes attendront.",
            "{n} vendredis soir sur {t} au taf. Ton week-end attend son tour.",
            "Vendredi soir au taf {p} % du temps. Ça finit toujours par finir."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.evenings(6)
            return part.total >= 4 && part.percent >= 30 && part.count >= 2 ? Fait(share(part), h.isDay(6) ? .week : .off) : nil
        },
        LexiqueTheme(id: "vendrediSoirLibre", phrases: [
            "Vendredi soir sans taf. Chez toi, c'est {q} % du temps.",
            "Pas de taf ce soir. Un vendredi comme ça, ça se savoure.",
            "Vendredi soir de libre. Le week-end démarre à l'heure."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.evenings(6)
            guard h.isDay(6), h.isPlanned, !h.hasWorkTonight, !h.today.isEvening, part.total >= 4, part.percent >= 30, part.percent <= 95 else { return nil }
            return Fait(share(part), .week)
        },
        LexiqueTheme(id: "jourPris", phrases: [
            "{p} % de tes {js} au taf. Le {j}, c'est ton jour.",
            "Le {j}, t'es au taf {p} % du temps. Une horloge.",
            "{n} {js} sur {t} au taf. Le {j} te connaît bien.",
            "Encore un {j}. {p} % d'entre eux, tu les passes au taf.",
            "{J}, jour de taf {p} % du temps. Courage."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(h.today.weekday)
            // Du lundi au vendredi, ce n'est pas une surprise.
            guard h.hasWorkToday, part.total >= 4, part.percent >= 60, !(h.isOfficeWeek && (2...6).contains(h.today.weekday)) else { return nil }
            return Fait(share(part, day: h.today.weekday), .week)
        },
        LexiqueTheme(id: "jourTranquille", phrases: [
            "{q} % de tes {js} sans taf. Le {j} est de ton côté.",
            "Le {j}, c'est ton dimanche à toi : {q} % sans taf.",
            "Un {j} tranquille, comme {q} % de tes {js}.",
            "Le {j}, t'es sans taf {q} % du temps. Un jour à garder."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(h.today.weekday)
            guard h.isPlanned, !h.hasAnythingToday, part.total >= 6, part.percent <= 20, h.today.weekday != 1, h.today.weekday != 7 else { return nil }
            return Fait(share(part, day: h.today.weekday), .week)
        },
        LexiqueTheme(id: "jourRare", phrases: [
            "Un {j} au taf, c'est rare chez toi : {p} % du temps.",
            "D'habitude, le {j}, t'es pas au taf. Aujourd'hui, si.",
            "Tiens, un {j} au taf. Ça change."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(h.today.weekday)
            guard h.hasWorkToday, part.total >= 6, part.percent <= 25, part.count >= 1 else { return nil }
            return Fait(share(part, day: h.today.weekday), .week)
        },
        LexiqueTheme(id: "jourOffert", phrases: [
            "D'habitude, le {j}, t'es au taf. Pas aujourd'hui.",
            "Un {j} sans taf, ça arrive {q} % du temps. Savoure.",
            "Pas de taf un {j}. Fais comme si c'était férié.",
            "Ce {j} est à toi. {p} % des autres partent au taf."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.share(h.today.weekday)
            guard h.isPlanned, !h.hasWorkToday, part.total >= 4, part.percent >= 60, part.percent <= 95 else { return nil }
            return Fait(share(part, day: h.today.weekday), .week)
        },
        LexiqueTheme(id: "matins", phrases: [
            "La grasse mat, c'est pas pour toi : {p} % de départs avant 8 h.",
            "{p} % de tes journées commencent avant 8 h. Et le café, il suit ?",
            "Avant 8 h, t'es déjà au taf {p} % du temps. La grasse mat, connais pas.",
            "{n} matins au taf avant 8 h. Le soleil te doit des excuses.",
            "{p} % du temps, tu commences avant 8 h. Les coqs prennent des notes.",
            "Ton réveil sonne tôt : {p} % de tes journées avant 8 h.",
            "{p} % de débuts avant 8 h. Ton oreiller se sent délaissé."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { ($0.from + 7) / 15 * 15 < 8 * 60 && $0.from >= 4 * 60 }
            return part.percent >= 40 && part.count >= 3 ? Fait(share(part), h.hour < 12 ? .now : .any) : nil
        },
        LexiqueTheme(id: "grasseMat", phrases: [
            "La grasse mat, tu connais : {p} % de débuts après midi.",
            "{p} % de tes journées commencent après midi. Ton oreiller dit merci.",
            "Rien avant midi {p} % de tes jours de taf. Ton réveil s'ennuie.",
            "Tu commences après midi {p} % du temps. Beau planning.",
            "Les matins au taf, très peu pour toi : {p} % de débuts après midi."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.from > 12 * 60 && !$0.isNight }
            let lessons: Int = h.days.filter { $0.studyFrom != nil }.count
            return part.percent >= 50 && part.count >= 3 && !h.hasMorningClasses && lessons * 5 < h.days.count ? Fait(share(part), h.hour < 12 ? .now : .any) : nil
        },
        LexiqueTheme(id: "matinLibre", phrases: [
            "Rien ce matin. La grasse mat, c'est maintenant.",
            "Pas de taf ce matin. Rendors-toi, je garde l'heure.",
            "Matin libre. L'oreiller a gagné."
        ]) { (h: Habitudes) -> Fait? in
            guard h.isPlanned, !h.isLive, h.hour >= 5, h.hour < 11, h.today.kind == .rest || h.today.kind == .unknown,
                  h.firstToday.map({ $0 >= 12 * 60 }) ?? true else { return nil }
            return Fait([:], .now)
        },
        LexiqueTheme(id: "soirs", phrases: [
            "{p} % de tes journées finissent après 21 h. Et le dîner, alors ?",
            "{p} % du temps, tu finis après 21 h. La nuit te connaît.",
            "{n} soirs au taf après 21 h. Les lampadaires te saluent.",
            "Le soir, c'est ton créneau : {p} % de fins après 21 h.",
            "{p} % de fins après 21 h. Ton dîner se réchauffe souvent.",
            "Après 21 h, t'es encore au taf {p} % du temps. Solide."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.to > Habitudes.lateEnd && !$0.isNight }
            return part.percent >= 40 && part.count >= 3 ? Fait(share(part), h.hour >= 17 ? .now : .any) : nil
        },
        LexiqueTheme(id: "nuits", phrases: [
            "{p} % de nuits. La ville dort, toi tu gères.",
            "{n} nuits au taf en 3 mois. La lune te doit un café.",
            "{n} nuits en 3 mois. Tes volets bossent plus que toi."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.isNight }
            return part.percent >= 30 && part.count >= 3 ? Fait(share(part), .any) : nil
        },
        LexiqueTheme(id: "finTot", phrases: [
            "{p} % de tes journées finissent avant 17 h. La soirée est sauvée.",
            "{p} % du temps, tu finis avant 17 h. Belle affaire.",
            "Avant 17 h, c'est plié {p} % du temps. Reste la soirée.",
            "Tes jours de taf te laissent la soirée {p} % du temps."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.to < 17 * 60 }
            return part.percent >= 60 && part.percent <= 95 && part.count >= 3 ? Fait(share(part), h.hour >= 12 ? .now : .any) : nil
        },
        LexiqueTheme(id: "midi", phrases: [
            "À midi, t'es au taf {p} % de tes journées. Le micro-ondes t'adore.",
            "{n} midis au taf en 3 mois. Le micro-ondes connaît ton prénom.",
            "{p} % de tes jours de taf passent par midi. Pense à manger.",
            "Midi au taf {p} % de tes jours bossés. Bon appétit."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.isMidday }
            return part.percent >= 50 && part.count >= 3 ? Fait(share(part), h.hour >= 11 && h.hour < 14 ? .now : .any) : nil
        },
        LexiqueTheme(id: "gouter", phrases: [
            "16 h te trouve au taf {p} % de tes jours bossés. Goûter mérité.",
            "{n} goûters au taf en 3 mois. Garde un truc dans ton sac.",
            "{p} % de tes jours de taf passent par le goûter. Un biscuit ?"
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.isSnack }
            return part.percent >= 60 && part.count >= 3 ? Fait(share(part), h.hour >= 15 && h.hour < 18 ? .now : .any) : nil
        },
        LexiqueTheme(id: "minuit", phrases: [
            "{n} fois au taf après minuit. Même Cendrillon était rentrée.",
            "T'as fini {n} fois après minuit. Les hiboux te tutoient.",
            "Minuit passé, {n} fois en 3 mois. Ton lit s'est inquiété."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.to > 24 * 60 }
            return part.count >= 2 ? Fait(share(part), h.hour >= 20 || h.hour < 5 ? .now : .any) : nil
        },
        LexiqueTheme(id: "reposMois", phrases: [
            "T'as eu {n} jours de repos ce mois-ci.",
            "{n} jours de repos ce mois-ci. J'espère que t'as dormi.",
            "Ce mois-ci : {n} jours de repos, {k} jours de taf.",
            "{n} jours sans rien ce mois-ci. Ça compte aussi.",
            "{n} jours de repos en {m}. Tous mérités.",
            "Déjà {n} jours rien qu'à toi en {m}. Je note ça aussi.",
            "En {m}, {n} jours de repos. Le canapé a marqué des points."
        ]) { (h: Habitudes) -> Fait? in
            let start: Date = FactPeriods.month(h.now, calendar: h.calendar).start
            let count: Int = h.rests(since: start)
            guard count >= 2, h.calendar.component(.day, from: h.now) >= 5,
                  h.days.first.map({ $0.date <= start }) ?? false, h.works(since: start).count >= 2 else { return nil }
            return Fait(["n": "\(count)", "k": "\(h.works(since: start).count)", "m": month(h)], h.isMonthEnd ? .now : .any)
        },
        LexiqueTheme(id: "reposRare", phrases: [
            "{r} de repos en 4 semaines. Pense à toi.",
            "En 4 semaines, {r} de repos. Ton lit réclame.",
            "{r} de repos sur 28. Lève le pied quand tu peux.",
            "Quatre semaines, {r} de repos. Costaud."
        ]) { (h: Habitudes) -> Fait? in
            let count: Int = h.recent.filter { $0.kind == .rest }.count
            guard h.recent.count == Habitudes.monthDays, !h.recent.contains(where: { $0.kind == .unknown }), count <= 5 else { return nil }
            return Fait(["r": DonneesText.plural(count, "jour", "jours")], .any)
        },
        LexiqueTheme(id: "reposLarge", phrases: [
            "{n} jours de repos en 4 semaines. La belle vie.",
            "T'as eu {n} jours de repos sur 28. Ton oreiller approuve.",
            "Au moins un jour de repos sur deux en ce moment. On signe où ?"
        ]) { (h: Habitudes) -> Fait? in
            let count: Int = h.recent.filter { $0.kind == .rest }.count
            guard h.recent.count == Habitudes.monthDays, count >= 14, h.recent.contains(where: { $0.kind.hasWork }) else { return nil }
            return Fait(["n": "\(count)"], .any)
        },
        LexiqueTheme(id: "hier", phrases: [
            "Hier, repos. Aujourd'hui, on y retourne.",
            "Hier, c'était repos. Batterie rechargée ?",
            "Un jour de repos hier, le taf aujourd'hui. On alterne."
        ]) { (h: Habitudes) -> Fait? in
            guard h.hasWorkToday, h.days.last?.kind == .rest, h.days.dropLast().last?.kind.hasWork == true else { return nil }
            return Fait([:], .now)
        },
        LexiqueTheme(id: "suite", phrases: [
            "{n} jours d'affilée. Ton canapé demande de tes nouvelles.",
            "{n}e jour de suite. Tiens bon.",
            "{n} jours sans coupure. Un repos, ça se réclame.",
            "Ça fait {n} jours que t'arrêtes pas. Souffle dès que tu peux.",
            "{n} jours d'affilée sur le pont. Respect."
        ]) { (h: Habitudes) -> Fait? in
            return h.streak >= 5 ? Fait(["n": "\(h.streak)"], .now) : nil
        },
        LexiqueTheme(id: "prochainRepos", phrases: [
            "Prochain jour sans rien : {j}. Tiens bon.",
            "{J}, y a rien au planning. Vise ça.",
            "Encore {n} jours et c'est repos, {j}.",
            "Ton prochain repos, c'est {j}. Prévois rien, ou tout."
        ]) { (h: Habitudes) -> Fait? in
            guard let offset = h.nextRest, offset >= 2, h.hasAnythingToday else { return nil }
            return Fait(day(h.calendar.component(.weekday, from: h.date(offset)), ["n": "\(offset)"]), .now)
        },
        LexiqueTheme(id: "weekendJamais", phrases: [
            "Zéro week-end complet en {t} semaines. Ça se réclame.",
            "Un week-end entier sans taf ? Pas vu depuis {t} semaines.",
            "{t} week-ends de suite avec du taf. Demande-en un."
        ]) { (h: Habitudes) -> Fait? in
            let row: Int = h.busyWeekendsInARow
            return row >= 4 && !h.isNextWeekendFree && !h.isWeekendJob ? Fait(["t": "\(row)"], h.isWeekendTime ? .week : .any) : nil
        },
        LexiqueTheme(id: "weekendParfois", phrases: [
            "{n} week-ends complets sur {t}. Rares, donc précieux.",
            "T'as eu {n} vrais week-ends sur {t}. Les autres sont partis au taf.",
            "{n} week-ends entiers sans taf sur {t}. Tu les as savourés ?"
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.weekends
            return part.total >= 4 && part.count >= 2 && part.percent < 60 ? Fait(share(part), h.isWeekendTime ? .week : .any) : nil
        },
        LexiqueTheme(id: "weekendSouvent", phrases: [
            "{p} % de tes week-ends sans taf. Un vrai luxe.",
            "Tes week-ends sont à toi {p} % du temps. Garde ça secret.",
            "{n} week-ends sans taf sur {t}. Rien à redire."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.weekends
            return part.total >= 4 && part.percent >= 70 ? Fait(share(part), h.isWeekendTime ? .week : .any) : nil
        },
        LexiqueTheme(id: "weekendEnVue", phrases: [
            "Week-end complet en vue. Ça arrive {p} % du temps.",
            "Pas de taf samedi, pas de taf dimanche. Pour de vrai.",
            "Deux jours sans taf qui arrivent. Prépare le plaid."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.weekends
            guard h.isPlanned, h.today.weekday == 5 || h.today.weekday == 6, part.total >= 4, part.percent < 60 else { return nil }
            let saturday: Int = 7 - h.today.weekday
            guard let last = h.lastPlanned, last >= h.date(saturday + 2),
                  !h.workAhead.contains(h.date(saturday)), !h.workAhead.contains(h.date(saturday + 1)) else { return nil }
            return Fait(share(part), .week)
        },
        LexiqueTheme(id: "plusPris", phrases: [
            "Ton jour le plus pris, c'est le {j} : {p} % au taf.",
            "Si on te cherche un {j}, t'es au taf. {p} % du temps.",
            "Le {j}, inutile de t'inviter : {p} % au taf.",
            "Le {j} gagne : {p} % au taf, ton jour le plus rempli."
        ]) { (h: Habitudes) -> Fait? in
            guard let top = h.busiest, top.part.percent >= 50 else { return nil }
            return Fait(share(top.part, day: top.weekday), .any)
        },
        LexiqueTheme(id: "plusCalme", phrases: [
            "Ton jour le plus tranquille au taf, c'est le {j}.",
            "Un truc à caler ? Vise le {j} : {q} % sans taf.",
            "On te propose un truc ? Dis {j}, c'est sans taf {q} % du temps.",
            "Le {j}, le taf t'oublie {q} % du temps."
        ]) { (h: Habitudes) -> Fait? in
            guard let low = h.quietest, low.part.percent <= 20 else { return nil }
            return Fait(share(low.part, day: low.weekday), .any)
        },
        LexiqueTheme(id: "mois", phrases: [
            "{h} de taf en {m}. Soit {films} films d'affilée.",
            "{h} de taf ce mois-ci. {episodes} épisodes, à peu près.",
            "{h} en {m}. C'est {trajets} Paris\u{2011}Marseille en voiture.",
            "{h} de taf en {m}. {matchs} matchs de foot, sans prolongations.",
            "{h} de taf ce mois-ci. {nuits} nuits de 8 heures, en clair.",
            "{h} en {m}. Ton compteur chauffe doucement.",
            "{h} de taf ce mois-ci. Le compteur te dit bravo."
        ]) { (h: Habitudes) -> Fait? in
            let m: Int = h.monthMinutes
            guard m >= 16 * 60 else { return nil }
            return Fait(["h": hours(m), "m": month(h), "films": "\(m / 120)", "episodes": "\(m / 40)", "trajets": "\(m / 480)", "matchs": "\(m / 90)",
                         "nuits": "\(m / 480)"], h.isMonthEnd ? .now : .any)
        },
        LexiqueTheme(id: "annee", phrases: [
            "{h} de taf cette année. Ça commence à faire.",
            "{h} cette année, soit {d} jours et nuits au taf.",
            "{h} de taf cette année. {w} semaines de 35 heures.",
            "{n} jours de taf cette année. Le calendrier fatigue avant toi."
        ]) { (h: Habitudes) -> Fait? in
            let m: Int = h.yearMinutes
            guard m >= 100 * 60, h.yearDays >= 10 else { return nil }
            return Fait(["h": hours(m / 60 * 60), "d": DonneesText.roundDays(m), "w": "\((m + 1050) / 2100)", "n": "\(h.yearDays)"],
                        h.calendar.component(.month, from: h.now) == 12 ? .now : .any)
        },
        LexiqueTheme(id: "moyenne", phrases: [
            "Tes journées de taf durent {h} en moyenne.",
            "{h} par jour de taf, en moyenne. Je compte juste.",
            "Une journée chez toi, c'est {h} de taf en moyenne."
        ]) { (h: Habitudes) -> Fait? in
            let list: [Habitudes.Day] = h.worked
            guard list.count >= 6 else { return nil }
            return Fait(["h": hours((list.reduce(0) { $0 + $1.minutes } / list.count + 7) / 15 * 15)], .any)
        },
        LexiqueTheme(id: "grosses", phrases: [
            "{n} journées de plus de 9 h en 3 mois. Costaud.",
            "{n} fois plus de 9 h dans la journée. Chapeau.",
            "T'as tenu {n} journées de plus de 9 h. Qui dit mieux ?"
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.working { $0.minutes > 9 * 60 }
            return part.count >= 2 ? Fait(share(part), .any) : nil
        },
        LexiqueTheme(id: "nuitExpress", phrases: [
            "{n} fois le soir puis le matin d'après. Café ?",
            "Fini tard, repris tôt : {n} fois. Ton réveil te doit des excuses.",
            "{n} nuits express entre deux jours de taf. Rattrape-les."
        ]) { (h: Habitudes) -> Fait? in
            return h.shortNights >= 2 ? Fait(["n": "\(h.shortNights)"], .any) : nil
        },
        LexiqueTheme(id: "double", phrases: [
            "{n} journées cours et taf en 3 mois. Deux vies en une.",
            "Cours et taf le même jour, {n} fois. Et tu tiens debout.",
            "{n} fois cours et taf dans la journée. Qui dit mieux ?",
            "T'as fait cours et taf {n} fois en 3 mois. Double ration."
        ]) { (h: Habitudes) -> Fait? in
            let count: Int = h.days.filter { $0.kind == .both }.count
            return count >= 3 ? Fait(["n": "\(count)"], h.today.kind == .both ? .now : .any) : nil
        },
        LexiqueTheme(id: "feries", phrases: [
            "{f} au taf cette année. Regarde si c'est majoré.",
            "T'as bossé {f} cette année. Le calendrier en dit rien.",
            "Même les fériés te voient au taf : {f} cette année."
        ]) { (h: Habitudes) -> Fait? in
            guard h.yearHolidays >= 1 else { return nil }
            return Fait(["f": DonneesText.plural(h.yearHolidays, "jour férié", "jours fériés")],
                        SchoolCalendarRules.isPublicHoliday(h.now, calendar: h.calendar) ? .now : .any)
        },
        LexiqueTheme(id: "horloge", phrases: [
            "{p} % du temps, tu commences vers {c}. Une horloge.",
            "{c}, c'est ton heure : {p} % de tes débuts.",
            "Vers {c}, {p} % du temps, ça commence. On règle les montres sur toi."
        ]) { (h: Habitudes) -> Fait? in
            guard let top = h.starts.first, h.worked.count >= 6 else { return nil }
            let part: Part = Part(count: top.count, total: h.worked.count)
            guard part.percent >= 50 else { return nil }
            return Fait(share(part).merging(["c": clock(top.minute)]) { $1 }, .any)
        },
        LexiqueTheme(id: "zigzag", phrases: [
            "{n} heures de début différentes en 3 mois. Ton réveil fait du sport.",
            "Jamais la même heure : {n} débuts différents en 3 mois.",
            "{n} débuts différents en 3 mois. Au moins, ça change."
        ]) { (h: Habitudes) -> Fait? in
            guard h.starts.count >= 6, let top = h.starts.first, top.count * 4 < h.worked.count else { return nil }
            return Fait(["n": "\(h.starts.count)"], .any)
        },
        LexiqueTheme(id: "plusTot", phrases: [
            "Ton record du matin : {c}, un {j}. Ça pique.",
            "Le plus tôt au taf en 3 mois : {c}. Même le pain dormait."
        ]) { (h: Habitudes) -> Fait? in
            guard let first = h.worked.min(by: { $0.from < $1.from }), first.from < 8 * 60, first.from >= 4 * 60,
                  h.worked.map({ $0.from }).sorted()[h.worked.count / 2] - first.from >= 30 else { return nil }
            return Fait(day(first.weekday, ["c": clock(first.from)]), h.hour < 10 ? .now : .any)
        },
        LexiqueTheme(id: "plusTard", phrases: [
            "Ta fin la plus tardive en 3 mois : {c}, un {j}.",
            "T'as déjà fini à {c}. Le frigo dormait."
        ]) { (h: Habitudes) -> Fait? in
            guard let last = h.worked.max(by: { $0.to < $1.to }), last.to >= 22 * 60,
                  last.to - h.worked.map({ $0.to }).sorted()[h.worked.count / 2] >= 30 else { return nil }
            return Fait(day(last.weekday, ["c": clock(last.to)]), h.hour >= 20 ? .now : .any)
        },
        LexiqueTheme(id: "plus", phrases: [
            "{h} de plus que le mois dernier à la même date.",
            "Le mois dernier à cette date, t'avais {h} de moins au compteur."
        ]) { (h: Habitudes) -> Fait? in
            guard let delta = h.monthDelta, delta >= 60 else { return nil }
            return Fait(["h": hours(delta)], .any)
        },
        LexiqueTheme(id: "moins", phrases: [
            "{h} de moins que le mois dernier à la même date. Tu respires ?",
            "Mois plus léger : {h} de moins que le dernier à la même date."
        ]) { (h: Habitudes) -> Fait? in
            guard let delta = h.monthDelta, delta <= -60 else { return nil }
            return Fait(["h": hours(-delta)], .any)
        },
        LexiqueTheme(id: "semaine", phrases: [
            "Déjà {n} jours de taf cette semaine, {h} au compteur.",
            "{h} depuis lundi. Ça avance.",
            "{n} jours de taf depuis lundi. Bien joué."
        ]) { (h: Habitudes) -> Fait? in
            let list: [Habitudes.Day] = h.works(since: FactPeriods.week(h.now, calendar: h.calendar).start)
            guard list.count >= 2, h.today.weekday != 1 else { return nil }
            return Fait(["n": "\(list.count)", "h": hours(list.reduce(0) { $0 + $1.minutes })], .now)
        },
        LexiqueTheme(id: "semaineFinie", phrases: [
            "{h} de taf cette semaine. Pose tout, c'est dimanche.",
            "{n} jours de taf cette semaine, {h} au total. Bien joué.",
            "{h} en {n} jours cette semaine. À la prochaine."
        ]) { (h: Habitudes) -> Fait? in
            let list: [Habitudes.Day] = h.works(since: FactPeriods.week(h.now, calendar: h.calendar).start)
            guard list.count >= 2, h.isDay(1), h.hour >= 16, !h.isLive else { return nil }
            return Fait(["n": "\(list.count)", "h": hours(list.reduce(0) { $0 + $1.minutes })], .week)
        },
        LexiqueTheme(id: "coupure", phrases: [
            "Ta plus longue coupure en 3 mois : {n} jours sans taf.",
            "{n} jours d'affilée sans taf, ton record des 3 mois.",
            "T'as déjà passé {n} jours sans taf ces 3 mois. On recommence ?"
        ]) { (h: Habitudes) -> Fait? in
            let count: Int = h.longestBreak
            return count >= 4 && !h.hasSickLeave ? Fait(["n": "\(count)"], .any) : nil
        },
        LexiqueTheme(id: "cours", phrases: [
            "{h} de cours en {m}. La tête est pleine.",
            "{h} de cours ce mois-ci. Ça finit par rentrer.",
            "{h} sur une chaise en {m}. Étire-toi."
        ]) { (h: Habitudes) -> Fait? in
            guard h.monthStudyMinutes >= 10 * 60 else { return nil }
            return Fait(["h": hours(h.monthStudyMinutes), "m": month(h)], .any)
        },
        LexiqueTheme(id: "coursTot", phrases: [
            "{p} % de tes cours commencent avant 8 h 30. Vive les vacances.",
            "Avant 8 h 30, t'es déjà en cours {p} % du temps. La grasse mat attendra."
        ]) { (h: Habitudes) -> Fait? in
            let list: [Int] = h.days.compactMap { $0.studyFrom }
            let part: Part = Part(count: list.filter { $0 < 8 * 60 + 30 }.count, total: list.count)
            return part.total >= 6 && part.percent >= 60 ? Fait(share(part), h.hour < 12 ? .now : .any) : nil
        },
        LexiqueTheme(id: "soirsLibres", phrases: [
            "{q} % de tes soirs sans taf en ce moment. Prends-en un pour toi.",
            "T'as eu {o} soirs sans taf en 4 semaines. T'en as fait quoi ?"
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.recentEvenings
            return part.total >= 20 && part.rest >= 60 && part.count > 0 ? Fait(share(part), h.hour >= 17 ? .now : .any) : nil
        },
        LexiqueTheme(id: "soirsPris", phrases: [
            "{n} soirs au taf en 4 semaines. Garde-toi une soirée.",
            "En 4 semaines, {n} soirs au taf. Les potes te voient en photo."
        ]) { (h: Habitudes) -> Fait? in
            let part: Part = h.recentEvenings
            return part.total >= 20 && part.percent >= 45 ? Fait(share(part), h.hour >= 17 ? .now : .any) : nil
        }
    ]
}

extension Habitudes {
    func isDay(_ weekday: Int) -> Bool { return today.weekday == weekday }
    /// La veille, à partir de midi.
    func isEve(_ weekday: Int) -> Bool { return today.weekday == (weekday + 5) % 7 + 1 && hour >= 12 }
    /// Au moins quatre jours sur cinq au taf chaque semaine.
    var isOfficeWeek: Bool { return (2...6).filter { share($0).percent >= 60 }.count >= 4 }
    var isWeekendTime: Bool { return today.weekday == 6 || today.weekday == 7 || today.weekday == 1 }
    /// Les cinq derniers jours du mois.
    var isMonthEnd: Bool {
        let end: Date = FactPeriods.month(now, calendar: calendar).end
        return end.timeIntervalSince(now) <= 5 * 86_400
    }
}
