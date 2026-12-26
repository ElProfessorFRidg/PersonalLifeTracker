import Foundation

/// Un job sur le papier. Nil : pas saisi, la valeur connue s'affiche en grisé.
struct JobOffer: Codable, Equatable {
    var name: String? = nil
    var rateCents: Int? = nil
    var weeklyMinutes: Int? = nil
    var days: Int? = nil
    /// Aller simple.
    var tripMinutes: Int? = nil
    var weeklyCostCents: Int? = nil

    func filled(by known: JobOffer) -> JobOffer {
        return JobOffer(name: name ?? known.name, rateCents: rateCents ?? known.rateCents, weeklyMinutes: weeklyMinutes ?? known.weeklyMinutes,
                        days: days ?? known.days, tripMinutes: tripMinutes ?? known.tripMinutes, weeklyCostCents: weeklyCostCents ?? known.weeklyCostCents)
    }
}

/// Tes deux jobs, gardés ici seulement.
struct JobDuelData: Codable, Equatable {
    var mine: JobOffer = JobOffer()
    var offer: JobOffer = JobOffer()

    static func load() -> JobDuelData {
        let file: JSONFileStore<JobDuelData> = ArgentStore.file("job_duel")
        return file.load(defaultValue: JobDuelData())
    }

    func save() {
        let file: JSONFileStore<JobDuelData> = ArgentStore.file("job_duel")
        file.save(self)
    }
}

/// Deux jobs face à face : ce qu'ils rapportent, ce qu'ils prennent, et ce qui reste d'une heure une fois le trajet compté. Pur.
enum JobDuel {
    /// Rien de saisi sur l'offre, à part son nom : les deux jobs sont encore pareils, « pareil par mois » n'apprend rien.
    static func isBlank(_ offer: JobOffer) -> Bool {
        var one: JobOffer = offer
        one.name = nil
        return one == JobOffer()
    }

    struct Score: Equatable {
        /// Net par mois, frais retirés.
        let monthCents: Int
        /// Taf et trajets, par semaine.
        let weekMinutes: Int
        /// Net d'une heure prise par ce job, trajet et frais compris.
        let hourCents: Int
    }

    enum Kind: String, CaseIterable {
        case month, hour, time
    }

    /// En dessous de 5 € par mois, les deux jobs paient pareil.
    static let sameMonth: Int = 499

    struct Round: Equatable, Identifiable {
        let kind: Kind
        let mine: Int
        let offer: Int
        var id: String { return kind.rawValue }

        /// -1 : le tien. 1 : l'offre. 0 : pareil. Pour le temps, le plus petit gagne.
        var winner: Int {
            if abs(offer - mine) <= slack { return 0 }
            return (offer > mine) == (kind != .time) ? 1 : -1
        }

        /// Un centime d'écart ne fait pas un gagnant.
        private var slack: Int {
            switch kind {
            case .month: return JobDuel.sameMonth
            case .hour: return 4
            case .time: return 0
            }
        }

        /// De 0 à 1, la barre du plus grand des deux est pleine.
        func share(_ value: Int) -> Double {
            let top: Int = max(mine, offer)
            return top > 0 ? Double(max(0, value)) / Double(top) : 0
        }
    }

    /// `netRatio` : la part du brut gardée en net, 0,79 par exemple.
    static func score(_ job: JobOffer, netRatio: Double) -> Score {
        let work: Int = max(0, job.weeklyMinutes ?? 0)
        let total: Int = work + max(0, job.days ?? 0) * max(0, job.tripMinutes ?? 0) * 2
        let gross: Double = Double(max(0, job.rateCents ?? 0)) * Double(work) / 60
        let week: Double = gross * netRatio - Double(max(0, job.weeklyCostCents ?? 0))
        return Score(monthCents: Int((week * 52 / 12).rounded()), weekMinutes: total, hourCents: total > 0 ? Int((week * 60 / Double(total)).rounded()) : 0)
    }

    static func rounds(mine: Score, offer: Score) -> [Round] {
        return [Round(kind: .month, mine: mine.monthCents, offer: offer.monthCents),
                Round(kind: .hour, mine: mine.hourCents, offer: offer.hourCents),
                Round(kind: .time, mine: mine.weekMinutes, offer: offer.weekMinutes)]
    }

    /// Ce que l'offre change à tes semaines : « 2 h de plus par semaine, trajets compris ».
    static func timeText(mine: Score, offer: Score) -> String {
        let gap: Int = offer.weekMinutes - mine.weekMinutes
        if gap == 0 { return "Autant de temps pris par semaine" }
        return "\(Formatting.duration(minutes: abs(gap))) de \(gap > 0 ? "plus" : "moins") par semaine, trajets compris"
    }

    /// Sous le minimum légal. Un taux pas saisi ne dit rien.
    static func isUnderMinimum(_ job: JobOffer, on day: Date, calendar: Calendar) -> Bool {
        guard let rate = job.rateCents, let legal = SmicReference.hourlyGross(on: day, calendar: calendar) else { return false }
        return Decimal(rate) < legal * 100
    }

    // MARK: Ce que l'app sait déjà

    /// Tes jours de taf dans une semaine : la médiane des huit dernières semaines finies où tu as bossé.
    static func usualDays(sessions: [SessionFact], now: Date, calendar: Calendar) -> Int? {
        var counts: [Int] = []
        for offset in 1...8 {
            let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: -offset)
            let days: Set<Date> = Set(sessions.filter { $0.activity == .work && $0.isConfirmed && $0.start >= week.start && $0.start < week.end }.map { calendar.startOfDay(for: $0.start) })
            if !days.isEmpty { counts.append(days.count) }
        }
        return counts.isEmpty ? nil : counts.sorted()[counts.count / 2]
    }

    static func known(employer: String, rateCents: Int?, weeklyHours: Double, usualDays: Int?, tripMinutes: Int?, weeklyCostCents: Int?, smicCents: Int) -> JobOffer {
        let minutes: Int = weeklyHours > 0 ? Int((weeklyHours * 60).rounded()) : 15 * 60
        // Dix heures par jour au plus : une semaine à peine commencée ne dit pas que tout tient en un jour.
        let fewest: Int = min(6, max(1, Int((Double(minutes) / 600).rounded(.up))))
        // Sept heures par jour quand rien n'est encore noté.
        let days: Int = max(fewest, usualDays ?? min(6, max(1, Int((Double(minutes) / 420).rounded(.up)))))
        return JobOffer(name: employer.isEmpty ? "Mon job" : employer, rateCents: rateCents ?? smicCents, weeklyMinutes: minutes, days: days,
                        tripMinutes: tripMinutes ?? 20, weeklyCostCents: weeklyCostCents ?? 0)
    }

    /// L'offre part de ton job : tu ne changes que ce qui change. Son nom vient de tes candidatures.
    static func knownOffer(mine: JobOffer, applications: [JobHuntData.Application], smicCents: Int) -> JobOffer {
        let found: String? = names(applications).first
        return JobOffer(name: found ?? "L'offre", rateCents: smicCents, weeklyMinutes: mine.weeklyMinutes, days: mine.days, tripMinutes: mine.tripMinutes, weeklyCostCents: 0)
    }

    /// Les oui d'abord, puis les entretiens, puis le reste.
    static func names(_ applications: [JobHuntData.Application]) -> [String] {
        let order: [JobHuntData.State] = [.yes, .interview, .sent]
        var seen: Set<String> = []
        return order.flatMap { (state: JobHuntData.State) in applications.filter { $0.state == state }.sorted { $0.sent > $1.sent } }
            .map { $0.name }.filter { seen.insert($0).inserted }
    }
}
