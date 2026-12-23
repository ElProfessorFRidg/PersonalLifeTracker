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
        let weekStart: Date = PayRules.weekStart(of: session.start, calendar: calendar)
        let interval: DateInterval = DateInterval(start: weekStart, end: ArgentPeriod.addDays(14, to: weekStart, calendar: calendar))
        let others: [PaySessionInput] = job.sessions.filter { $0.id != sessionID && $0.start < interval.end && ($0.end ?? now) > weekStart }
        let counted: PaySessionInput = PaySessionInput(id: sessionID, start: session.start, end: end, chosenStart: chosenStart,
                                                       chosenEnd: chosenEnd, isConfirmed: true, unpaid: session.unpaid)
        let without: ArgentEstimate = ArgentEstimate.compute(sessions: others, rates: job.rates, config: config, base: base,
                                                             interval: interval, periodicPremiums: false, now: now, calendar: calendar)
        let with: ArgentEstimate = ArgentEstimate.compute(sessions: others + [counted], rates: job.rates, config: config, base: base,
                                                          interval: interval, periodicPremiums: false, now: now, calendar: calendar)
        return with.netCents - without.netCents
    }
}
