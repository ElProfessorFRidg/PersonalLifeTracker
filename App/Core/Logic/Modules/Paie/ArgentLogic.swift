import Foundation

// Calculs propres à chaque module Argent. Purs : tout entre en paramètre.

enum ArgentSavings {
    /// Heures de taf (au net) pour gagner le reste. nil sans taux net.
    static func hoursNeeded(remainingCents: Int, netHourlyCents: Int) -> Double? {
        guard netHourlyCents > 0 else { return nil }
        return Double(remainingCents) / Double(netHourlyCents)
    }

    /// Date estimée au rythme de mise de côté saisi. nil sans rythme.
    static func reachDate(goal: ArgentGoal, now: Date, calendar: Calendar) -> Date? {
        if goal.isReached { return now }
        guard goal.monthlyCents > 0 else { return nil }
        let months: Int = (goal.remainingCents + goal.monthlyCents - 1) / goal.monthlyCents
        return calendar.date(byAdding: .month, value: months, to: calendar.startOfDay(for: now))
    }

    /// Heures par semaine pour tenir la date cible, si tout le net de ces heures va à l'objectif.
    static func weeklyHoursNeeded(goal: ArgentGoal, netHourlyCents: Int, now: Date, calendar: Calendar) -> Double? {
        guard let target = goal.targetDate,
              let hours = hoursNeeded(remainingCents: goal.remainingCents, netHourlyCents: netHourlyCents) else { return nil }
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                to: calendar.startOfDay(for: target)).day ?? 0
        guard days > 0 else { return nil }
        return hours / max(1, Double(days) / 7)
    }

    static func monthlyTotalCents(_ goals: [ArgentGoal]) -> Int {
        return goals.filter { !$0.isReached }.reduce(0) { $0 + min($1.monthlyCents, $1.remainingCents) }
    }
}

struct ArgentCategoryTotal: Equatable {
    let category: String
    let cents: Int
}

enum ArgentExpenses {
    static func list(_ all: [ArgentExpense], in interval: DateInterval) -> [ArgentExpense] {
        return all.filter { $0.date >= interval.start && $0.date < interval.end }.sorted { $0.date > $1.date }
    }

    static func ownCents(_ all: [ArgentExpense], in interval: DateInterval) -> Int {
        return list(all, in: interval).reduce(0) { $0 + $1.ownCents }
    }

    /// Le coût du trajet est déjà compté à part : les frais de transport ne s'ajoutent pas une deuxième fois.
    static func besidesTravel(_ all: [ArgentExpense], travelCents: Int?) -> [ArgentExpense] {
        return (travelCents ?? 0) > 0 ? all.filter { $0.category != "Transport" } : all
    }

    /// Remboursables pas encore revenus en entier, le plus ancien d'abord.
    static func owed(_ all: [ArgentExpense]) -> [ArgentExpense] {
        return all.filter { $0.reimbursable && $0.reimbursedCents < $0.cents }.sorted { $0.date < $1.date }
    }

    /// Totaux par catégorie, du plus gros au plus petit.
    static func byCategory(_ list: [ArgentExpense]) -> [ArgentCategoryTotal] {
        var totals: [String: Int] = [:]
        for e in list { totals[e.category, default: 0] += e.cents }
        return totals.map { ArgentCategoryTotal(category: $0.key, cents: $0.value) }
            .sorted { $0.cents != $1.cents ? $0.cents > $1.cents : $0.category < $1.category }
    }

    static func csv(_ list: [ArgentExpense], calendar: Calendar) -> String {
        var lines: [String] = ["Date;Catégorie;Montant;Remboursable;Remboursé;Note"]
        for e in list.sorted(by: { $0.date < $1.date }) {
            let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: e.date)
            let date: String = "\(c.day ?? 0)/\(c.month ?? 0)/\(c.year ?? 0)"
            let fields: [String] = [date, clean(e.category), ArgentParse.text(cents: e.cents), e.reimbursable ? "oui" : "non",
                                    ArgentParse.text(cents: e.reimbursedCents), clean(e.note)]
            lines.append(fields.joined(separator: ";"))
        }
        return lines.joined(separator: "\r\n")
    }

    /// Retire les séparateurs et neutralise un début de formule de tableur.
    private static func clean(_ text: String) -> String {
        var t: String = text.replacingOccurrences(of: ";", with: ",").replacingOccurrences(of: "\n", with: " ")
        if let first = t.first, "=+-@".contains(first) { t = "'" + t }
        return t
    }
}

/// Barème kilométrique des impôts, voitures, première tranche (jusqu'à 5 000 km par an) : le vrai coût d'un kilomètre quand on ne le connaît pas.
enum ArgentMileage {
    static let year: Int = 2026
    static let checkedOn: String = "25 décembre 2026"
    static let sourceURL: String = "https://www.economie.gouv.fr/particuliers/bareme-kilometrique"
    /// Case P.6 de la carte grise. 3 vaut « 3 CV et moins », 7 « 7 CV et plus ».
    static let powers: [Int] = [3, 4, 5, 6, 7]
    private static let perKm: [Int: Double] = [3: 0.529, 4: 0.606, 5: 0.636, 6: 0.665, 7: 0.697]

    /// 20 % de plus pour une voiture électrique, au millième comme dans la brochure.
    static func rate(power: Int, isElectric: Bool) -> Double {
        let base: Double = perKm[power] ?? 0
        return isElectric ? (base * 1200).rounded() / 1000 : base
    }

    /// La voiture qui correspond à un coût enregistré, nil s'il a été tapé à la main.
    static func car(for costPerKm: Double) -> (power: Int, isElectric: Bool)? {
        for isElectric in [false, true] {
            if let power = powers.first(where: { abs(rate(power: $0, isElectric: isElectric) - costPerKm) < 0.0001 }) { return (power, isElectric) }
        }
        return nil
    }
}

enum ArgentTravel {
    /// Jours distincts avec au moins une session confirmée commencée dans la période.
    static func workDays(_ sessions: [PaySessionInput], in interval: DateInterval, calendar: Calendar) -> Int {
        var days: Set<Date> = []
        for s in sessions where s.isConfirmed && s.start >= interval.start && s.start < interval.end {
            days.insert(calendar.startOfDay(for: s.start))
        }
        return days.count
    }

    /// Coût d'un aller-retour en voiture, nil si la distance ou le prix au km manque.
    static func roundTripCents(_ data: ArgentTravelData) -> Int? {
        guard data.mode == .car else { return data.mode == .transit ? nil : 0 }
        guard data.oneWayKm > 0, data.costPerKm > 0 else { return nil }
        return PayMath.roundedCents(PayMath.decimal(data.oneWayKm) * 2 * PayMath.decimal(data.costPerKm))
    }

    /// Coût du mois, remboursement déduit (jamais négatif). nil s'il manque une saisie.
    static func monthlyCents(_ data: ArgentTravelData, days: Int) -> Int? {
        let cost: Int
        switch data.mode {
        case .car:
            guard let trip = roundTripCents(data) else { return nil }
            cost = trip * days
        case .transit:
            guard data.passCents > 0 else { return nil }
            cost = data.passCents
        case .bike, .walk:
            cost = 0
        }
        return max(0, cost - data.refundCents)
    }

    /// Une voiture de 5 CV sur les mêmes trajets, moins ce que tu paies. Nil : pas de distance, ou rien d'économisé.
    static func savedCents(_ data: ArgentTravelData, days: Int) -> Int? {
        if data.mode == .car { return nil }
        let byCar: ArgentTravelData = ArgentTravelData(mode: .car, oneWayKm: data.oneWayKm, costPerKm: ArgentMileage.rate(power: 5, isElectric: false))
        guard let trip = roundTripCents(byCar), let cost = monthlyCents(data, days: days) else { return nil }
        let saved: Int = trip * days - cost
        return saved > 0 ? saved : nil
    }

    /// Aller estimé d'après les positions de Maison et du Taf : détour et vitesses de « Pars maintenant », 15 km/h à vélo.
    static func estimate(straightKm: Double, mode: ArgentTravelMode) -> (km: Int, minutes: Int)? {
        guard straightKm > 0 else { return nil }
        let km: Double = straightKm * TravelDepartureRules.detourFactor
        let speed: Double
        switch mode {
        case .car: speed = TravelDepartureRules.drivingSpeed * 3.6
        case .transit: speed = TravelDepartureRules.transitSpeed * 3.6
        case .bike: speed = 15
        case .walk: speed = TravelDepartureRules.walkingSpeed * 3.6
        }
        return (max(1, Int(km.rounded())), max(1, Int((km / speed * 60).rounded())))
    }

    /// La même estimation entre ta Maison et ton Taf enregistrés. Plusieurs tafs : celui où tu vas le plus en ce moment.
    static func estimate(facts: AppFacts, mode: ArgentTravelMode) -> (km: Int, minutes: Int)? {
        guard let home = facts.places.first(where: { $0.type == .domicile }), let work = usualWork(facts),
              home.latitude != 0, work.latitude != 0 else { return nil }
        return estimate(straightKm: straightKm(lat1: home.latitude, lon1: home.longitude, lat2: work.latitude, lon2: work.longitude), mode: mode)
    }

    private static func usualWork(_ facts: AppFacts) -> PlaceFact? {
        let work: [PlaceFact] = facts.places.filter { $0.type == .taf }
        if work.count < 2 { return work.first }
        var visits: [UUID: Int] = [:]
        for s in facts.sessions.suffix(60) where s.activity == .work { if let place = s.placeID { visits[place, default: 0] += 1 } }
        return work.enumerated().max { (a, b) -> Bool in
            let left: Int = visits[a.element.id] ?? 0
            let right: Int = visits[b.element.id] ?? 0
            return left != right ? left < right : a.offset > b.offset
        }?.element
    }

    /// Distance à vol d'oiseau en km (la route est plus longue).
    static func straightKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r: Double = 6371.0
        let p1: Double = lat1 * .pi / 180
        let p2: Double = lat2 * .pi / 180
        let dp: Double = p2 - p1
        let dl: Double = (lon2 - lon1) * .pi / 180
        let a: Double = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

struct ArgentTrueRate: Equatable {
    let netCents: Int
    let costCents: Int
    let workSeconds: Int
    let extraSeconds: Int
    let contractRateCents: Int
    let trueRateCents: Int

    /// Ce que les frais retirent à une heure payée, puis ce que le trajet et la préparation retirent au reste.
    var costsPerHourCents: Int { return max(0, contractRateCents - trueRateCents - tripPerHourCents) }
    var tripPerHourCents: Int {
        guard workSeconds > 0, extraSeconds > 0 else { return 0 }
        let left: Double = Double(netCents - costCents) * 3600 / Double(workSeconds)
        return max(0, Int(left.rounded()) - trueRateCents)
    }
    /// Une pièce entière, ou rognée jusqu'au bout, ne dit rien de plus que le chiffre.
    var isBitten: Bool { return trueRateCents > 0 && trueRateCents < contractRateCents }

    /// (net - frais) / (travail + trajet et préparation). nil sans heure travaillée.
    static func compute(netCents: Int, costCents: Int, workSeconds: Int, sessionCount: Int, workDays: Int,
                        oneWayMinutes: Int, prepMinutes: Int) -> ArgentTrueRate? {
        guard workSeconds > 0 else { return nil }
        let extra: Int = workDays * oneWayMinutes * 120 + sessionCount * prepMinutes * 60
        let contract: Int = Int((Double(netCents) * 3600 / Double(workSeconds)).rounded())
        let real: Int = Int((Double(netCents - costCents) * 3600 / Double(workSeconds + extra)).rounded())
        return ArgentTrueRate(netCents: netCents, costCents: costCents, workSeconds: workSeconds, extraSeconds: extra,
                              contractRateCents: contract, trueRateCents: real)
    }
}

enum ArgentPayDay {
    static func isBusinessDay(_ date: Date, calendar: Calendar) -> Bool {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        if c.weekday == 1 || c.weekday == 7 { return false }
        return !FrenchHolidays.isHoliday(year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0, scope: "", calendar: calendar)
    }

    /// Date attendue du virement pour la paie clôturée dans `closingMonth`.
    static func date(closingMonth: Date, rule: ArgentPayDayRule, calendar: Calendar) -> Date {
        let month: Date = ArgentPeriod.addMonths(rule.monthOffset, to: closingMonth, calendar: calendar)
        var day: Date = ArgentPeriod.dayInMonth(rule.day, monthStart: month, calendar: calendar)
        if rule.shift == .none { return day }
        let step: Int = rule.shift == .previous ? -1 : 1
        var guardCount: Int = 0
        while !isBusinessDay(day, calendar: calendar) && guardCount < 10 {
            day = ArgentPeriod.addDays(step, to: day, calendar: calendar)
            guardCount += 1
        }
        return day
    }

    /// Prochain virement attendu (aujourd'hui compris).
    static func next(after now: Date, rule: ArgentPayDayRule, calendar: Calendar) -> (closingMonth: Date, date: Date) {
        let today: Date = calendar.startOfDay(for: now)
        let start: Date = ArgentPeriod.addMonths(-2, to: ArgentPeriod.monthStart(today, calendar: calendar), calendar: calendar)
        for i in 0..<6 {
            let month: Date = ArgentPeriod.addMonths(i, to: start, calendar: calendar)
            let d: Date = date(closingMonth: month, rule: rule, calendar: calendar)
            if d >= today { return (month, d) }
        }
        return (start, today)
    }
}

/// Seuil d'exonération des salaires d'étudiants (25 ans au plus au 1er janvier, CGI art. 81, 36°) : 3 SMIC mensuels,
/// SMIC moyen de l'année s'il change (BOFiP BOI-RSA-CHAMP-20-50-50-20, remarques 1 et 2). Relu le 2026-12-22.
/// https://www.impots.gouv.fr/particulier/salaires-et-assimiles
/// https://bofip.impots.gouv.fr/bofip/5893-PGP.html/identifiant=BOI-RSA-CHAMP-20-50-50-20190902
struct ArgentTaxThreshold: Equatable {
    let cents: Int
    let note: String

    static let sourceURL: String = "https://www.impots.gouv.fr/particulier/salaires-et-assimiles"

    static func known(year: Int) -> ArgentTaxThreshold? {
        switch year {
        case 2025:
            return ArgentTaxThreshold(cents: 540_500, note: "Montant publié par impots.gouv.fr pour les revenus 2025.")
        case 2026:
            // (5 x 1 823,03 + 6 x 1 867,02 + 1 x 1 897,35) / 12 x 3 = 5 553,66
            return ArgentTaxThreshold(cents: 555_400, note: "Calculé par l'app avec la règle du BOFiP, pas encore publié par les impôts : à vérifier au printemps 2027.")
        case 2027:
            // 3 x 1 897,35
            return ArgentTaxThreshold(cents: 569_200, note: "Provisoire : suppose le SMIC du 1er décembre 2026 toute l'année. À vérifier.")
        default:
            return nil
        }
    }

    /// 0 : loin ; 1 : à partir de 80 % ; 2 : à partir de 95 % ; 3 : dépassé.
    static func level(incomeCents: Int, thresholdCents: Int) -> Int {
        guard thresholdCents > 0 else { return 0 }
        if incomeCents > thresholdCents { return 3 }
        if incomeCents * 100 >= thresholdCents * 95 { return 2 }
        if incomeCents * 100 >= thresholdCents * 80 { return 1 }
        return 0
    }

    /// Net estimé des périodes payées dans l'année (virement le mois suivant : décembre compte l'année d'après).
    static func yearIncome(year: Int, job: ArgentJob, config: ArgentConfig, base: CalculationBase,
                           closingDay: Int, monthOffset: Int, now: Date, calendar: Calendar) -> Int {
        return yearTotals(year: year, job: job, config: config, base: base, closingDay: closingDay, monthOffset: monthOffset,
                          now: now, calendar: calendar).netCents
    }

    /// Tous tes jobs de l'année, ceux finis compris. Un montant reçu noté remplace l'estimation de ce mois-là.
    static func everyJob(year: Int, facts: AppFacts, closings: [String: Int], payDates: ArgentPayDateData, now: Date, calendar: Calendar,
                         config: (ArgentJob) -> ArgentConfig) -> ArgentEstimate {
        var comps: DateComponents = DateComponents()
        comps.year = year
        comps.month = 6
        let whole: DateInterval = FactPeriods.year(calendar.date(from: comps) ?? now, calendar: calendar)
        return ArgentJob.every(facts: facts, during: whole, now: now, calendar: calendar).reduce(ArgentEstimate()) { (sum: ArgentEstimate, job: ArgentJob) -> ArgentEstimate in
            sum + yearTotals(year: year, job: job, config: config(job), base: facts.base, closingDay: closings[job.employerKey] ?? 0,
                             monthOffset: payDates.rules[job.employerKey]?.monthOffset ?? 0, received: payDates.received, now: now, calendar: calendar)
        }
    }

    static func yearTotals(year: Int, job: ArgentJob, config: ArgentConfig, base: CalculationBase,
                           closingDay: Int, monthOffset: Int, received: [String: Int] = [:], now: Date, calendar: Calendar) -> ArgentEstimate {
        guard let contract = job.contract, let began = job.began else { return ArgentEstimate() }
        var comps: DateComponents = DateComponents()
        comps.year = year
        comps.month = 1
        comps.day = 1
        guard let january = calendar.date(from: comps) else { return ArgentEstimate() }
        var total: ArgentEstimate = ArgentEstimate()
        for i in 0..<12 {
            let month: Date = ArgentPeriod.addMonths(i - monthOffset, to: january, calendar: calendar)
            let interval: DateInterval = ArgentPeriod.interval(closingMonth: month, closingDay: closingDay, calendar: calendar)
            if interval.start > now || interval.end <= began { continue }
            if let end = JobHistory.whole(contract, in: job.history, calendar: calendar).end, interval.start > end { continue }
            var one: ArgentEstimate = ArgentMonthlyPay.estimate(job: job, config: config, base: base, interval: interval, now: now, calendar: calendar)
            if let paid = received[job.employerKey + "|" + ArgentPeriod.key(month, calendar: calendar)] { one.netCents = paid }
            total = total + one
        }
        return total
    }
}

/// Trimestres de retraite validés par les salaires de l'année : un par tranche de 150 SMIC horaires bruts au 1er janvier, quatre au plus
/// (article R. 351-9 du Code de la sécurité sociale, circulaire Cnav 2025-33 du 23 décembre 2025 : 1 803 € en 2026). Relu le 2026-12-23.
struct PensionQuarters: Equatable {
    static let sourceURL: String = "https://legislation.lassuranceretraite.fr/Pdf/circulaire_cnav_2025_33_23122025.pdf"

    let validated: Int
    /// Brut à gagner pour le trimestre suivant, nil quand les quatre sont là.
    let missingCents: Int?
    let quarterCents: Int
    /// Le SMIC du 1er janvier de cette année n'a pas encore été relu sur la source officielle.
    var isProvisional: Bool = false

    static func of(grossCents: Int, year: Int) -> PensionQuarters? {
        // Une valeur trop ancienne ne dit rien du 1er janvier demandé.
        guard let smic = SmicReference.history.last(where: { $0.from <= year * 10_000 + 101 }), smic.from / 10_000 >= year - 1 else { return nil }
        let quarter: Int = smic.cents * 150
        let count: Int = min(4, max(0, grossCents) / quarter)
        return PensionQuarters(validated: count, missingCents: count == 4 ? nil : (count + 1) * quarter - max(0, grossCents), quarterCents: quarter,
                               isProvisional: year > (SmicReference.checkedYear ?? 0))
    }
}

struct ArgentForecast: Equatable {
    let realisedNetCents: Int
    let lowCents: Int
    let likelyCents: Int
    let highCents: Int
    /// Net des heures pas encore faites, inclus dans "probable".
    let toComeNetCents: Int
    let deductionsCents: Int
    /// Part de « à faire » sans planning, d'après les jours où tu bosses d'habitude.
    let usualNetCents: Int
    /// Salaire mensuel : la base du mois est acquise, seules les heures en plus la font bouger.
    var isMonthly: Bool = false
    /// Rien de prévu : tout ce qui reste vient de tes habitudes.
    var usesAverage: Bool { return usualNetCents > 0 && usualNetCents == toComeNetCents }

    /// Deux jobs : tout s'ajoute.
    static func + (a: ArgentForecast, b: ArgentForecast) -> ArgentForecast {
        return ArgentForecast(realisedNetCents: a.realisedNetCents + b.realisedNetCents, lowCents: a.lowCents + b.lowCents, likelyCents: a.likelyCents + b.likelyCents,
                              highCents: a.highCents + b.highCents, toComeNetCents: a.toComeNetCents + b.toComeNetCents, deductionsCents: a.deductionsCents + b.deductionsCents,
                              usualNetCents: a.usualNetCents + b.usualNetCents, isMonthly: a.isMonthly && b.isMonthly)
    }

    static func compute(job: ArgentJob, config: ArgentConfig, base: CalculationBase, interval: DateInterval,
                        deductionsCents: Int, now: Date, calendar: Calendar) -> ArgentForecast {
        let isMonthly: Bool = ArgentMonthlyPay.statement(job: job, config: config, base: base, interval: interval, now: now, calendar: calendar) != nil
        let done: ArgentEstimate = ArgentMonthlyPay.estimate(job: job, config: config, base: base, interval: interval, now: now, calendar: calendar)
        let planned: [PaySessionInput] = job.plannedSessions(after: now).filter { $0.start < interval.end }
        var plannedNet: Int = 0
        if !planned.isEmpty {
            let all: ArgentEstimate = ArgentMonthlyPay.estimate(job: job.adding(planned), config: config, base: base, interval: interval,
                                                                now: now, calendar: calendar)
            plannedNet = max(0, all.netCents - done.netCents)
        }
        // Les jours habituels sont déjà dans la base du mois.
        let usualNet: Int = isMonthly ? 0 : ArgentUsualWeek.netToCome(job: job, config: config, base: base, interval: interval, now: now, calendar: calendar)
        var confirmed: ArgentJob = job
        confirmed.sessions = job.sessions.map { (s: PaySessionInput) -> PaySessionInput in
            return PaySessionInput(id: s.id, start: s.start, end: s.end, chosenStart: s.chosenStart, chosenEnd: s.chosenEnd,
                                   unpaid: s.unpaid)
        }
        let withUnconfirmed: ArgentEstimate = ArgentMonthlyPay.estimate(job: confirmed, config: config, base: base, interval: interval,
                                                                        now: now, calendar: calendar)
        let extra: Int = max(0, withUnconfirmed.netCents - done.netCents)
        let likely: Int = done.netCents + plannedNet + usualNet
        // Fourchette : ce qui vient des habitudes est moins sûr que le planning (rien en bas, moitié en plus en haut).
        let low: Int = done.netCents + plannedNet * 8 / 10
        let high: Int = likely + extra + usualNet / 2
        return ArgentForecast(realisedNetCents: done.netCents, lowCents: low - deductionsCents, likelyCents: likely - deductionsCents,
                              highCents: high - deductionsCents, toComeNetCents: plannedNet + usualNet, deductionsCents: deductionsCents,
                              usualNetCents: usualNet, isMonthly: isMonthly)
    }
}

/// Ta semaine type, jour par jour : personne ne bosse un peu chaque jour quand son contrat tient en deux ou trois jours. Pur.
enum ArgentUsualWeek {
    static let weeks: Int = 8

    /// Minutes payées de lundi à dimanche, en moyenne sur les semaines notées. Semaines vides et congés à part.
    static func minutes(job: ArgentJob, base: CalculationBase, now: Date, calendar: Calendar) -> (days: [Int], from: Date, to: Date)? {
        let monday: Date = PayRules.weekStart(of: now, calendar: calendar)
        var totals: [Int] = [Int](repeating: 0, count: 7)
        var count: Int = 0
        var from: Date = monday
        for back in 1...weeks {
            let start: Date = ArgentPeriod.addDays(-7 * back, to: monday, calendar: calendar)
            let end: Date = ArgentPeriod.addDays(7, to: start, calendar: calendar)
            let hasLeave: Bool = job.leaves.contains { calendar.startOfDay(for: $0.startDay) < end && calendar.startOfDay(for: $0.endDay) >= start }
            let mine: [PaySessionInput] = job.sessions.filter { $0.isConfirmed && $0.end != nil && $0.start >= start && $0.start < end }
            if hasLeave || mine.isEmpty { continue }
            count += 1
            from = start
            for s in mine {
                let kept: Int = SessionDurations.worked(base: base, start: s.start, end: s.end, chosenStart: s.chosenStart, chosenEnd: s.chosenEnd,
                                                        unpaid: s.unpaid, now: now, calendar: calendar).seconds
                totals[HorBlockedRules.weekdayIndex(s.start, calendar: calendar)] += kept / 60
            }
        }
        return count == 0 ? nil : (totals.map { $0 / count }, from, monday)
    }

    /// Net attendu sur les jours sans planning : après ton dernier créneau connu, jusqu'à la fin de la période ou du contrat.
    static func netToCome(job: ArgentJob, config: ArgentConfig, base: CalculationBase, interval: DateInterval, now: Date, calendar: Calendar) -> Int {
        guard interval.end > now, let usual = minutes(job: job, base: base, now: now, calendar: calendar) else { return 0 }
        let past: ArgentEstimate = ArgentEstimate.compute(sessions: job.sessions, rates: job.rates, config: config, base: base,
                                                          interval: DateInterval(start: usual.from, end: usual.to), periodicPremiums: false,
                                                          now: now, calendar: calendar)
        if past.seconds == 0 { return 0 }
        let total: Int = minutesToCome(usual: usual.days, job: job, config: config, base: base, interval: interval, now: now, calendar: calendar)
            .reduce(0) { $0 + $1.minutes }
        return total * 60 * past.netCents / past.seconds
    }

    /// Les minutes attendues, jour par jour, là où aucun planning n'est connu.
    static func minutesToCome(usual: [Int], job: ArgentJob, config: ArgentConfig, base: CalculationBase, interval: DateInterval, now: Date,
                              calendar: Calendar) -> [(day: Date, minutes: Int)] {
        let monday: Date = PayRules.weekStart(of: now, calendar: calendar)
        var day: Date = max(ArgentPeriod.addDays(1, to: calendar.startOfDay(for: now), calendar: calendar), interval.start)
        // Un planning donné couvre toute sa semaine : un jour vide y est un jour de repos. Une semaine vide entre deux semaines données aussi.
        // Un créneau noté loin devant ne dit rien des semaines d'avant.
        let given: Set<Date> = Set(job.shifts.map { PayRules.weekStart(of: $0.start, calendar: calendar) })
        func isGiven(_ day: Date) -> Bool {
            let week: Date = PayRules.weekStart(of: day, calendar: calendar)
            if given.contains(week) { return true }
            // La semaine en cours est connue dès que la suivante l'est.
            return given.contains(ArgentPeriod.addDays(7, to: week, calendar: calendar)) && (week == monday || given.contains(ArgentPeriod.addDays(-7, to: week, calendar: calendar)))
        }
        var end: Date = interval.end
        if let own = job.contract, let last = JobHistory.whole(own, in: job.history, calendar: calendar).end { end = min(end, ArgentPeriod.addDays(1, to: calendar.startOfDay(for: last), calendar: calendar)) }
        let away: [LeaveFact] = ArgentJob.withoutPay(job.leaves)
        let thisWeek: Date = ArgentPeriod.addDays(7, to: monday, calendar: calendar)
        // Semaine déjà faite sur d'autres jours que d'habitude : on ne la compte pas deux fois.
        let done: Int = ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: config, base: base,
                                               interval: DateInterval(start: monday, end: thisWeek), periodicPremiums: false,
                                               now: now, calendar: calendar).seconds / 60
        var leftThisWeek: Int = max(0, usual.reduce(0, +) - done)
        var result: [(day: Date, minutes: Int)] = []
        while day < end {
            var expected: Int = isGiven(day) ? 0 : usual[HorBlockedRules.weekdayIndex(day, calendar: calendar)]
            if away.contains(where: { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }) { expected = 0 }
            if day < thisWeek {
                expected = min(expected, leftThisWeek)
                leftThisWeek -= expected
            }
            if expected > 0 { result.append((day, expected)) }
            day = ArgentPeriod.addDays(1, to: day, calendar: calendar)
        }
        return result
    }
}

struct ArgentSpecialDay: Equatable {
    let day: Date
    let isHoliday: Bool
    let isSunday: Bool
    /// Les heures de ton planning ce jour-là. Vide : le créneau type.
    var planned: [PaySessionInput] = []
    /// Supplément brut estimé pour le créneau type (majoration et primes liées au jour), sans heures supplémentaires.
    let extraGrossCents: Int
}

enum ArgentPremiumPlanner {
    /// Ton créneau type un dimanche ou un férié, d'après tes trois derniers mois. Aucun ce jour-là : tes autres jours. Nil sans session.
    static func typical(job: ArgentJob, now: Date, calendar: Calendar) -> (startHour: Int, hours: Int)? {
        let from: Date = calendar.date(byAdding: .month, value: -3, to: now) ?? now
        let done: [PaySessionInput] = job.sessions.filter { $0.isConfirmed && $0.end != nil && $0.start >= from && $0.start <= now }
        let special: [PaySessionInput] = done.filter { calendar.component(.weekday, from: $0.start) == 1 || SchoolCalendarRules.isPublicHoliday($0.start, calendar: calendar) }
        let list: [PaySessionInput] = special.isEmpty ? done : special
        if list.isEmpty { return nil }
        // Un quart d'heure d'avance : 8:50 compte pour 9 h.
        let starts: [Int] = list.map { calendar.component(.hour, from: $0.start.addingTimeInterval(15 * 60)) }.sorted()
        let lengths: [Int] = list.map { Int((($0.end ?? $0.start).timeIntervalSince($0.start) / 3600).rounded()) }.sorted()
        return (starts[starts.count / 2], min(12, max(1, lengths[lengths.count / 2])))
    }

    /// Dimanches et fériés à venir. Un jour où tu travailles compte tes vraies heures, les autres un créneau type.
    static func days(from now: Date, count: Int, startHour: Int, hours: Int, job: ArgentJob, config: ArgentConfig,
                     calendar: Calendar) -> [ArgentSpecialDay] {
        var out: [ArgentSpecialDay] = []
        var noOvertime: ArgentConfig = config
        noOvertime.rules.overtime = nil
        noOvertime.rules.steps = []
        // Une prime due n'importe quel jour ne dit rien d'un dimanche.
        noOvertime.premiums.removeAll { $0.condition == .none }
        let today: Date = calendar.startOfDay(for: now)
        let real: Set<UUID> = Set(job.shifts.filter { !PlanningWeekRules.isOnLeave($0, leaves: job.leaves, calendar: calendar) }.map { $0.id })
        let planned: [Date: [PaySessionInput]] = Dictionary(grouping: job.plannedSessions(after: now).filter { real.contains($0.id) }) {
            calendar.startOfDay(for: $0.start)
        }
        for i in 0...max(1, count) {
            let day: Date = ArgentPeriod.addDays(i, to: today, calendar: calendar)
            let c: DateComponents = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            let holiday: Bool = FrenchHolidays.isHoliday(year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0,
                                                         scope: "", calendar: calendar)
            let sunday: Bool = c.weekday == 1
            if !holiday && !sunday { continue }
            let known: [PaySessionInput] = planned[day] ?? []
            // Aujourd'hui ne compte que s'il te reste du taf.
            if i == 0 && known.isEmpty { continue }
            guard let start = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: day) else { continue }
            let slots: [PaySessionInput] = known.isEmpty ? [PaySessionInput(start: start, end: start.addingTimeInterval(Double(hours) * 3600))] : known
            let interval: DateInterval = DateInterval(start: day, end: ArgentPeriod.addDays(2, to: day, calendar: calendar))
            let e: ArgentEstimate = ArgentEstimate.compute(sessions: slots, rates: job.rates, config: noOvertime, base: .exact,
                                                           interval: interval, periodicPremiums: false, now: now, calendar: calendar)
            out.append(ArgentSpecialDay(day: day, isHoliday: holiday, isSunday: sunday, planned: known,
                                        extraGrossCents: e.majorationCents + e.premiumGrossCents))
        }
        return out
    }
}

enum ArgentSimulator {
    /// Tes horaires habituels pour ce jour (0 = lundi), prêts à être ajoutés d'un toucher.
    static func usual(weekday: Int, weekStart: Date, shifts: [ShiftFact], now: Date, calendar: Calendar) -> [ArgentSimSlot] {
        let day: Date = ArgentPeriod.addDays(weekday, to: weekStart, calendar: calendar)
        // Des heures déjà prises ce jour-là ne rapportent rien de plus.
        let free: [PlanningHabitHours] = PlanningHabits.hours(for: day, shifts: shifts, now: now, limit: 8, calendar: calendar).filter { (one: PlanningHabitHours) -> Bool in
            guard let slot = PlanningHabits.interval(one, on: day, calendar: calendar) else { return false }
            return !shifts.contains(where: { $0.start < slot.end && $0.end > slot.start })
        }
        return free.prefix(4).map { (one: PlanningHabitHours) -> ArgentSimSlot in
            ArgentSimSlot(weekday: weekday, startHour: one.startMinutes / 60, hours: one.lengthMinutes / 60,
                          startExtra: one.startMinutes % 60, lengthExtra: one.lengthMinutes % 60)
        }
    }

    /// Jours de la semaine (0 = lundi) déjà travaillés ou prévus.
    static func busyDays(job: ArgentJob, weekStart: Date, now: Date, calendar: Calendar) -> Set<Int> {
        let end: Date = ArgentPeriod.addDays(7, to: weekStart, calendar: calendar)
        var out: Set<Int> = []
        for one in job.paid + job.plannedSessions(after: now) where one.start >= weekStart && one.start < end {
            if let day = calendar.dateComponents([.day], from: weekStart, to: calendar.startOfDay(for: one.start)).day { out.insert(day) }
        }
        return out
    }

    /// Créneaux imaginés de la semaine commençant le lundi `weekStart`.
    static func sessions(_ slots: [ArgentSimSlot], weekStart: Date, calendar: Calendar) -> [PaySessionInput] {
        var out: [PaySessionInput] = []
        for slot in slots {
            let day: Date = ArgentPeriod.addDays(slot.weekday, to: weekStart, calendar: calendar)
            guard let start = calendar.date(bySettingHour: slot.startHour, minute: slot.startExtra ?? 0, second: 0, of: day) else { continue }
            out.append(PaySessionInput(start: start, end: start.addingTimeInterval(Double(slot.lengthMinutes) * 60)))
        }
        return out
    }

    /// Semaine réelle (faite et prévue) puis la même avec les créneaux imaginés. Les vraies données ne bougent pas.
    static func week(job: ArgentJob, config: ArgentConfig, slots: [ArgentSimSlot], rate: Double?, base: CalculationBase,
                     weekStart: Date, now: Date, calendar: Calendar) -> (current: ArgentEstimate, simulated: ArgentEstimate) {
        let interval: DateInterval = DateInterval(start: weekStart, end: ArgentPeriod.addDays(7, to: weekStart, calendar: calendar))
        let real: [PaySessionInput] = job.paid + job.plannedSessions(after: now)
        let current: ArgentEstimate = ArgentEstimate.compute(sessions: real, rates: job.rates, config: config, base: base,
                                                             interval: interval, periodicPremiums: false, now: now, calendar: calendar)
        var rates: [PayRateEntry] = job.rates
        if let r = rate, r > 0 {
            rates = [PayRateEntry(effectiveDate: Date(timeIntervalSince1970: 0), hourlyGross: PayMath.decimal(r))]
        }
        let added: [PaySessionInput] = sessions(slots, weekStart: weekStart, calendar: calendar)
        let simulated: ArgentEstimate = ArgentEstimate.compute(sessions: real + added, rates: rates, config: config, base: base,
                                                               interval: interval, periodicPremiums: false, now: now, calendar: calendar)
        return (current, simulated)
    }
}

enum ArgentLive {
    /// Ce que la session en cours a ajouté à la semaine (majorations et heures au-delà du seuil comprises).
    static func gain(job: ArgentJob, config: ArgentConfig, base: CalculationBase, now: Date, calendar: Calendar) -> ArgentEstimate? {
        guard let running = job.sessions.last(where: { $0.end == nil && $0.isConfirmed }), now > running.start else { return nil }
        // Même durée que le chrono et les totaux : l'exact jusqu'à maintenant, l'arrondi vient à l'arrêt.
        let start: Date = running.start
        let weekStart: Date = PayRules.weekStart(of: start, calendar: calendar)
        let interval: DateInterval = DateInterval(start: weekStart, end: ArgentPeriod.addDays(14, to: weekStart, calendar: calendar))
        let others: [PaySessionInput] = job.sessions.filter { $0.id != running.id && ($0.end ?? now) > weekStart }
        let live: PaySessionInput = PaySessionInput(id: running.id, start: start, end: nil, unpaid: running.unpaid)
        let without: ArgentEstimate = ArgentEstimate.compute(sessions: others, rates: job.rates, config: config, base: base,
                                                             interval: interval, periodicPremiums: false, now: now, calendar: calendar)
        // Base exacte pour la session en cours : sa fin n'est pas encore connue.
        let with: ArgentEstimate = ArgentEstimate.compute(sessions: others + [live], rates: job.rates, config: config, base: base,
                                                          interval: interval, periodicPremiums: false, now: now, calendar: calendar)
        return ArgentEstimate(seconds: with.seconds - without.seconds, grossCents: with.grossCents - without.grossCents,
                              netCents: with.netCents - without.netCents)
    }
}

enum ArgentSlipStatus: Int, Equatable {
    case match
    case check
    case possible
    case likely

    var title: String {
        switch self {
        case .match: return "Ça colle"
        case .check: return "À vérifier"
        case .possible: return "Écart possible"
        case .likely: return "Écart probable"
        }
    }
}

struct ArgentSlipLine: Equatable {
    let label: String
    let paid: String
    let expected: String
    let status: ArgentSlipStatus
    let detail: String
    /// Payé divisé par attendu, pour le dessin. Nil sans rien d'attendu.
    var ratio: Double? = nil
}

enum ArgentPayslipCheck {
    private static func ratio(_ paid: Int, _ expected: Int) -> Double? {
        return expected > 0 && paid >= 0 ? Double(paid) / Double(expected) : nil
    }

    /// Compare chaque ligne saisie à l'estimation. Une ligne non saisie n'apparaît pas.
    static func lines(slip: ArgentPayslip, expected e: ArgentEstimate, expectedRate: Decimal?, smic: Decimal?,
                      rules: ConventionRules, money: (Int) -> String) -> [ArgentSlipLine] {
        var out: [ArgentSlipLine] = []
        if let paid = slip.paidMinutes {
            let mine: Int = e.seconds / 60
            let gap: Int = mine - paid
            let status: ArgentSlipStatus = abs(gap) <= 15 ? .match : (abs(gap) <= 60 ? .possible : .likely)
            out.append(ArgentSlipLine(label: "Heures payées", paid: Formatting.duration(minutes: paid),
                                      expected: Formatting.duration(minutes: mine), status: status,
                                      detail: gap > 15 ? "La fiche paie moins d'heures que l'estimation."
                                          : (gap < -15 ? "La fiche paie plus d'heures que l'estimation." : ""), ratio: ratio(paid, mine)))
        }
        if let rate = slip.rate {
            let paid: Decimal = PayMath.decimal(rate)
            var status: ArgentSlipStatus = .match
            var detail: String = ""
            if let mine = expectedRate, mine != paid {
                status = paid < mine ? .likely : .check
                detail = "Différent du taux saisi dans l'app."
            }
            if let m = rules.minimumRate, paid * 100 < Decimal(m.hourlyCents) {
                status = .likely
                detail = "Sous le minimum de ta convention."
            }
            if let legal = smic, paid < legal {
                status = .likely
                detail = "Sous le SMIC de la période (sauf cas particuliers : moins de 18 ans, apprentissage)."
            }
            out.append(ArgentSlipLine(label: "Taux horaire", paid: money(PayMath.roundedCents(paid)),
                                      expected: expectedRate.map { money(PayMath.roundedCents($0)) } ?? "Inconnu",
                                      status: status, detail: detail,
                                      ratio: expectedRate.flatMap { ratio(PayMath.roundedCents(paid), PayMath.roundedCents($0)) }))
        }
        append(&out, "Salaire de base", slip.baseCents, e.baseGrossCents, approximate: false, money: money)
        append(&out, "Majorations", slip.majorationCents, e.majorationCents, approximate: false, money: money)
        append(&out, "Primes", slip.premiumCents, e.premiumGrossCents + e.premiumNetCents, approximate: false, money: money)
        append(&out, "Brut total", slip.grossCents, e.grossCents, approximate: false, money: money)
        append(&out, "Net avant impôt", slip.netCents, e.netCents, approximate: true, money: money)
        return out
    }

    /// Tolérance : 1 € ou 1 % (5 % pour le net, qui vient d'un ratio approximatif).
    static func status(paid: Int, expected: Int, approximate: Bool) -> ArgentSlipStatus {
        let tolerance: Int = max(100, expected / (approximate ? 20 : 100))
        let gap: Int = paid - expected
        if abs(gap) <= tolerance { return .match }
        if approximate || gap > 0 { return .check }
        return abs(gap) > max(1000, expected / 20) ? .likely : .possible
    }

    private static func append(_ out: inout [ArgentSlipLine], _ label: String, _ paid: Int?, _ expected: Int,
                               approximate: Bool, money: (Int) -> String) {
        guard let p = paid else { return }
        let s: ArgentSlipStatus = status(paid: p, expected: expected, approximate: approximate)
        var detail: String = ""
        if s != .match { detail = p < expected ? "La fiche est en dessous de l'estimation." : "La fiche est au-dessus de l'estimation." }
        if s != .match && approximate { detail += " Le net dépend de tes cotisations." }
        out.append(ArgentSlipLine(label: label, paid: money(p), expected: money(expected), status: s, detail: detail, ratio: ratio(p, expected)))
    }

    static func message(month: String, lines: [ArgentSlipLine]) -> String? {
        let gaps: [ArgentSlipLine] = lines.filter { $0.status != .match }
        if gaps.isEmpty { return nil }
        var text: String = "Bonjour,\n\nEn relisant ma fiche de paie de \(month), je vois des points que je n'arrive pas à expliquer :\n"
        for l in gaps { text += "- \(l.label) : fiche \(l.paid), de mon côté environ \(l.expected)\n" }
        text += "\nPouvez-vous m'aider à comprendre ? Il y a peut-être une règle que je ne connais pas.\nMerci d'avance."
        return text
    }
}

struct ArgentReconciliationRow: Equatable {
    let key: String
    let title: String
    /// Heures du contrat sur le mois. Nil si le contrat commence ou finit dedans.
    let contractMinutes: Int?
    let doneMinutes: Int
    /// Ce que la fiche devrait payer : les heures faites, ou la base du mois plus les heures en plus si tu es mensualisé.
    let dueMinutes: Int
    let paidMinutes: Int?
    /// Dû moins payé : positif = heures peut-être pas payées, négatif = peut-être trop payées.
    /// nil sans heures dans l'app : on ne sait pas si tu as travaillé, donc rien à comparer.
    var gapMinutes: Int? {
        guard hasData, let paid = paidMinutes else { return nil }
        return dueMinutes - paid
    }
    /// Faux pour un mois où l'app n'a aucune heure : « pas de données », pas « 0 min ».
    var hasData: Bool { return doneMinutes > 0 }

    init(key: String, title: String, contractMinutes: Int?, doneMinutes: Int, dueMinutes: Int? = nil, paidMinutes: Int?) {
        self.key = key
        self.title = title
        self.contractMinutes = contractMinutes
        self.doneMinutes = doneMinutes
        self.dueMinutes = dueMinutes ?? doneMinutes
        self.paidMinutes = paidMinutes
    }
}

enum ArgentReconciliation {
    /// Heures du contrat sur un mois : heures par semaine x 52 / 12, les mêmes en février et en mars.
    /// Nil si le contrat ne couvre pas toute la période.
    static func contractMinutes(weeklyHours: Double, interval: DateInterval, start: Date, end: Date?, calendar: Calendar) -> Int? {
        guard weeklyHours > 0, ArgentMonthlyPay.coversWhole(interval, start: start, end: end, calendar: calendar) else { return nil }
        return ArgentMonthlyPay.minutes(weeklyHours: weeklyHours)
    }

    static func totalGapMinutes(_ rows: [ArgentReconciliationRow]) -> Int {
        return rows.reduce(0) { $0 + ($1.gapMinutes ?? 0) }
    }

    /// +1 ou -1 si l'écart dépasse le seuil dans le même sens sur les `months` derniers mois renseignés, sinon 0.
    /// `rows` est rangé du plus ancien au plus récent.
    static func persistentSign(_ rows: [ArgentReconciliationRow], months: Int, thresholdMinutes: Int) -> Int {
        let gaps: [Int] = rows.compactMap { $0.gapMinutes }
        guard months > 0, gaps.count >= months else { return 0 }
        let last: [Int] = Array(gaps.suffix(months))
        if last.allSatisfy({ $0 > thresholdMinutes }) { return 1 }
        if last.allSatisfy({ $0 < -thresholdMinutes }) { return -1 }
        return 0
    }
}
