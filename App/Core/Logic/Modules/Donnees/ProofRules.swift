import Foundation

struct ProofRow: Equatable {
    let day: String
    let hours: String
    let exact: String
    let counted: String
    let source: String
    let place: String
}

struct ProofReport: Equatable {
    let title: String
    let rows: [ProofRow]
    let countedMinutes: Int
    let exactMinutes: Int
    let unconfirmed: Int
    let baseTitle: String
    let fingerprint: String
}

/// Relevé d'heures justificatif (section 80) : les heures, leur origine et une empreinte du contenu.
enum ProofRules {
    static let disclaimer: String = "Relevé tenu par le salarié avec l'app Life Tracker. L'empreinte permet de vérifier que ce contenu n'a pas changé depuis l'export. Elle ne prouve ni que les heures sont exactes, ni la date de création. La valeur de ce document est appréciée par la personne qui le reçoit."

    /// Sessions de taf terminées, commencées dans la période.
    static func report(facts: AppFacts, interval: DateInterval, onlyConfirmed: Bool, showPlaces: Bool, now: Date, calendar: Calendar) -> ProofReport {
        let kept: [SessionFact] = facts.sessions.filter { (s: SessionFact) -> Bool in
            return s.activity == .work && s.end != nil && s.start >= interval.start && s.start < interval.end
                && (s.isConfirmed || !onlyConfirmed)
        }
        var rows: [ProofRow] = []
        var counted: Int = 0
        var exact: Int = 0
        for s in kept {
            let end: Date = s.end ?? s.start
            let c: Int = s.countedMinutes(base: facts.base, now: now, calendar: calendar)
            let e: Int = s.exactMinutes(now: now)
            counted += c
            exact += e
            let nextDay: String = calendar.isDate(s.start, inSameDayAs: end) ? "" : " (+1 j)"
            rows.append(ProofRow(day: DonneesText.shortDate(s.start, calendar: calendar),
                                 hours: "\(Formatting.clock(s.start, calendar: calendar)) - \(Formatting.clock(end, calendar: calendar))\(nextDay)",
                                 exact: Formatting.duration(minutes: e),
                                 counted: Formatting.duration(minutes: c),
                                 source: s.source.title + (s.isConfirmed ? "" : ", non confirmée"),
                                 place: showPlaces ? (s.placeName ?? "") : ""))
        }
        let last: Date = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        let title: String = "Heures de travail du \(DonneesText.shortDate(interval.start, calendar: calendar)) au \(DonneesText.shortDate(last, calendar: calendar))"
        var lines: [String] = [title, facts.base.title]
        for r in rows { lines.append([r.day, r.hours, r.exact, r.counted, r.source, r.place].joined(separator: "|")) }
        lines.append("\(counted)|\(exact)")
        return ProofReport(title: title, rows: rows, countedMinutes: counted, exactMinutes: exact,
                           unconfirmed: kept.filter { !$0.isConfirmed }.count, baseTitle: facts.base.title,
                           fingerprint: DonneesHash.sha256(lines.joined(separator: "\n")))
    }
}
