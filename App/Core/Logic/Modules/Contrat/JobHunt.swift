import Foundation

/// Tes candidatures, gardées ici seulement.
struct JobHuntData: Codable, Equatable {
    enum State: String, Codable, CaseIterable {
        case sent, interview, yes, no

        var title: String {
            switch self {
            case .sent: return "Envoyée"
            case .interview: return "Entretien"
            case .yes: return "C'est oui"
            case .no: return "Refus"
            }
        }
    }

    struct Application: Codable, Equatable, Identifiable {
        var id: String = UUID().uuidString
        var name: String
        var sent: Date
        var followedUp: Date? = nil
        var interview: Date? = nil
        var state: State = .sent
    }

    var applications: [Application] = []

    static func load() -> JobHuntData {
        let file: JSONFileStore<JobHuntData> = ArgentStore.file("job_hunt")
        return file.load(defaultValue: JobHuntData())
    }

    func save() {
        let file: JSONFileStore<JobHuntData> = ArgentStore.file("job_hunt")
        file.save(self)
    }
}

/// Qui relancer, quand, et où en est chaque candidature. Pur.
enum JobHunt {
    /// Une semaine sans réponse : c'est le moment de relancer.
    static let wait: Int = 7

    /// Le contrat finit bientôt, ou vient de finir, et rien ne le remplace.
    static func lastEnd(_ contracts: [ContractFact], now: Date, calendar: Calendar) -> (date: Date, reason: String)? {
        guard let last = contracts.filter({ $0.end != nil }).max(by: { ($0.end ?? $0.start) < ($1.end ?? $1.start) }), let end = last.end,
              !contracts.contains(where: { $0.end == nil }), calendar.startOfDay(for: last.start) <= now else { return nil }
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: end)).day ?? 99
        guard (-60...45).contains(days) else { return nil }
        return (end, ending(last, end: end, days: days, calendar: calendar))
    }

    private static func ending(_ one: ContractFact, end: Date, days: Int, calendar: Calendar) -> String {
        let isMission: Bool = one.kind == .interim
        if days < 0 { return "\(isMission ? "Mission finie" : "Contrat fini") le \(DonneesText.day(end, calendar: calendar))" }
        return "\(isMission ? "Ta mission" : "Ton contrat") finit \(days == 0 ? "aujourd'hui" : days == 1 ? "demain" : "dans \(days) jours")"
    }

    /// Le contrat dont la dernière paie arrive : celui en cours s'il finit bientôt, sinon le dernier fini. Une mission pas commencée ne finit pas.
    static func lastPay(_ contracts: [ContractFact], now: Date, calendar: Calendar) -> (date: Date, reason: String)? {
        let today: Date = calendar.startOfDay(for: now)
        let begun: [ContractFact] = contracts.filter { calendar.startOfDay(for: $0.start) <= today }
        if begun.contains(where: { $0.end == nil }) { return nil }
        func days(_ end: Date) -> Int { return calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: end)).day ?? 99 }
        func isLive(_ one: ContractFact) -> Bool { return one.end.map { days($0) >= 0 } ?? false }
        let live: ContractFact? = begun.filter(isLive).min { ($0.end ?? $0.start) < ($1.end ?? $1.start) }
        guard let one = live ?? begun.max(by: { ($0.end ?? $0.start) < ($1.end ?? $1.start) }), let end = one.end else { return nil }
        let left: Int = days(end)
        let length: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: one.start), to: calendar.startOfDay(for: end)).day ?? 0
        // Une mission de cinq jours : deux jours avant suffisent.
        guard left >= -30, left <= min(20, max(1, length / 2)) else { return nil }
        return (end, ending(one, end: end, days: left, calendar: calendar))
    }

    static func daysSince(_ date: Date, now: Date, calendar: Calendar) -> Int {
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0)
    }

    /// On relance une fois, pas plus.
    static func isDue(_ one: JobHuntData.Application, now: Date, calendar: Calendar) -> Bool {
        return one.state == .sent && one.followedUp == nil && daysSince(one.sent, now: now, calendar: calendar) >= wait
    }

    static func isWaiting(_ one: JobHuntData.Application) -> Bool {
        return one.state == .sent || one.state == .interview
    }

    /// À relancer, puis les entretiens qui arrivent, puis les plus récentes. Les réponses reçues à la fin.
    static func ordered(_ data: JobHuntData, now: Date, calendar: Calendar) -> [JobHuntData.Application] {
        func rank(_ one: JobHuntData.Application) -> Int {
            switch one.state {
            case .yes: return 0
            case .interview: return 1
            case .sent: return isDue(one, now: now, calendar: calendar) ? 2 : 3
            case .no: return 4
            }
        }
        return data.applications.sorted { (a: JobHuntData.Application, b: JobHuntData.Application) -> Bool in
            let left: Int = rank(a)
            let right: Int = rank(b)
            if left != right { return left < right }
            if left == 1 { return (a.interview ?? .distantFuture) < (b.interview ?? .distantFuture) }
            if a.sent != b.sent { return left == 2 ? a.sent < b.sent : a.sent > b.sent }
            return a.id < b.id
        }
    }

    /// « Envoyée il y a 9 jours », « Demain à 14:00 ».
    static func status(_ one: JobHuntData.Application, now: Date, calendar: Calendar) -> String {
        switch one.state {
        case .sent:
            if let again = one.followedUp { return "Relancée " + ago(daysSince(again, now: now, calendar: calendar)) }
            return "Envoyée " + ago(daysSince(one.sent, now: now, calendar: calendar))
        case .interview:
            guard let date = one.interview else { return "Date à choisir" }
            if date < now { return "Passé " + ago(daysSince(date, now: now, calendar: calendar)) }
            let left: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
            let day: String = left == 0 ? "Aujourd'hui" : (left == 1 ? "Demain" : DonneesText.capitalized(DonneesText.day(date, calendar: calendar)))
            return "\(day) à \(Formatting.clock(date, calendar: calendar))"
        case .yes, .no:
            return "Envoyée " + ago(daysSince(one.sent, now: now, calendar: calendar))
        }
    }

    private static func ago(_ days: Int) -> String {
        if days == 0 { return "aujourd'hui" }
        return days == 1 ? "hier" : "il y a \(days) jours"
    }

    /// Place sur la piste, de l'envoi (0) au oui (1). Le temps qui passe fait avancer un peu.
    static func progress(_ one: JobHuntData.Application, now: Date, calendar: Calendar) -> Double {
        switch one.state {
        case .sent:
            if one.followedUp != nil { return 0.5 }
            return 0.12 + 0.26 * min(1, Double(daysSince(one.sent, now: now, calendar: calendar)) / Double(wait))
        case .interview: return 0.74
        case .yes: return 1
        case .no: return 0
        }
    }

    /// Un créneau de taf ou de cours pendant l'entretien, compté une heure.
    static func conflict(_ date: Date, facts: AppFacts) -> ShiftFact? {
        let end: Date = date.addingTimeInterval(3600)
        return facts.shifts.first { ($0.activity == .work || $0.activity == .education) && $0.start < end && $0.end > date }
    }

    /// Prêt à envoyer, au vouvoiement : il part chez un employeur.
    static func message(_ one: JobHuntData.Application, calendar: Calendar) -> String {
        return "Bonjour,\n\nJe vous ai envoyé ma candidature le \(DonneesText.day(one.sent, calendar: calendar)). Le poste m'intéresse toujours et je reste disponible pour en parler.\n\nBonne journée"
    }

    // MARK: Planning

    /// Marque les créneaux posés par les entretiens : eux seuls sont déplacés ou retirés.
    static let shiftSource: String = "job_hunt"

    struct Slot: Hashable {
        let start: Date
        let note: String
    }

    /// Les entretiens à venir, une heure chacun. Un entretien passé reste où il est.
    static func slots(_ data: JobHuntData, now: Date) -> Set<Slot> {
        return Set(data.applications.compactMap { (one: JobHuntData.Application) -> Slot? in
            guard one.state == .interview, let date = one.interview, date > now else { return nil }
            return Slot(start: date, note: "Entretien, \(one.name)")
        })
    }

    // MARK: Rappels

    /// La relance à 11 h le septième jour, le lundi si ça tombe un dimanche. Un entretien : la veille à 18 h et deux heures avant.
    static func reminders(_ data: JobHuntData, now: Date, calendar: Calendar) -> [ModuleReminder] {
        var list: [ModuleReminder] = []
        for one in data.applications {
            if one.state == .sent, one.followedUp == nil,
               let week = calendar.date(byAdding: .day, value: wait, to: calendar.startOfDay(for: one.sent)),
               let day = calendar.date(byAdding: .day, value: calendar.component(.weekday, from: week) == 1 ? 1 : 0, to: week),
               let date = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: day) {
                list.append(ModuleReminder(key: "\(one.id)-again", date: date, title: "Relance \(one.name)", body: "Une semaine sans réponse. Le message est prêt."))
            }
            if one.state == .interview, let interview = one.interview {
                let hour: String = Formatting.clock(interview, calendar: calendar)
                if let eve = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: interview)),
                   let date = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: eve) {
                    list.append(ModuleReminder(key: "\(one.id)-eve", date: date, title: "Entretien demain à \(hour)", body: one.name))
                }
                list.append(ModuleReminder(key: "\(one.id)-soon", date: interview.addingTimeInterval(-7200), title: "Entretien à \(hour)", body: one.name))
            }
        }
        return Array(list.filter { $0.date > now }.sorted { $0.date < $1.date }.prefix(6))
    }

    /// Un entretien aujourd'hui ou demain d'abord, sinon la relance qui attend depuis le plus longtemps.
    static func nudge(_ data: JobHuntData, now: Date, calendar: Calendar) -> ModuleNudge? {
        let limit: Date = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now
        let soon: [JobHuntData.Application] = data.applications.filter { (one: JobHuntData.Application) -> Bool in
            guard one.state == .interview, let date = one.interview else { return false }
            return date > now && date < limit
        }
        if let next = soon.min(by: { ($0.interview ?? now) < ($1.interview ?? now) }) {
            return ModuleNudge(id: "job_hunt-interview-\(next.id)", moduleID: "job_hunt", priority: 88, symbol: "person.2.fill", tone: .work,
                               title: "Entretien, \(next.name)", message: status(next, now: now, calendar: calendar))
        }
        let due: [JobHuntData.Application] = ordered(data, now: now, calendar: calendar).filter { isDue($0, now: now, calendar: calendar) }
        guard let first = due.first else { return nil }
        let days: Int = daysSince(first.sent, now: now, calendar: calendar)
        return ModuleNudge(id: "job_hunt-again-\(first.id)", moduleID: "job_hunt", priority: 63, symbol: "paperplane.fill", tone: .work,
                           title: due.count == 1 ? "Relance \(first.name)" : "\(due.count) candidatures à relancer", message: "Sans réponse depuis \(days) jours")
    }
}
