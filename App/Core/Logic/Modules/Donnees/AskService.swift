import Foundation

/// Le taf en deux services : la coupure, le repas, les pourboires, les extras, la prochaine nuit.
/// Service-public, Légifrance et Boss, lus le 26 décembre 2026. Pur.
struct AskService {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    /// En dessous d'une heure, c'est une pause.
    private static let shortestSplit: Int = 60

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", source: ContratSource? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, source: source)
    }

    private func sheet(_ id: String) -> ContratSource {
        return ContratSource(title: "service-public \(id)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/\(id)")
    }

    private var asksRight: Bool {
        return words.contains("peux") || words.contains("peut") || words.contains("peuvent") || has("droit", "legal", "interdit", "oblige", "max")
    }

    func answer() -> AskAnswer? {
        for one in [split, amplitude, longWeek, covers, meal, tips, extra, missedBreak, cleaning, nightPay, nextNight] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: La coupure

    /// Le trou entre deux services du même jour. Nil : pas de coupure ce jour-là.
    static func gap(on date: Date, facts: AppFacts, calendar: Calendar) -> DateInterval? {
        // Le midi déjà bossé compte : à 15 h 30, la coupure est en cours.
        let list: [ShiftFact] = LivedShifts.real(facts, calendar: calendar).filter { calendar.isDate($0.start, inSameDayAs: date) }
        let gaps: [DateInterval] = zip(list, list.dropFirst()).compactMap { (a: ShiftFact, b: ShiftFact) -> DateInterval? in
            b.start.timeIntervalSince(a.end) >= Double(shortestSplit * 60) ? DateInterval(start: a.end, end: b.start) : nil
        }
        return gaps.max { $0.duration < $1.duration }
    }

    private func split() -> AskAnswer? {
        // « J'ai le temps de rentrer ? » pendant la coupure : ce qu'il en reste.
        if says("le temps de rentrer", "le temps de passer chez moi", "le temps de dormir", "le temps de manger", "le temps de faire une sieste", "je reprends dans combien"), let current = AskService.gap(on: now, facts: facts, calendar: calendar), current.contains(now) {
            return reply("Il te reste \(Formatting.duration(minutes: Int(current.end.timeIntervalSince(now) / 60))), tu reprends à \(Formatting.clock(current.end, calendar: calendar)).", "D'après ton planning.")
        }
        guard words.contains("coupure") || words.contains("coupures"), !says("sans coupure"), !has("courant", "internet") else { return nil }
        if has("paye", "payee", "remuner") {
            return reply("Non, sauf si tu dois rester à disposition de ton taf.", "Là, c'est du temps de taf. À vérifier")
        }
        if words.contains("quoi"), !has("max", "duree", "limite", "droit") { return reply("Le trou entre tes deux services du même jour.", "Pas payé, sauf si tu restes à disposition. À vérifier") }
        let isAboutLength: Bool = has("max", "long", "duree", "limite")
        if asksRight || isAboutLength || says("deux coupures", "2 coupures") {
            let weekly: Double = facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0
            if weekly >= HorNoticeLaw.fullTimeWeeklyHours {
                return reply("À temps plein, la loi ne fixe pas de durée. Il te faut quand même 11 h de repos avant le lendemain.", "Ta convention peut dire mieux. À vérifier", "short_night")
            }
            return reply("À temps partiel, une seule par jour, de 2 h au plus, sauf accord.", "Café, hôtel, resto : jusqu'à 5 h si chaque service dure 3 h. À vérifier", source: sheet("F32428"))
        }
        if words.contains("combien"), words.contains("coupures") {
            let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")
            let days: Set<Date> = Set(LivedShifts.real(facts, calendar: calendar).filter { $0.start >= period.interval.start && $0.start < period.interval.end }.map { calendar.startOfDay(for: $0.start) })
            let count: Int = days.filter { AskService.gap(on: $0, facts: facts, calendar: calendar) != nil }.count
            return reply(count == 0 ? "Aucune coupure \(period.label)." : "\(DonneesText.plural(count, "coupure", "coupures")) \(period.label).", "D'après ton planning.")
        }
        let today: Date = calendar.startOfDay(for: now)
        let asked: Date? = says("aujourd hui") ? today : AskContext.nextDay(words, now: now, calendar: calendar)
        let day: Date
        if let asked = asked {
            day = asked
        } else {
            let ahead: [Date] = facts.shifts.filter { $0.end > now }.map { calendar.startOfDay(for: $0.start) }
            guard let next = Set(ahead).sorted().first(where: { AskService.gap(on: $0, facts: facts, calendar: calendar) != nil }) else { return reply("Aucune coupure prévue.", "D'après ton planning.") }
            day = next
        }
        let name: String = DonneesText.nearDay(day, now: now, calendar: calendar)
        guard let gap = AskService.gap(on: day, facts: facts, calendar: calendar) else { return reply("Pas de coupure \(name).", "D'après ton planning.") }
        let length: String = Formatting.duration(minutes: Int(gap.duration / 60))
        return reply("\(length) \(name), de \(Formatting.clock(gap.start, calendar: calendar)) à \(Formatting.clock(gap.end, calendar: calendar)).", "D'après ton planning.")
    }

    /// « Amplitude max » : du premier début à la dernière fin, coupure comprise.
    private func amplitude() -> AskAnswer? {
        guard words.contains("amplitude") else { return nil }
        return reply("13 h entre ton début et ta fin, coupure comprise.", "Il te faut 11 h de repos avant le lendemain, sauf accord. À vérifier", "short_night", source: sheet("F990"))
    }

    /// « Les 39 h, c'est payé comment ? »
    private func longWeek() -> AskAnswer? {
        guard has("paye", "payee", "remuner"), let said = words.first(where: { ["39h", "39", "37h", "37", "42h", "42", "43h", "43"].contains($0) }), let hours = Int(said.filter { $0.isNumber }), !has("euro", "facture"), !folded.contains("€") else { return nil }
        return reply("35 h au taux normal, puis \(hours - 35) h majorées.", "+25 % en principe, un accord peut descendre à 10 %. À vérifier", "pay", source: sheet("F2391"))
    }

    private func covers() -> AskAnswer? {
        guard words.contains("couverts"), words.contains("combien") else { return nil }
        return reply("Je compte tes heures, pas tes couverts.")
    }

    // MARK: Le repas, les pourboires, les extras

    private func meal() -> AskAnswer? {
        let boss: ContratSource = ContratSource(title: "boss.gouv.fr", url: "https://boss.gouv.fr/portail/accueil/autres-elements-de-remuneration/avantages-en-nature.html")
        if says("avantage en nature", "avantages en nature", "avantage nature") {
            return reply("Un repas ou un logement offert par ton taf. Il s'ajoute à ton brut, puis se retire du net : tu l'as déjà eu.", "Repère la ligne sur ta fiche de paie. À vérifier", source: boss)
        }
        let isFed: Bool = words.contains("nourri") || words.contains("nourrie") || words.contains("nourrir")
        let isMeal: Bool = has("repas") && (asksRight || has("offert", "gratuit", "fourni", "paye"))
        guard isFed || isMeal, !has("ticket", "titre", "cheque") else { return nil }
        return reply("En café, hôtel ou resto, oui : un repas si t'es là pendant le service, sinon une indemnité.", "Ailleurs, pas d'office : ta convention peut prévoir un repas ou une prime. À vérifier", source: boss)
    }

    private func tips() -> AskAnswer? {
        guard has("pourboire") || words.contains("tips"), !words.contains("combien"), !has("meilleur") else { return nil }
        if has("impot", "impos", "declar", "cotis") {
            // L'exonération s'arrête fin 2028.
            guard calendar.component(.year, from: now) <= 2028 else { return nil }
            return reply("Non, jusqu'à fin 2028, si tu gagnes moins de 1,6 fois le SMIC par mois.", "Laissés librement par les clients. À vérifier", "tips", source: sheet("F1225"))
        }
        let isAboutOwner: Bool = says("a moi", "a nous", "pour moi", "a qui") || has("garde", "gard", "prend", "partag", "patron", "chef")
        guard isAboutOwner || asksRight else { return nil }
        return reply("Ils vont en entier à ceux qui servent les clients, même payés par carte.", "Ton patron ne peut pas en garder. À vérifier", "tips",
                     source: ContratSource(title: "Code du travail, L3244-1", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000006902867"))
    }

    private func extra() -> AskAnswer? {
        guard says("en extra", "contrat d extra", "un extra", "des extras", "contrat extra"), !words.contains("combien"), !has("note", "ajoute") else { return nil }
        if has("droit", "prime", "conge", "precarite") {
            return reply("Ta paie, plus 10 % de congés payés à la fin.", "Pas de prime de précarité, sauf accord. À vérifier", source: sheet("F33693"))
        }
        guard has("quoi", "expliqu", "marche") else { return nil }
        return reply("Un CDD de quelques heures ou quelques jours, pour dépanner.", "10 % de congés payés à la fin, pas de prime de précarité sauf accord. À vérifier", source: sheet("F33693"))
    }

    // MARK: Ce qui se paie

    /// « On me retire 30 min de pause que je prends pas. »
    private func missedBreak() -> AskAnswer? {
        guard has("pause"), has("retir", "enlev", "decompt", "deduit", "deduis", "sucre"), !words.contains("comment"), !words.contains("rappel"), !words.contains("rappels") else { return nil }
        return reply("Une pause où tu bosses est du temps de taf, elle se paie.", "Note tes vraies pauses, ton dossier les garde. À vérifier", "proof_pack")
    }

    /// Le ménage après avoir dépointé.
    private func cleaning() -> AskAnswer? {
        guard has("menage", "nettoy", "rangement"), has("badg", "debadg", "point", "depoint", "paye", "payee") else { return nil }
        return reply("Le ménage fait partie du taf, il se paie comme le reste.", "Badge une fois que t'as vraiment fini. À vérifier")
    }

    private func nightPay() -> AskAnswer? {
        guard words.contains("nuit") || words.contains("nuits"), has("prime", "major"), !has("mineur") else { return nil }
        return reply("Souvent, selon ta convention. La loi impose une compensation aux travailleurs de nuit, du repos le plus souvent.", "Tes majorations se règlent dans Paie. À vérifier", "pay")
    }

    // MARK: La prochaine nuit

    private func nextNight() -> AskAnswer? {
        guard words.contains("nuit"), has("prochain") || (words.contains("quand") && has("boss", "travail", "taf")), !has("dor", "couch") else { return nil }
        let nights: [ShiftFact] = facts.shifts.filter { (s: ShiftFact) -> Bool in
            guard s.activity == .work, s.start > now else { return false }
            let from: Int = calendar.component(.hour, from: s.start) * 60 + calendar.component(.minute, from: s.start)
            return from < 5 * 60 || from + s.minutes >= 26 * 60
        }
        guard let next = nights.min(by: { $0.start < $1.start }) else { return reply("Aucune nuit prévue.", "D'après ton planning.") }
        return reply("\(DonneesText.capitalized(DonneesText.nearDay(next.start, now: now, calendar: calendar))), \(AskRules.span(next, calendar: calendar)).", "D'après ton planning.")
    }
}
