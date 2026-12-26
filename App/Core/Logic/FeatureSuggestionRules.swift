import Foundation

/// Une fonction coupée qui servirait maintenant, et ce qui le montre dans tes données.
struct FeatureSuggestion: Equatable, Identifiable {
    let moduleID: String
    /// La question posée : « Un réveil réglé sur ton planning ? »
    let title: String
    let reason: String

    var id: String { return moduleID }
}

/// Propose une fonction quand les données montrent qu'elle servirait. Une à la fois, jamais deux fois la même. Pur.
enum FeatureSuggestionRules {
    /// Après une réponse, rien de nouveau avant deux jours.
    static let quietDays: Int = 2
    static let earlyHour: Int = 10
    static let longDaySeconds: TimeInterval = 6 * 3600
    static let shortRestSeconds: TimeInterval = 11 * 3600
    static let minKm: Double = 1

    /// `answered` : fonctions déjà proposées, acceptées ou non.
    static func next(facts: AppFacts, active: Set<String>, answered: Set<String>, lastAnswer: Date?, isBac: Bool = false, exam: Date? = nil, payday: Date? = nil, now: Date,
                     calendar: Calendar) -> FeatureSuggestion? {
        if let last = lastAnswer, let ready = calendar.date(byAdding: .day, value: quietDays, to: last), now < ready { return nil }
        let checks: [(String, (AppFacts, Date, Calendar) -> FeatureSuggestion?)] = [
            ("parcoursup", isBac ? parcoursup : { (_: AppFacts, _: Date, _: Calendar) in nil }), ("job_hunt", jobHunt),
            ("wake_alarm", wake), ("travel_departure", departure), ("short_night", shortNight), ("vacation_mode", vacation), ("resolutions", resolution), ("big_day", bigDay), ("multi_employer", employers),
            ("internship_log", internship), ("breaks", breaks), ("multi_site", sites), ("rest_alert", streak), ("shopping_list", groceries), ("wallet_cards", cards), ("till_codes", till),
            ("until_payday", { (_: AppFacts, now: Date, calendar: Calendar) in untilPayday(payday, now: now, calendar: calendar) }),
            ("flashcards", { (_: AppFacts, now: Date, calendar: Calendar) in flashcards(exam, now: now, calendar: calendar) }), ("homework", homework), ("morning_brief", brief)
        ]
        for (id, check) in checks where !active.contains(id) && !answered.contains(id) {
            if let found = check(facts, now, calendar) { return found }
        }
        return nil
    }

    // MARK: Règles

    private static func upcoming(_ facts: AppFacts, days: Int, now: Date, calendar: Calendar) -> [ShiftFact] {
        let end: Date = calendar.date(byAdding: .day, value: days, to: now) ?? now
        return facts.shifts.filter { $0.start > now && $0.start < end && ($0.activity == .work || $0.activity == .education) }.sorted { $0.start < $1.start }
    }

    private static func label(_ s: ShiftFact, calendar: Calendar) -> String {
        return "\(DonneesText.capitalized(DonneesText.day(s.start, calendar: calendar))), \(s.activity.title) à \(Formatting.clock(s.start, calendar: calendar))"
    }

    /// Les vœux ne pardonnent pas l'oubli : proposé un mois avant l'ouverture, jusqu'à la confirmation.
    private static func parcoursup(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard let step = Parcoursup.next(now: now, calendar: calendar), ["open", "wishes", "confirm"].contains(step.id) else { return nil }
        let days: Int = Parcoursup.days(to: step, now: now, calendar: calendar)
        if days > 30 && step.id == "open" { return nil }
        let when: String = days == 0 ? "aujourd'hui" : (days == 1 ? "demain" : "dans \(days) jours")
        return FeatureSuggestion(moduleID: "parcoursup", title: "Te rappeler les dates de Parcoursup ?", reason: "\(step.title), \(when)")
    }

    /// Le contrat finit bientôt, ou vient de finir, et rien ne le remplace.
    private static func jobHunt(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard let end = JobHunt.lastEnd(facts.contracts, now: now, calendar: calendar) else { return nil }
        return FeatureSuggestion(moduleID: "job_hunt", title: "Suivre tes candidatures ?", reason: end.reason)
    }

    /// Autour du Nouvel An, et seulement si les heures ont quelque chose à dire.
    private static func resolution(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let parts: DateComponents = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day, (month == 12 && day >= 26) || (month == 1 && day <= 10) else { return nil }
        let past: Resolutions.Past = Resolutions.Past(facts: facts, now: now, calendar: calendar)
        guard let offer = Resolutions.offers(facts: facts, past: past, now: now, calendar: calendar).first(where: { $0.basis != nil && $0.kind != .weeklyHours }) else { return nil }
        let title: String = Resolutions.title(Resolution(kind: offer.kind, target: offer.target, start: now))
        return FeatureSuggestion(moduleID: Resolutions.moduleID, title: "Une résolution pour \(month == 12 ? year + 1 : year) ?", reason: "\(title), \(Resolutions.rhythm(offer.kind))")
    }

    /// Un congé posé dans les deux mois : on compte les jours. La dernière semaine est à `vacation`.
    private static func bigDay(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let today: Date = calendar.startOfDay(for: now)
        guard let start = facts.leaves.filter({ $0.isVacation && $0.startDay > today }).map({ $0.startDay }).min(),
              let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: start)).day, (8...60).contains(days) else { return nil }
        return FeatureSuggestion(moduleID: "big_day", title: "Compter les jours avant tes congés ?", reason: "Dans \(days) jours")
    }

    /// Deux matins qui commencent tôt dans la semaine.
    private static func wake(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        var seen: Set<Date> = []
        let mornings: [ShiftFact] = upcoming(facts, days: 7, now: now, calendar: calendar).filter { (s: ShiftFact) -> Bool in
            let day: Date = calendar.startOfDay(for: s.start)
            return seen.insert(day).inserted && calendar.component(.hour, from: s.start) < earlyHour
        }
        guard mornings.count >= 2, let first = mornings.first else { return nil }
        return FeatureSuggestion(moduleID: "wake_alarm", title: "Un réveil réglé sur ton planning ?", reason: label(first, calendar: calendar))
    }

    private static func departure(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard let home = facts.places.first(where: { $0.type == .domicile && $0.latitude != 0 }) else { return nil }
        for shift in upcoming(facts, days: 7, now: now, calendar: calendar) {
            guard let place = facts.place(shift.placeID), place.type != .domicile, place.latitude != 0 else { continue }
            let km: Double = ArgentTravel.straightKm(lat1: home.latitude, lon1: home.longitude, lat2: place.latitude, lon2: place.longitude)
            if km < minKm { continue }
            return FeatureSuggestion(moduleID: "travel_departure", title: "Te dire quand partir ?",
                                     reason: "\(label(shift, calendar: calendar)), \(place.name)")
        }
        return nil
    }

    private static func shortNight(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let list: [ShiftFact] = upcoming(facts, days: 14, now: now, calendar: calendar)
        for (a, b) in zip(list, list.dropFirst()) where b.start.timeIntervalSince(a.end) < shortRestSeconds {
            guard ShortNightRules.containsNight(from: a.end, to: b.start, calendar: calendar) else { continue }
            return FeatureSuggestion(moduleID: "short_night", title: "Te prévenir des nuits courtes ?",
                                     reason: "\(DonneesText.capitalized(DonneesText.day(a.start, calendar: calendar))), fin à \(Formatting.clock(a.end, calendar: calendar)), reprise à \(Formatting.clock(b.start, calendar: calendar))")
        }
        return nil
    }

    /// Un congé de trois jours ou plus qui commence dans la semaine, ou en cours.
    private static func vacation(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let today: Date = calendar.startOfDay(for: now)
        let soon: Date = calendar.date(byAdding: .day, value: 7, to: today) ?? today
        guard let leave = facts.leaves.first(where: { $0.isVacation && $0.endDay > today && $0.startDay <= soon
            && (calendar.dateComponents([.day], from: $0.startDay, to: $0.endDay).day ?? 0) >= 2 }) else { return nil }
        return FeatureSuggestion(moduleID: "vacation_mode", title: "Mettre le suivi en pause pendant ton congé ?",
                                 reason: "Du \(DonneesText.day(leave.startDay, calendar: calendar)) au \(DonneesText.day(leave.endDay, calendar: calendar))")
    }

    /// Les derniers jours avant le virement, ceux où ça compte.
    private static func untilPayday(_ payday: Date?, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard let payday = payday, let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: payday).day, (2...12).contains(days) else { return nil }
        return FeatureSuggestion(moduleID: "until_payday", title: "Combien par jour jusqu'à la paie ?", reason: "Elle tombe \(DonneesText.day(payday, calendar: calendar))")
    }

    private static func current(_ facts: AppFacts, now: Date) -> [ContractFact] {
        return facts.contracts.filter { $0.start <= now && ($0.end ?? .distantFuture) >= now }
    }

    private static func employers(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        var names: [String] = []
        for c in current(facts, now: now) {
            if let name = c.employerName, !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        if names.count < 2 { return nil }
        return FeatureSuggestion(moduleID: "multi_employer", title: "Séparer tes employeurs ?", reason: names.prefix(3).joined(separator: ", "))
    }

    private static func internship(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard let c = current(facts, now: now).first(where: { $0.kind == .stage || $0.kind == .apprentissage }) else { return nil }
        return FeatureSuggestion(moduleID: "internship_log", title: "Tenir ton carnet de \(c.kind == .stage ? "stage" : "bord d'alternance") ?",
                                 reason: [c.kind.title, c.employerName].compactMap { $0 }.joined(separator: ", "))
    }

    private static func recentWork(_ facts: AppFacts, now: Date, calendar: Calendar) -> [SessionFact] {
        let from: Date = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        return facts.sessions.filter { $0.activity == .work && $0.end != nil && $0.start >= from }
    }

    /// Au-delà de 6 h, une pause est prévue : trois longues journées sans en avoir noté une.
    private static func breaks(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let long: [SessionFact] = recentWork(facts, now: now, calendar: calendar).filter { $0.unpaid.isEmpty && ($0.end ?? $0.start).timeIntervalSince($0.start) >= longDaySeconds }
        if long.count < 3 { return nil }
        return FeatureSuggestion(moduleID: "breaks", title: "Noter tes pauses ?", reason: "\(long.count) journées de plus de 6 h en un mois")
    }

    private static func sites(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let list: [SessionFact] = recentWork(facts, now: now, calendar: calendar)
        for (a, b) in zip(list, list.dropFirst()) where calendar.isDate(a.start, inSameDayAs: b.start) {
            guard let from = facts.place(a.placeID), let to = facts.place(b.placeID), from.id != to.id else { continue }
            return FeatureSuggestion(moduleID: "multi_site", title: "Compter le trajet entre deux sites ?",
                                     reason: "\(DonneesText.capitalized(DonneesText.day(a.start, calendar: calendar))), \(from.name) puis \(to.name)")
        }
        return nil
    }

    /// Six jours de taf d'affilée dans le planning à venir.
    private static func streak(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let days: [Date] = Array(Set(upcoming(facts, days: 21, now: now, calendar: calendar).filter { $0.activity == .work }.map { calendar.startOfDay(for: $0.start) })).sorted()
        var count: Int = 0
        var previous: Date? = nil
        for day in days {
            let follows: Bool = previous.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }.map { calendar.isDate($0, inSameDayAs: day) } ?? false
            count = follows ? count + 1 : 1
            previous = day
            if count == 6 {
                return FeatureSuggestion(moduleID: "rest_alert", title: "Surveiller tes jours de repos ?",
                                         reason: "6 jours d'affilée jusqu'au \(DonneesText.day(day, calendar: calendar))")
            }
        }
        return nil
    }

    /// Trois passages au magasin dans le mois : la liste a sa place à l'entrée.
    private static func groceries(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let from: Date = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        let visits: [SessionFact] = facts.sessions.filter { $0.activity == .shopping && $0.start >= from && $0.start <= now }
        guard visits.count >= 3, let last = visits.max(by: { $0.start < $1.start }) else { return nil }
        let place: String = facts.place(last.placeID).map { ", \($0.name)" } ?? ""
        return FeatureSuggestion(moduleID: "shopping_list", title: "Ta liste de courses à l'entrée du magasin ?", reason: "\(visits.count) passages en un mois\(place)")
    }

    /// Quatre passages au même magasin dans le mois : sa carte sert à chaque fois.
    private static func cards(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let from: Date = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        let visits: [SessionFact] = facts.sessions.filter { $0.activity == .shopping && $0.start >= from && $0.start <= now }
        let shops: [(name: String, count: Int)] = Dictionary(grouping: visits, by: { $0.placeID }).compactMap { (id: UUID?, found: [SessionFact]) -> (name: String, count: Int)? in
            guard found.count >= 4, let place = facts.place(id) else { return nil }
            return (name: place.name, count: found.count)
        }
        guard let best = shops.max(by: { ($0.count, $1.name) < ($1.count, $0.name) }) else { return nil }
        return FeatureSuggestion(moduleID: WalletCards.moduleID, title: "Ta carte de fidélité dans l'app ?", reason: "\(best.count) passages en un mois, \(best.name)")
    }

    /// Les premières semaines dans un magasin : c'est là que les codes s'apprennent.
    private static func till(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        let recent: [ContractFact] = facts.contracts.filter { (one: ContractFact) -> Bool in
            one.start <= now && now.timeIntervalSince(one.start) < 45 * 86_400 && (one.end.map { $0 > now } ?? true)
        }
        let names: [String] = recent.flatMap { (one: ContractFact) -> [String] in one.placeIDs.compactMap { facts.place($0)?.name } + [one.employerName].compactMap { $0 } }
        guard let shop = names.first(where: { TillCodes.isShop($0) }) else { return nil }
        return FeatureSuggestion(moduleID: TillCodes.moduleID, title: "Les codes de caisse à retenir ?", reason: "Tu débutes, \(shop)")
    }

    /// Un examen dans le mois : il reste le temps de revoir chaque fiche plusieurs fois.
    private static func flashcards(_ exam: Date?, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard let exam = exam, let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: exam)).day,
              (3...30).contains(days) else { return nil }
        return FeatureSuggestion(moduleID: "flashcards", title: "Apprendre avec des fiches ?", reason: "Ton examen est dans \(days) jours")
    }

    /// Des cours arrivent : les devoirs suivent.
    private static func homework(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard let next = upcoming(facts, days: 3, now: now, calendar: calendar).first(where: { $0.activity == .education }) else { return nil }
        return FeatureSuggestion(moduleID: "homework", title: "Noter tes devoirs ?", reason: label(next, calendar: calendar))
    }

    private static func brief(_ facts: AppFacts, now: Date, calendar: Calendar) -> FeatureSuggestion? {
        guard facts.sessions.count >= 10, let first = upcoming(facts, days: 2, now: now, calendar: calendar).first else { return nil }
        return FeatureSuggestion(moduleID: "morning_brief", title: "Ta journée résumée chaque matin ?", reason: label(first, calendar: calendar))
    }
}
