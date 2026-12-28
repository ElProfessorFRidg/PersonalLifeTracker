import Foundation

/// Les calculs qu'on ferait sur la calculette : « 12 h à 13 € », « 7h30 en décimal », « combien à la minute ». Pur.
struct AskSums {
    let words: [String]
    let folded: String
    let question: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    let netRatio: Double?
    let money: (Double) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String?, _ moduleID: String) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID)
    }
    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }
    private var rate: Double? { return contract.flatMap { facts.hourlyGross(on: now, contract: $0) } }
    private var asksMoney: Bool { return has("gagn", "touch", "rapport", "salaire", "paye") }
    private func pay(_ gross: Double) -> String {
        guard let ratio = netRatio else { return "\(money(gross)) brut" }
        return "\(money(gross * ratio / 100)) net (\(money(gross)) brut)"
    }

    func answer() -> AskAnswer? {
        for one in [hoursTimesRate, grossOrNet, bareNet, hoursEachWeek, decimal, eachMinute, eachYear, weeksWorked, nextBigWeek] {
            if let found = one() { return found }
        }
        return nil
    }

    /// Le texte avec ses virgules : `words` les a perdues.
    private var typed: String { return " " + question.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_FR")) + " " }

    private static func number(_ text: String) -> Double? { return Double(text.replacingOccurrences(of: ",", with: ".")) }

    /// « 12 h à 13 € », « 7h30 à 12,50 euros ».
    private func hoursTimesRate() -> AskAnswer? {
        guard let found = DonneesText.matches("[^0-9.,](\\d{1,3}(?:[.,]\\d{1,2})?) ?(?:heures?|h)(?: ?([0-5]\\d))? (?:de taf |de travail )?(?:a|x|payees?|payees? a) (\\d{1,2}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles|e )", in: typed).first,
              found.count > 3, let whole = AskSums.number(found[1]), let price = AskSums.number(found[3]), whole > 0, price >= 4 else { return nil }
        let length: Int = Int((whole * 60).rounded()) + (Int(found[2]) ?? 0)
        return reply("\(pay(price * Double(length) / 60)).", "\(Formatting.duration(minutes: length)) à \(money(price)), sans majoration.", "simulator")
    }

    /// « 1000 brut ça fait combien net ? », et dans l'autre sens.
    private func grossOrNet() -> AskAnswer? {
        guard words.contains("brut"), words.contains("net"), has("combien", "fait", "convert", "donne", "en"),
              let found = DonneesText.matches("[^0-9.,](\\d{1,3} \\d{3}|\\d{1,5}(?:[.,]\\d{1,2})?) ?(?:€|euros?|balles|e)? ?(?:de l'heure |de l heure |par mois )?(?:en )?(brut|net)", in: typed).first,
              found.count > 2, let value = AskSums.number(found[1].replacingOccurrences(of: " ", with: "")), value > 0 else { return nil }
        let ratio: Double = netRatio ?? PayPreferences.defaultNetRatio * 100
        guard ratio > 0 else { return nil }
        let isGross: Bool = found[2] == "brut"
        return reply("Environ \(money(isGross ? value * ratio / 100 : value * 100 / ratio)) \(isGross ? "net" : "brut").", "Estimation avant impôt : tu gardes \(Int(ratio.rounded()))\u{00A0}% du brut.", "pay")
    }

    /// « Net de 12,02 », « 12,02 en net » : sans rien d'autre, c'est du brut à convertir.
    private func bareNet() -> AskAnswer? {
        guard !words.contains("brut"), words.count <= 6,
              let found = DonneesText.matches("^\\s*(?:(?:le |en )?net (?:de |pour )?(\\d{1,5}(?:[.,]\\d{1,2})?)|(\\d{1,5}(?:[.,]\\d{1,2})?) ?(?:€|euros?)? en net)[ ?]*$", in: typed).first,
              found.count > 2, let value = AskSums.number(found[1].isEmpty ? found[2] : found[1]), value > 0 else { return nil }
        let ratio: Double = netRatio ?? PayPreferences.defaultNetRatio * 100
        return ratio > 0 ? reply("Environ \(money(value * ratio / 100)) net.", "Estimation avant impôt : tu gardes \(Int(ratio.rounded()))\u{00A0}% du brut.", "pay") : nil
    }

    /// « Si je bosse 20 h par semaine, je gagne combien par mois ? » : 52 semaines sur 12 mois, à ton taux.
    private func hoursEachWeek() -> AskAnswer? {
        guard words.contains("combien"), !words.contains("ai"), says("par mois", "au mois", "dans le mois", "a la fin du mois"), let rate = rate,
              let found = DonneesText.matches("[^0-9.,](\\d{1,2}) ?(?:heures?|h)(?: ?([0-5]\\d))? (?:par|la|/) ?semaine", in: typed).first, found.count > 2, let whole = Int(found[1]), whole > 0 else { return nil }
        let length: Int = whole * 60 + (Int(found[2]) ?? 0)
        return reply("Environ \(pay(rate * Double(length) / 60 * 52 / 12)) par mois.", "\(Formatting.duration(minutes: length)) par semaine à ton taux. Estimation", "simulator")
    }

    /// Sur une fiche de paie, 7,5 h veut dire 7 h 30.
    private func decimal() -> AskAnswer? {
        if has("decimal", "centieme"), let found = DonneesText.matches("[^0-9.,](\\d{1,3}) ?(?:heures?|h) ?([0-5]\\d)[^0-9]", in: typed).first, found.count > 2, let hours = Int(found[1]), let minutes = Int(found[2]) {
            let value: Int = Int((Double(minutes) * 100 / 60).rounded())
            let digits: String = value % 10 == 0 ? "\(value / 10)" : (value < 10 ? "0\(value)" : "\(value)")
            return reply(value == 0 ? "\(hours) h." : "\(hours),\(digits) h.", nil, "simulator")
        }
        guard let found = DonneesText.matches("[^0-9.,](\\d{1,3}[.,]\\d{1,2}) ?(?:heures?|h)[^0-9a-z]", in: typed).first, found.count > 1, let value = AskSums.number(found[1]), value > 0,
              has("combien", "fait", "decimal", "centieme") || says("en heures", "en heure", "en minutes", "c est quoi", "ca donne") else { return nil }
        let length: Int = Int((value * 60).rounded())
        let clock: String = Formatting.duration(minutes: length)
        guard has("combien") || asksMoney, let rate = rate, !says("en heures", "en heure", "en minutes") else { return reply("\(clock).", nil, "simulator") }
        return reply("\(clock), environ \(pay(rate * Double(length) / 60)).", "Sans majoration ni prime.", "simulator")
    }

    /// « Combien je gagne à la minute ? » : pour rire, mais juste.
    private func eachMinute() -> AskAnswer? {
        guard asksMoney, says("a la minute", "par minute", "la minute", "chaque minute"), let rate = rate, rate > 0 else { return nil }
        return reply("\(pay(rate / 60)).", "\(money(1)) toutes les \(max(1, Int((60 / rate).rounded()))) minutes.", "simulator")
    }

    /// « Combien je gagne par an ? » : ton contrat sur 52 semaines, pas ce qui est tombé depuis janvier.
    private func eachYear() -> AskAnswer? {
        let isYearly: Bool = says("salaire annuel", "brut annuel", "revenu annuel", "ca fait par an")
        guard isYearly || asksMoney && says("par an", "en un an", "en 1 an", "par annee", "a l annee", "sur un an", "sur une annee"), !words.contains("ai"), let hours = contract?.weeklyHours, hours > 0, let rate = rate else { return nil }
        return reply("Environ \(pay(rate * hours * 52)).", "\(Formatting.duration(minutes: Int((hours * 60).rounded()))) par semaine, congés payés compris. Estimation", "simulator")
    }

    /// « Combien de semaines j'ai bossé ? »
    private func weeksWorked() -> AskAnswer? {
        guard says("combien de semaines"), has("boss", "travail", "taf"), words.contains("ai") else { return nil }
        let period: AskPeriod? = AskRules.period(words.filter { $0 != "semaines" }, now: now, calendar: calendar)
        let done: [SessionFact] = facts.sessions.filter { (one: SessionFact) -> Bool in
            one.activity == .work && one.start <= now && (period.map { $0.interval.contains(one.start) } ?? true)
        }
        guard let first = done.map({ $0.start }).min() else { return nil }
        let count: Int = Set(done.map { PlanningRules.weekStart(for: $0.start, calendar: calendar) }).count
        return reply("\(DonneesText.plural(count, "semaine", "semaines")).", period?.label ?? "Depuis le \(DonneesText.day(first, calendar: calendar)).", "recaps")
    }

    /// « C'est quand ma prochaine grosse semaine ? » : la plus chargée de celles déjà au planning.
    private func nextBigWeek() -> AskAnswer? {
        guard words.contains("semaine"), has("prochain"), has("gross", "charge", "dure", "pire", "intense"), !says("semaine prochaine") else { return nil }
        var weeks: [Date: Int] = [:]
        for one in facts.shifts where one.activity == .work && one.start > now { weeks[PlanningRules.weekStart(for: one.start, calendar: calendar), default: 0] += one.minutes }
        guard let top = weeks.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }) else { return reply("Rien de prévu au taf.", nil, "load_forecast") }
        return reply("Celle du \(DonneesText.day(top.key, calendar: calendar)) : \(Formatting.duration(minutes: top.value)).", "D'après ton planning dans l'app.", "load_forecast")
    }
}
