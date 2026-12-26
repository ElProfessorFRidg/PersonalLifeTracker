import Foundation

/// Le chiffre du jour : une découverte par jour, tirée de tes sessions confirmées et de ton planning.
struct ChiffreDuJour: Identifiable, Equatable {
    let id: String
    let value: String
    let label: String
    /// Journée à ouvrir, nil pour ouvrir les Bilans.
    var day: Date? = nil
}

/// Choisit le chiffre. Pur : rien d'inventé, un chiffre qui manque de données ne se montre pas.
enum ChiffreDuJourRules {
    static let minimumSessions: Int = 3
    /// Ce qui se passe « en ce moment ».
    static let recentWeeks: Int = 8
    static let milestones: [Int] = [50, 100, 250, 500, 750, 1000, 1500, 2000, 3000, 4000, 5000, 7500, 10_000]

    private struct Day {
        let session: SessionFact
        let minutes: Int
    }

    /// Un cap franchi hier ou aujourd'hui passe devant. Sinon ils se suivent, un par jour.
    static func today(facts: AppFacts, now: Date, calendar: Calendar) -> ChiffreDuJour? {
        // En congé ou en arrêt, pas de chiffre du taf.
        if facts.running == nil, facts.isDayOff(calendar.startOfDay(for: now), calendar: calendar) { return nil }
        let work: [Day] = days(facts, .work, now: now, calendar: calendar)
        if let year = wholeYear(work, now: now, calendar: calendar) { return year }
        if let cap = milestone(work, now: now, calendar: calendar) { return cap }
        let list: [ChiffreDuJour] = all(facts: facts, work: work, now: now, calendar: calendar)
        if list.isEmpty { return nil }
        return list[AccueilMots.dayNumber(now, calendar: calendar) % list.count]
    }

    /// Le 31 décembre et le 1er janvier : l'année entière.
    private static func wholeYear(_ work: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: now)
        let isLast: Bool = c.month == 12 && c.day == 31
        guard let current = c.year, isLast || c.month == 1 && c.day == 1 else { return nil }
        let year: Int = isLast ? current : current - 1
        let own: [Day] = work.filter { calendar.component(.year, from: $0.session.start) == year }
        let hours: Int = sum(own) / 60
        guard own.count >= minimumSessions, hours >= 10 else { return nil }
        let days: Int = Set(own.map { calendar.startOfDay(for: $0.session.start) }).count
        return ChiffreDuJour(id: "year", value: "\(hours) h", label: "de taf en \(year), sur \(DonneesText.plural(days, "jour", "jours"))")
    }

    static func milestone(facts: AppFacts, now: Date, calendar: Calendar) -> ChiffreDuJour? {
        return milestone(days(facts, .work, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    private static func milestone(_ work: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) else { return nil }
        let total: Int = sum(work)
        let before: Int = sum(work.filter { $0.session.start < yesterday })
        guard let cap = milestones.last(where: { $0 * 60 <= total && $0 * 60 > before }) else { return nil }
        return ChiffreDuJour(id: "cap", value: "\(cap) h", label: "de taf passées, ça se fête")
    }

    static func all(facts: AppFacts, now: Date, calendar: Calendar) -> [ChiffreDuJour] {
        return all(facts: facts, work: days(facts, .work, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    private static func all(facts: AppFacts, work: [Day], now: Date, calendar: Calendar) -> [ChiffreDuJour] {
        let study: [Day] = days(facts, .education, now: now, calendar: calendar)
        if work.count + study.count < minimumSessions { return [] }
        let recentStart: Date = FactPeriods.week(now, calendar: calendar, offset: -recentWeeks).start
        let recent: [Day] = work.filter { $0.session.start >= recentStart }
        let found: [ChiffreDuJour?] = [
            sinceStart(work, now: now, calendar: calendar),
            busiestWeekday(recent, now: now, calendar: calendar),
            againstLastMonth(work, now: now, calendar: calendar),
            longestDay(work + study, calendar: calendar),
            // Aujourd'hui n'est peut-être pas fini : une demi-journée ferait baisser la moyenne.
            usualDay(recent.filter { !calendar.isDate($0.session.start, inSameDayAs: now) }, now: now, calendar: calendar),
            nextFreeDay(facts, now: now, calendar: calendar),
            early(recent, shifts: facts.shifts),
            yearDays(work, now: now, calendar: calendar),
            studyMonth(study, now: now, calendar: calendar),
            sundays(work, now: now, calendar: calendar),
            lastYear(work, now: now, calendar: calendar)
        ]
        return found.compactMap { $0 }
    }

    /// Trois semaines de taf ne font pas « 8 semaines ».
    private static func tracked(_ recent: [Day], now: Date, calendar: Calendar) -> Int {
        guard let first = recent.first?.session.start else { return recentWeeks }
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: now)).day ?? 0
        return min(recentWeeks, max(2, (days + 6) / 7))
    }

    // MARK: Un chiffre chacun

    private static func sinceStart(_ work: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        guard let first = work.first?.session.start, now.timeIntervalSince(first) >= 14 * 86_400, sum(work) >= 600 else { return nil }
        return ChiffreDuJour(id: "total", value: "\(sum(work) / 60) h", label: "de taf depuis le \(date(first, now: now, calendar: calendar))")
    }

    private static func busiestWeekday(_ recent: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        if recent.count < 6 { return nil }
        var totals: [Int: Int] = [:]
        for d in recent { totals[calendar.component(.weekday, from: d.session.start), default: 0] += d.minutes }
        let ranked: [(key: Int, value: Int)] = totals.sorted { $0.value > $1.value }
        // Deux jours à égalité : aucun n'est « le plus chargé ».
        guard ranked.count >= 2, ranked[0].value > ranked[1].value else { return nil }
        return ChiffreDuJour(id: "jour", value: DonneesText.capitalized(DonneesText.weekdays[ranked[0].key - 1]),
                             label: "ton jour le plus chargé, \(hours(ranked[0].value)) en \(tracked(recent, now: now, calendar: calendar)) semaines")
    }

    /// Du 1er à aujourd'hui, face aux mêmes jours du mois d'avant. Il faut que le mois d'avant soit suivi en entier.
    private static func againstLastMonth(_ work: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let last: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -1)
        guard let first = work.first?.session.start, first < last.start,
              let sameDay = calendar.date(byAdding: .month, value: -1, to: now) else { return nil }
        let before: Int = sum(work.filter { $0.session.start >= last.start && $0.session.start <= sameDay })
        let delta: Int = sum(work.filter { $0.session.start >= month.start }) - before
        if before == 0 || abs(delta) < 60 { return nil }
        return ChiffreDuJour(id: "mois", value: "\(delta > 0 ? "+" : "\u{2212}")\(hours(abs(delta)))", label: "de taf que le mois dernier à la même date")
    }

    private static func longestDay(_ all: [Day], calendar: Calendar) -> ChiffreDuJour? {
        var totals: [Date: Int] = [:]
        for d in all { totals[calendar.startOfDay(for: d.session.start), default: 0] += d.minutes }
        guard totals.count >= 5, let best = totals.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else { return nil }
        // Des journées toutes pareilles n'ont pas de record.
        if best.value - totals.values.sorted()[totals.count / 2] < 45 { return nil }
        return ChiffreDuJour(id: "record", value: hours(best.value), label: "ta plus longue journée, \(DonneesText.day(best.key, calendar: calendar))",
                             day: best.key)
    }

    private static func usualDay(_ recent: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        let count: Int = Set(recent.map { calendar.startOfDay(for: $0.session.start) }).count
        if count < 5 { return nil }
        return ChiffreDuJour(id: "moyenne", value: hours(sum(recent) / count), label: "par jour travaillé, en moyenne depuis \(tracked(recent, now: now, calendar: calendar)) semaines")
    }

    /// Le prochain jour sans rien, seulement si le planning est connu au-delà : sinon c'est peut-être juste pas encore rempli.
    private static func nextFreeDay(_ facts: AppFacts, now: Date, calendar: Calendar) -> ChiffreDuJour? {
        let today: Date = calendar.startOfDay(for: now)
        // Rien aujourd'hui non plus : la prochaine journée sans rien, c'est celle-ci.
        guard let last = facts.shifts.last?.start, !facts.shifts(in: FactPeriods.day(now, calendar: calendar)).isEmpty else { return nil }
        for offset in 1...13 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let span: DateInterval = FactPeriods.day(day, calendar: calendar)
            if last < span.end { return nil }
            if facts.shifts.contains(where: { $0.start < span.end && $0.end > span.start }) { continue }
            // Demain libre : la phrase du haut le dit déjà.
            if offset == 1 { return nil }
            return ChiffreDuJour(id: "libre", value: "\(offset) jours", label: "avant ta prochaine journée sans rien, \(DonneesText.day(day, calendar: calendar))",
                                 day: day)
        }
        return nil
    }

    /// Arrivée habituelle face au planning. Le retard ne se montre pas : l'app n'est pas là pour faire la leçon.
    private static func early(_ recent: [Day], shifts: [ShiftFact]) -> ChiffreDuJour? {
        let gaps: [Int] = recent.compactMap { (d: Day) -> Int? in
            let near: ShiftFact? = shifts.filter { $0.activity == .work && $0.start < (d.session.end ?? $0.start) && $0.end > d.session.start }
                .min(by: { abs($0.start.timeIntervalSince(d.session.start)) < abs($1.start.timeIntervalSince(d.session.start)) })
            guard let shift = near else { return nil }
            let gap: Int = Int((shift.start.timeIntervalSince(d.session.start) / 60).rounded())
            return abs(gap) <= 45 ? gap : nil
        }
        guard gaps.count >= 5, let usual = BilansStats.median(gaps), usual >= 2 else { return nil }
        return ChiffreDuJour(id: "avance", value: "\(usual) min", label: "d'avance sur ton planning, en général")
    }

    private static func yearDays(_ work: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        let year: DateInterval = FactPeriods.year(now, calendar: calendar)
        let count: Int = Set(work.filter { $0.session.start >= year.start }.map { calendar.startOfDay(for: $0.session.start) }).count
        if count < 10 { return nil }
        return ChiffreDuJour(id: "annee", value: "\(count) jours", label: "travaillés en \(calendar.component(.year, from: now))")
    }

    private static func studyMonth(_ study: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let total: Int = sum(study.filter { $0.session.start >= month.start })
        return total < 120 ? nil : ChiffreDuJour(id: "cours", value: hours(total), label: "de cours ce mois-ci")
    }

    private static func sundays(_ work: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        let year: DateInterval = FactPeriods.year(now, calendar: calendar)
        let total: Int = sum(work.filter { $0.session.start >= year.start && calendar.component(.weekday, from: $0.session.start) == 1 })
        return total < 60 ? nil : ChiffreDuJour(id: "dimanches", value: hours(total), label: "de taf un dimanche cette année")
    }

    private static func lastYear(_ work: [Day], now: Date, calendar: Calendar) -> ChiffreDuJour? {
        guard let day = calendar.date(byAdding: .year, value: -1, to: calendar.startOfDay(for: now)) else { return nil }
        let total: Int = sum(work.filter { calendar.isDate($0.session.start, inSameDayAs: day) })
        return total < 1 ? nil : ChiffreDuJour(id: "souvenir", value: hours(total), label: "de taf il y a un an, jour pour jour", day: day)
    }

    // MARK: Outils

    /// Sessions confirmées et finies, dans l'ordre, avec leurs minutes comptées.
    private static func days(_ facts: AppFacts, _ activity: ActivityType, now: Date, calendar: Calendar) -> [Day] {
        return facts.sessions.filter { $0.activity == activity && $0.isConfirmed && $0.end != nil }.map { (s: SessionFact) -> Day in
            return Day(session: s, minutes: s.countedMinutes(base: facts.base, now: now, calendar: calendar))
        }
    }

    private static func sum(_ days: [Day]) -> Int { return days.reduce(0) { $0 + $1.minutes } }

    private static func hours(_ minutes: Int) -> String { return DonneesText.glued(ContractHoursText.hours(minutes)) }

    /// « 4 septembre », avec l'année si ce n'est pas celle-ci.
    private static func date(_ day: Date, now: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        let text: String = DonneesText.ordinal("\(c.day ?? 0) \(DonneesText.months[max(0, min(11, (c.month ?? 1) - 1))])")
        return c.year == calendar.component(.year, from: now) ? text : "\(text) \(c.year ?? 0)"
    }
}
