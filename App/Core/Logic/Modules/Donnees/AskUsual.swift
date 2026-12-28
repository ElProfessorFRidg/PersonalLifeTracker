import Foundation

/// « Je suis libre samedi ? » sans planning rentré : « rien de prévu » serait faux pour qui bosse tous les samedis. Pur.
enum AskUsual {
    static let basis: String = "D'après tes heures des dernières semaines."
    private static let empty: [String] = ["Rien de prévu", "Oui, rien de prévu", "J'ai aucun créneau", "Ajoute ton planning et je te réponds"]

    /// « Samedi : libre » sur chaque ligne compte aussi.
    private static func saysNothing(_ text: String) -> Bool {
        return empty.contains(where: { text.hasPrefix($0) }) || text.components(separatedBy: "\n").allSatisfy { $0.hasSuffix(" : libre") }
    }

    /// La réponse, ou tes jours d'habitude quand elle dit « rien » pour une semaine sans planning.
    static func completed(_ answer: AskAnswer, question: String, facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        guard answer.understood, saysNothing(answer.text), !answer.text.contains("«"),
              !answer.text.contains("prévu en ") || answer.text.contains("prévu en taf") else { return answer }
        let words: [String] = DonneesText.words(QuickTyping.fixed(question))
        let day: Date? = AskContext.nextDay(words, now: now, calendar: calendar)
        let asked: DateInterval? = day.map { FactPeriods.day($0, calendar: calendar) } ?? AskRules.period(words, now: now, calendar: calendar)?.interval
        let days: [ShiftFact] = usual(in: asked, facts: facts, now: now, calendar: calendar)
        guard let first = days.first else { return answer }
        func name(_ shift: ShiftFact) -> String { return DonneesText.weekdays[calendar.component(.weekday, from: shift.start) - 1] }
        func hours(_ shift: ShiftFact) -> String { return AskRules.span(shift, calendar: calendar) }
        var found: AskAnswer = answer
        found.basis = basis
        if days.count == 1 {
            found.text = "Rien de noté, mais d'habitude tu bosses le \(name(first)), \(hours(first))."
        } else {
            found.text = "Rien de noté. D'habitude tu bosses :\n" + days.map { "\(DonneesText.capitalized(name($0))) \(hours($0))" }.joined(separator: "\n")
        }
        return found
    }

    /// Tes créneaux d'habitude dans cette période, une semaine au plus. Une semaine qui a déjà du taf au planning n'en a pas besoin.
    static func usual(in asked: DateInterval?, facts: AppFacts, now: Date, calendar: Calendar) -> [ShiftFact] {
        let from: Date = max(asked?.start ?? now, now)
        let to: Date = asked?.end ?? .distantFuture
        if to <= now { return [] }
        let planned: Set<Date> = Set(facts.shifts.filter { $0.activity == .work }.map { PlanningRules.weekStart(for: $0.start, calendar: calendar) })
        let last: Date? = facts.lastDay()
        return PlanningHabits.upcoming(shifts: LivedShifts.habits(facts, now: now, calendar: calendar), leaves: facts.leaves, from: from, days: 7, now: now, calendar: calendar)
            .filter { (one: ShiftFact) -> Bool in
                return one.start < to && !planned.contains(PlanningRules.weekStart(for: one.start, calendar: calendar))
                    && facts.isHired(on: one.start, now: now, calendar: calendar) && (last.map { one.start < $0.addingTimeInterval(86_400) } ?? true)
            }
    }
}
