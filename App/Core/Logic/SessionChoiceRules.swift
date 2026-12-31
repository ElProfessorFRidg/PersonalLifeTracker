import Foundation

/// Une réponse à « combien je compte ? », avec la durée vraiment comptée (pauses non payées retirées).
struct SessionChoice: Equatable, Identifiable {
    let answer: SessionQuickAnswer
    let countedSeconds: Int

    var id: String { return answer.id }
    var durationText: String { return Formatting.duration(seconds: countedSeconds) }
}

enum SessionChoiceRules {
    /// Heures pleines puis heure exacte. Une seule réponse quand l'autre ne changerait rien, ou compterait zéro.
    /// `planned` : le créneau du planning. Il passe devant quand il donne une autre durée. `usual` : tes heures habituelles, sans planning.
    static func choices(start: Date, end: Date, base: CalculationBase, unpaid: [BreakInterval], planned: ShiftFact? = nil,
                        usual: ShiftFact? = nil, calendar: Calendar) -> [SessionChoice] {
        var result: [SessionChoice] = []
        for answer in SessionQuickAnswer.options(start: start, end: end, calendar: calendar) {
            if answer.kind == .fullHours && base == .exact { continue }
            let kept = SessionDurations.worked(base: base, start: start, end: end, chosenStart: answer.chosenStart, chosenEnd: answer.chosenEnd,
                                               unpaid: unpaid, now: end, calendar: calendar)
            if answer.kind == .fullHours && kept.seconds == 0 { continue }
            result.append(SessionChoice(answer: answer, countedSeconds: kept.seconds))
        }
        if let slot = planned ?? usual, base == .fullHours,
           let choice = slotChoice(slot, kind: planned == nil ? .usual : .planned, start: start, end: end, unpaid: unpaid, calendar: calendar),
           !result.contains(where: { $0.countedSeconds == choice.countedSeconds }) {
            result.insert(choice, at: 0)
        }
        return result
    }

    /// Les heures du planning, seulement si elles seraient vraiment retenues : une heure claire garde son arrondi.
    private static func slotChoice(_ slot: ShiftFact, kind: SessionQuickAnswer.Kind, start: Date, end: Date, unpaid: [BreakInterval], calendar: Calendar) -> SessionChoice? {
        guard SessionDurations.resolvedBound(exact: start, chosen: slot.start, calendar: calendar) == slot.start,
              SessionDurations.resolvedBound(exact: end, chosen: slot.end, calendar: calendar) == slot.end, slot.end > slot.start else { return nil }
        let answer: SessionQuickAnswer = SessionQuickAnswer(kind: kind, chosenStart: slot.start, chosenEnd: slot.end,
                                                            seconds: SessionDurations.exactSeconds(start: slot.start, end: slot.end))
        let kept = SessionDurations.worked(base: .fullHours, start: start, end: end, chosenStart: slot.start, chosenEnd: slot.end,
                                           unpaid: unpaid, now: end, calendar: calendar)
        return kept.seconds > 0 ? SessionChoice(answer: answer, countedSeconds: kept.seconds) : nil
    }

    /// La réponse qui correspond à ce qui est compté maintenant. Nil si une heure reste à choisir, ou si elle a été choisie autrement.
    static func current(in choices: [SessionChoice], start: Date, end: Date, chosenStart: Date?, chosenEnd: Date?,
                        base: CalculationBase, calendar: Calendar) -> SessionChoice? {
        if base == .exact { return choices.first(where: { $0.answer.kind == .exact }) }
        guard let from = SessionDurations.resolvedBound(exact: start, chosen: chosenStart, calendar: calendar),
              let to = SessionDurations.resolvedBound(exact: end, chosen: chosenEnd, calendar: calendar) else { return nil }
        return choices.first { (c: SessionChoice) -> Bool in
            return SessionDurations.resolvedBound(exact: start, chosen: c.answer.chosenStart, calendar: calendar) == from
                && SessionDurations.resolvedBound(exact: end, chosen: c.answer.chosenEnd, calendar: calendar) == to
        }
    }

    /// Avancement entre l'arrivée et la fin prévue, de 0 à 1.
    static func fraction(start: Date, plannedEnd: Date, now: Date) -> Double {
        let total: TimeInterval = plannedEnd.timeIntervalSince(start)
        if total <= 0 { return 1 }
        return min(max(now.timeIntervalSince(start) / total, 0), 1)
    }
}

/// Dernière réponse donnée (pleine ou exacte), proposée d'office la fois suivante. Nil tant que rien n'a été choisi.
struct SessionAnswerMemory {
    static let key: String = "plt.session.lastAnswer"
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    var last: SessionQuickAnswer.Kind? {
        return defaults.string(forKey: SessionAnswerMemory.key).flatMap { SessionQuickAnswer.Kind(rawValue: $0) }
    }

    func remember(_ kind: SessionQuickAnswer.Kind) {
        defaults.set(kind.rawValue, forKey: SessionAnswerMemory.key)
    }
}

enum SessionPayRules {
    /// Net estimé que cette session ajoute à sa semaine, majorations comprises : mêmes règles que la Paie.
    /// Une session à confirmer est chiffrée comme si elle l'était. Nil sans taux, ou si la session n'est pas du taf de ce contrat.
    static func netCents(sessionID: UUID, chosenStart: Date?, chosenEnd: Date?, job: ArgentJob, config: ArgentConfig,
                         base: CalculationBase, now: Date, calendar: Calendar) -> Int? {
        guard job.hasRate, let session = job.sessions.first(where: { $0.id == sessionID }) else { return nil }
        guard let end = session.end else {
            return ArgentLive.gain(job: job, config: config, base: base, now: now, calendar: calendar)?.netCents
        }
        let weeks: Weeks = Weeks(session, end: end, chosenStart: chosenStart, chosenEnd: chosenEnd, job: job, now: now, calendar: calendar)
        let (without, with) = weeks.estimates(job: job, config: config, base: base, now: now, calendar: calendar)
        return with.netCents - without.netCents
    }

    /// Ce que ce net contient en plus du taux normal, une ligne par raison. Vide : rien ne s'ajoute. Nil sans taux, ou tant que ça tourne.
    static func extras(sessionID: UUID, chosenStart: Date?, chosenEnd: Date?, job: ArgentJob, config: ArgentConfig,
                       base: CalculationBase, now: Date, calendar: Calendar) -> [SessionPayExtra]? {
        guard job.hasRate, let session = job.sessions.first(where: { $0.id == sessionID }), let end = session.end else { return nil }
        let weeks: Weeks = Weeks(session, end: end, chosenStart: chosenStart, chosenEnd: chosenEnd, job: job, now: now, calendar: calendar)
        func lines(_ sessions: [PaySessionInput]) -> [PayRuleLine] {
            let kept: [PayInterval] = PayRules.retainedIntervals(sessions: sessions, base: base, now: now, calendar: calendar,
                                                                 window: (start: weeks.interval.start, end: weeks.interval.end))
            return PayRules.compute(intervals: kept, periodStart: weeks.interval.start, periodEnd: weeks.interval.end, rules: config.rules,
                                    rateOnDay: { PayCalculator.rate(on: $0, rates: job.rates, calendar: calendar) }, calendar: calendar).lines
        }
        // Les heures en plus se comptent sur la semaine : la différence avec et sans cette session, comme pour le net.
        var cents: [SessionPayExtra.Reason: Int] = [:]
        var seconds: [SessionPayExtra.Reason: [Decimal: Int]] = [:]
        for (list, sign) in [(lines(weeks.others + [weeks.counted]), 1), (lines(weeks.others), -1)] {
            for line in list {
                let reason: SessionPayExtra.Reason = SessionPayRules.reason(line, rules: config.rules)
                cents[reason, default: 0] += sign * line.majorationCents
                seconds[reason, default: [:]][line.percent, default: 0] += sign * line.seconds
            }
        }
        var result: [SessionPayExtra] = []
        if cents.values.contains(where: { $0 < 0 }) {
            // Une raison en a remplacé une autre : seul le total reste juste.
            let total: Int = cents.values.reduce(0, +)
            if total > 0 { result.append(SessionPayExtra(reason: .several, percent: nil, netCents: config.net(total))) }
        } else {
            for reason in SessionPayExtra.Reason.allCases {
                guard let gross = cents[reason], gross > 0 else { continue }
                let percents: [Decimal] = (seconds[reason] ?? [:]).filter { $0.value > 0 }.map { $0.key }
                result.append(SessionPayExtra(reason: reason, percent: percents.count == 1 ? percents.first : nil, netCents: config.net(gross)))
            }
        }
        let (without, with) = weeks.estimates(job: job, config: config, base: base, now: now, calendar: calendar)
        let premiums: Int = config.net(with.premiumGrossCents - without.premiumGrossCents) + with.premiumNetCents - without.premiumNetCents
        if premiums > 0 { result.append(SessionPayExtra(reason: .premium, percent: nil, netCents: premiums)) }
        return result
    }

    /// Nuit, dimanche ou férié touchés par ces heures alors que la règle n'est pas connue : rien n'est compté pour eux.
    static func missing(start: Date, end: Date, rules: ConventionRules, calendar: Calendar) -> [SessionPayExtra.Reason] {
        // Un repère : la nuit de 21 h à 6 h, comme dans « Demande-moi », et tous les fériés.
        let probe: ConventionRules = ConventionRules(night: PackNightRule(startMinute: 1260, endMinute: 360, percent: 0, source: ""))
        let parts: [PaySegment] = PayRules.segments(of: PayInterval(start: start, end: end), rules: probe, calendar: calendar)
        var found: [SessionPayExtra.Reason] = []
        if rules.publicHoliday == nil, parts.contains(where: { (part: PaySegment) -> Bool in
            let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: part.day)
            return FrenchHolidays.isHoliday(year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0, scope: PackHolidayRule.scopeAll, calendar: calendar)
        }) { found.append(.holiday) }
        if rules.sunday == nil, parts.contains(where: { calendar.component(.weekday, from: $0.day) == 1 }) { found.append(.sunday) }
        if rules.night == nil, parts.contains(where: { $0.category == .night }) { found.append(.night) }
        return found
    }

    /// Un dimanche en heures sup payé au taux des heures sup est une heure sup : c'est elle qui donne le montant.
    private static func reason(_ line: PayRuleLine, rules: ConventionRules) -> SessionPayExtra.Reason {
        var isOvertime: Bool = line.category == .normal
        if let band = line.band, rules.cumulationMode == .highest, let over = line.overtime ?? rules.overtime, band < over.bands.count {
            isOvertime = isOvertime || PayRules.percentDecimal(over.bands[band].percent) >= line.percent
        }
        if isOvertime { return .overtime }
        switch line.category {
        case .holiday: return .holiday
        case .sunday: return .sunday
        case .night, .normal: return .night
        }
    }

    /// La semaine de la session et la suivante, avec et sans elle.
    private struct Weeks {
        let interval: DateInterval
        let others: [PaySessionInput]
        let counted: PaySessionInput

        init(_ session: PaySessionInput, end: Date, chosenStart: Date?, chosenEnd: Date?, job: ArgentJob, now: Date, calendar: Calendar) {
            let weekStart: Date = PayRules.weekStart(of: session.start, calendar: calendar)
            let interval: DateInterval = DateInterval(start: weekStart, end: ArgentPeriod.addDays(14, to: weekStart, calendar: calendar))
            self.interval = interval
            others = job.sessions.filter { $0.id != session.id && $0.start < interval.end && ($0.end ?? now) > weekStart }
            counted = PaySessionInput(id: session.id, start: session.start, end: end, chosenStart: chosenStart, chosenEnd: chosenEnd,
                                      isConfirmed: true, unpaid: session.unpaid)
        }

        func estimates(job: ArgentJob, config: ArgentConfig, base: CalculationBase, now: Date, calendar: Calendar) -> (without: ArgentEstimate, with: ArgentEstimate) {
            func estimate(_ sessions: [PaySessionInput]) -> ArgentEstimate {
                return ArgentEstimate.compute(sessions: sessions, rates: job.rates, config: config, base: base, interval: interval,
                                              periodicPremiums: false, now: now, calendar: calendar)
            }
            return (without: estimate(others), with: estimate(others + [counted]))
        }
    }
}

/// Une part du net d'une session : « Dimanche +25 % », 19,77 €.
struct SessionPayExtra: Equatable, Identifiable {
    enum Reason: String, CaseIterable {
        case holiday, sunday, night, overtime, several, premium

        var title: String {
            switch self {
            case .holiday: return "Jour férié"
            case .sunday: return "Dimanche"
            case .night: return "Nuit"
            case .overtime: return "Heures en plus"
            case .several: return "Majorations"
            case .premium: return "Primes"
            }
        }
    }

    let reason: Reason
    /// Nil quand plusieurs taux se suivent.
    let percent: Decimal?
    let netCents: Int

    var id: String { return reason.rawValue }
}
