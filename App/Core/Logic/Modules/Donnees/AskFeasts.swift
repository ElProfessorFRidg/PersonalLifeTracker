import Foundation

/// « C'est quand Noël ? », « le prochain pont », « le changement d'heure » : la date, et si tu bosses ce jour-là. Pur.
struct AskFeasts {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private var today: Date { return calendar.startOfDay(for: now) }
    private var year: Int { return calendar.component(.year, from: now) }
    private var asksWhen: Bool { return words.contains("quand") || words.contains("date") || says("dans combien", "combien de jours", "combien de temps", "quel jour") }

    func answer() -> AskAnswer? {
        for one in [wishes, count, bridge, clocks, named] {
            if let found = one() { return found }
        }
        return nil
    }

    private var holidays: [PublicHoliday] {
        return [year, year + 1].flatMap { SchoolCalendarRules.publicHolidays(year: $0, calendar: calendar) }.sorted { $0.day < $1.day }
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    private func easter(_ year: Int) -> Date? { return FeastKind.easter(year, calendar: calendar) }

    /// Le jour nommé, dans une année donnée.
    private func feast() -> (name: String, on: (Int) -> Date?)? {
        if says("fete des meres") { return ("Fête des mères", { FeastKind.mothersDay($0, calendar: calendar) }) }
        if says("fete des peres") { return ("Fête des pères", { FeastKind.fathersDay($0, calendar: calendar) }) }
        if says("saint valentin", "st valentin") { return ("Saint-Valentin", { date($0, 2, 14) }) }
        if words.contains("halloween") { return ("Halloween", { date($0, 10, 31) }) }
        if says("fete de la musique") { return ("Fête de la musique", { date($0, 6, 21) }) }
        if says("reveillon de noel") { return ("Réveillon de Noël", { date($0, 12, 24) }) }
        if says("nouvel an", "jour de l an", "premier de l an") { return ("Jour de l'an", { date($0, 1, 1) }) }
        if words.contains("noel") { return ("Noël", { date($0, 12, 25) }) }
        if says("lundi de paques") { return ("Lundi de Pâques", { (one: Int) -> Date? in easter(one).flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } }) }
        if words.contains("paques") { return ("Pâques", { easter($0) }) }
        if words.contains("ascension") { return ("Ascension", { (one: Int) -> Date? in easter(one).flatMap { calendar.date(byAdding: .day, value: 39, to: $0) } }) }
        if words.contains("pentecote") { return ("Lundi de Pentecôte", { (one: Int) -> Date? in easter(one).flatMap { calendar.date(byAdding: .day, value: 50, to: $0) } }) }
        if words.contains("toussaint") { return ("Toussaint", { date($0, 11, 1) }) }
        if words.contains("armistice") { return ("Armistice", { date($0, 11, 11) }) }
        if says("fete nationale") { return ("Fête nationale", { date($0, 7, 14) }) }
        return nil
    }

    private func named() -> AskAnswer? {
        guard asksWhen, !has("vacance", "boss", "travail", "taf", "conge", "paye", "paie", "prime", "cadeau"), let feast = feast(),
              let day = [year, year + 1].compactMap({ feast.on($0) }).first(where: { $0 >= today }) else { return nil }
        let work: [String] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }.map { AskRules.span($0, calendar: calendar) }
        let title: String = DonneesText.capitalized(DonneesText.day(day, calendar: calendar))
        // « Dans combien de jours ? » : le nombre d'abord.
        let left: Int = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        return AskAnswer(text: words.contains("combien") && left > 1 ? "\(left) jours. \(title)." : "\(title), \(wait(day)).",
                         basis: work.isEmpty ? nil : "Taf prévu \(work.joined(separator: ", puis ")).", understood: true, moduleID: "holiday_outlook", feast: FeastKind.named(feast.name))
    }

    private func wait(_ day: Date) -> String {
        let left: Int = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        return left == 0 ? "c'est aujourd'hui" : (left == 1 ? "demain" : "dans \(left) jours")
    }

    /// « Combien de jours fériés cette année ? » : ceux qui restent, et ceux du lundi au vendredi.
    private func count() -> AskAnswer? {
        guard words.contains("combien"), has("ferie"), !has("boss", "travail", "taf", "paye", "gagn"), !words.contains("ai") else { return nil }
        let wanted: Int = words.compactMap { Int($0) }.first { (2020...2100).contains($0) } ?? (says("annee prochaine", "l an prochain") ? year + 1 : year)
        let all: [PublicHoliday] = SchoolCalendarRules.publicHolidays(year: wanted, calendar: calendar)
        let inWeek: Int = all.filter { ![1, 7].contains(calendar.component(.weekday, from: $0.day)) }.count
        let left: Int = all.filter { $0.day >= today }.count
        let basis: String? = wanted == year && left < all.count ? "Il en reste \(left)." : nil
        return AskAnswer(text: "\(all.count) en \(wanted), dont \(inWeek) du lundi au vendredi.", basis: basis, understood: true, moduleID: "holiday_outlook")
    }

    /// Un férié le mardi ou le jeudi : un jour posé en donne quatre.
    private func bridge() -> AskAnswer? {
        guard words.contains("pont") || words.contains("ponts"), asksWhen || has("prochain") || words.count <= 3 else { return nil }
        for one in holidays where one.day >= today {
            let weekday: Int = calendar.component(.weekday, from: one.day)
            guard weekday == 3 || weekday == 5, let gap = calendar.date(byAdding: .day, value: weekday == 3 ? -1 : 1, to: one.day), gap >= today else { continue }
            return AskAnswer(text: "\(one.name), \(DonneesText.day(one.day, calendar: calendar)). Pose le \(DonneesText.day(gap, calendar: calendar)), ça fait 4 jours.", basis: nil, understood: true, moduleID: "holiday_outlook", feast: .bridge)
        }
        return nil
    }

    /// « Bonne année ! », « joyeux Noël » : on répond, avec le dessin de la fête.
    private func wishes() -> AskAnswer? {
        guard words.count <= 6, !words.contains("quand"), !words.contains("combien"), words.first == "bon" || words.first == "bonne" || words.first?.hasPrefix("joyeu") == true else { return nil }
        func back(_ text: String, _ basis: String? = nil, _ feast: FeastKind) -> AskAnswer { return AskAnswer(text: text, basis: basis, understood: true, moduleID: "", feast: feast) }
        if says("bonne annee") {
            // En janvier on parle de l'année d'avant, en décembre de celle qui finit.
            let past: Int = calendar.component(.month, from: now) <= 6 ? year - 1 : year
            guard let first = date(past, 1, 1) else { return back("Bonne année à toi aussi !", nil, .newYear) }
            let minutes: Int = facts.minutes(in: FactPeriods.year(first, calendar: calendar), activity: .work, now: now, calendar: calendar)
            return back("Bonne année à toi aussi !", minutes >= 60 ? "T'as fait \(DonneesText.plural(minutes / 60, "heure", "heures")) de taf en \(past)." : nil, .newYear)
        }
        if words.contains("noel") || says("joyeuses fetes", "bonnes fetes") { return back(words.contains("noel") ? "Joyeux Noël à toi aussi !" : "Joyeuses fêtes à toi aussi !", nil, .tree) }
        if words.contains("reveillon") { return back("Bon réveillon à toi aussi !", nil, now < (date(year, 12, 26) ?? now) ? .tree : .newYear) }
        if words.contains("paques") { return back("Joyeuses Pâques à toi aussi !", nil, .easter) }
        if says("saint valentin", "st valentin") { return back("Bonne Saint-Valentin à toi aussi !", nil, .heart) }
        if words.contains("halloween") { return back("Joyeux Halloween à toi aussi !", nil, .pumpkin) }
        return nil
    }

    /// « On change d'heure quand ? »
    private func clocks() -> AskAnswer? {
        guard says("changement d heure", "change d heure", "heure d ete", "heure d hiver"), !words.contains("paye"), let next = calendar.timeZone.nextDaylightSavingTimeTransition(after: now) else { return nil }
        let gains: Bool = calendar.timeZone.daylightSavingTimeOffset(for: next.addingTimeInterval(3_600)) == 0
        return AskAnswer(text: "\(DonneesText.capitalized(DonneesText.day(next, calendar: calendar))), \(wait(calendar.startOfDay(for: next))).",
                         basis: gains ? "Une heure de sommeil en plus." : "Une heure de sommeil en moins.", understood: true)
    }
}
