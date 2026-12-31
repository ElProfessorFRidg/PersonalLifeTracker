import Foundation

/// Ce qu'on écrit le plus souvent à son responsable.
enum WorkMessageKind: String, CaseIterable, Identifiable {
    case late
    case sick
    case accident
    case dayOff
    case leave
    case schedule
    case pay
    case payslip
    case missingHours
    case moreHours
    case certificate
    case transport
    case advance
    case internship
    case minimum
    case raiseHours

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .late: return "En retard"
        case .sick: return "Malade"
        case .dayOff: return "Un jour libre"
        case .leave: return "Des congés"
        case .schedule: return "Le planning"
        case .pay: return "Paie pas reçue"
        case .payslip: return "Fiche de paie"
        case .missingHours: return "Heures manquantes"
        case .moreHours: return "Plus d'heures"
        case .certificate: return "Attestation"
        case .transport: return "Transport"
        case .advance: return "Un acompte"
        case .internship: return "Stage payé"
        case .minimum: return "Taux sous le SMIC"
        case .raiseHours: return "Contrat à ajuster"
        case .accident: return "Accident au taf"
        }
    }

    var symbol: String {
        switch self {
        case .late: return "figure.run"
        case .sick: return "cross.case.fill"
        case .dayOff: return "calendar"
        case .leave: return "sun.max.fill"
        case .schedule: return "calendar.badge.clock"
        case .pay: return "eurosign.circle.fill"
        case .payslip: return "doc.plaintext.fill"
        case .missingHours: return "clock.badge.questionmark"
        case .moreHours: return "plus.circle.fill"
        case .certificate: return "doc.text.fill"
        case .transport: return "tram.fill"
        case .advance: return "eurosign.circle"
        case .internship: return "graduationcap.fill"
        case .minimum: return "arrow.up.right.circle.fill"
        case .raiseHours: return "arrow.up.forward.circle.fill"
        case .accident: return "bandage.fill"
        }
    }
}

/// Ce que l'app sait et qui entre dans le message.
struct WorkMessageFacts: Equatable {
    /// Le créneau en cours s'il n'est pas commencé, sinon le prochain.
    var shift: ShiftFact? = nil
    /// Lundi de la première semaine sans planning.
    var emptyWeek: Date? = nil
    /// Premier et dernier jour des congés à demander.
    var leaveFirst: Date? = nil
    var leaveLast: Date? = nil
    /// Le mois de paie dont on parle, et les heures notées dedans.
    var month: Date
    var monthMinutes: Int = 0
    /// Déjà fait ce mois-ci.
    var doneMinutes: Int = 0
    /// Ton abonnement de transport, et la part que l'employeur doit payer.
    var passCents: Int = 0
    var refundCents: Int = 0
    /// Le minimum de l'heure de stage, zéro sans stage en cours.
    var internCents: Int = 0
    /// Ton taux quand il est sous le SMIC, le SMIC, et ce qui manque en brut. Zéro sinon.
    var rateCents: Int = 0
    var smicCents: Int = 0
    var gapCents: Int = 0
    /// Ta moyenne sur douze semaines et la durée du contrat. Zéro sans dépassement.
    var averageMinutes: Int = 0
    var contractMinutes: Int = 0
    /// Un accident vient d'être noté. Et le dernier taf depuis hier : l'heure s'il tourne encore, sinon le jour.
    var hasAccident: Bool = false
    var lastWork: Date? = nil
    var isWorking: Bool = false
    /// Pourquoi tu es en retard, si tu l'as dit.
    var cause: String = ""
    /// Prénom du responsable, et le tien pour signer.
    var boss: String = ""
    var me: String = ""

    /// Un créneau commencé depuis moins de deux heures, sans session, est celui où tu es attendu.
    static func make(facts: AppFacts, boss: String, me: String, now: Date, calendar: Calendar) -> WorkMessageFacts {
        let work: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work }.sorted { $0.start < $1.start }
        let shift: ShiftFact? = work.first { (s: ShiftFact) -> Bool in
            if s.start > now { return true }
            return now < min(s.end, s.start.addingTimeInterval(7_200))
                && !facts.sessions.contains { $0.activity == .work && $0.start < s.end && ($0.end ?? now) > s.start }
        }
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let empty: Date? = (1...2).map { PlanningRules.shiftWeek(monday, by: $0, calendar: calendar) }.first { (week: Date) -> Bool in
            let end: Date = PlanningRules.shiftWeek(week, by: 1, calendar: calendar)
            return !work.contains { $0.start >= week && $0.start < end }
        }
        let month: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -1)
        let eve: Date = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? now
        let last: SessionFact? = facts.sessions.last { $0.activity == .work && $0.start >= eve && $0.start <= now }
        let hurt: Bool = facts.leaves.contains { $0.kind == LeaveKindChoice.accident.rawValue && $0.startDay >= eve && $0.startDay <= now }
        // Des congés notés et pas encore commencés : ce sont ceux à demander. Sinon une semaine, dans un mois.
        let coming: LeaveFact? = facts.leaves.filter { $0.kind == LeaveKindChoice.paid.rawValue && $0.startDay > now }.min { $0.startDay < $1.startDay }
        let later: Date = PlanningRules.shiftWeek(monday, by: 5, calendar: calendar)
        var result: WorkMessageFacts = WorkMessageFacts(shift: shift, emptyWeek: empty, month: month.start,
                                                        monthMinutes: facts.minutes(in: month, activity: .work, now: now, calendar: calendar),
                                                        doneMinutes: facts.minutes(in: FactPeriods.month(now, calendar: calendar), activity: .work, now: now, calendar: calendar),
                                                        boss: boss, me: me)
        result.leaveFirst = coming?.startDay ?? later
        result.leaveLast = coming?.endDay ?? calendar.date(byAdding: .day, value: 6, to: later)
        (result.hasAccident, result.lastWork, result.isWorking) = (hurt, last?.start, last?.isRunning ?? false)
        return result
    }

    /// Le message le plus utile maintenant : en retard à l'heure du créneau, le planning en fin de semaine s'il manque.
    func likely(now: Date, calendar: Calendar) -> WorkMessageKind {
        if hasAccident { return .accident }
        if let shift = shift, shift.start.timeIntervalSince(now) < 3_600 { return .late }
        if let shift = shift, shift.start.timeIntervalSince(now) < 8 * 3_600 { return .sick }
        let weekday: Int = calendar.component(.weekday, from: now)
        if emptyWeek != nil && (weekday >= 5 || weekday == 1) { return .schedule }
        return smicCents > 0 ? .minimum : .dayOff
    }
}

enum WorkMessage {
    /// Les sujets montrés d'abord : un seul quand il est déjà choisi en arrivant, sinon le plus probable et les courants. Le reste attend derrière « Autres ».
    static func topics(likely: WorkMessageKind, shown: WorkMessageKind, arrived: WorkMessageKind?, special: Set<WorkMessageKind>, showsAll: Bool) -> (list: [WorkMessageKind], hidden: Int) {
        // Stage, SMIC et contrat à ajuster seulement s'ils te concernent, et alors en tête.
        let rare: [WorkMessageKind] = [.internship, .minimum, .raiseHours]
        var all: [WorkMessageKind] = [likely]
        all += rare.filter { $0 != likely && special.contains($0) }
        all += WorkMessageKind.allCases.filter { $0 != likely && !rare.contains($0) }
        if !all.contains(shown) { all.insert(shown, at: 0) }
        if showsAll { return (all, 0) }
        if let arrived = arrived, arrived == shown { return ([shown], all.count - 1) }
        let usual: Set<WorkMessageKind> = [likely, shown, .late, .sick, .dayOff, .schedule]
        let list: [WorkMessageKind] = all.filter { usual.contains($0) || special.contains($0) }
        return (list, all.count - list.count)
    }

    /// `formal` : vouvoiement et signature. `day` ne sert qu'à « Un jour libre », `delay` qu'au retard.
    static func text(_ kind: WorkMessageKind, facts: WorkMessageFacts, formal: Bool, delay: Int, day: Date, now: Date, calendar: Calendar) -> String {
        let hello: String = formal ? "Bonjour," : (facts.boss.isEmpty ? "Salut," : "Salut \(facts.boss),")
        let body: String = formal ? vous(kind, facts: facts, delay: delay, day: day, now: now, calendar: calendar)
            : tu(kind, facts: facts, delay: delay, day: day, now: now, calendar: calendar)
        let sign: String = formal && !facts.me.isEmpty ? "\n\(facts.me)" : ""
        return "\(hello)\n\(body)\(sign)"
    }

    private static func tu(_ kind: WorkMessageKind, facts: WorkMessageFacts, delay: Int, day: Date, now: Date, calendar: Calendar) -> String {
        switch kind {
        case .late: return "Je vais avoir \(delay) min de retard\(QuoDelayRules.because(facts.cause))\(arrival(facts, delay: delay, now: now, calendar: calendar, formal: false)). Pardon pour l'attente !"
        case .sick: return "Je suis malade, je ne vais pas pouvoir venir\(slot(facts, now: now, calendar: calendar)). Je t'envoie le justificatif dès que je l'ai."
        case .dayOff: return "Est-ce que je pourrais ne pas travailler \(theDay(day, calendar: calendar)) ? Je peux échanger ou rattraper un autre jour. Merci !"
        case .leave: return "Est-ce que je pourrais avoir mes congés\(off(facts, calendar: calendar)) ? Dis-moi si ça te va. Merci !"
        case .schedule: return "Tu aurais le planning\(week(facts, calendar: calendar)) ? C'est pour m'organiser. Merci !"
        case .pay: return "Je n'ai pas encore reçu ma paie \(ofMonth(facts, calendar: calendar)). Tu peux regarder ? Merci !"
        case .payslip: return "Je n'ai pas reçu ma fiche de paie \(ofMonth(facts, calendar: calendar)). Tu peux me l'envoyer ? Merci !"
        case .missingHours: return "Je crois qu'il manque des heures sur ma paie \(ofMonth(facts, calendar: calendar)).\(noted(facts)) On peut regarder ensemble ?"
        case .moreHours: return "Si tu as besoin de monde, je peux faire plus d'heures en ce moment. Dis-moi !"
        case .certificate: return "J'ai besoin d'une attestation de travail. Tu peux me la faire ? Merci !"
        case .transport: return "J'ai un abonnement de transport\(price(facts)) pour venir au taf. Je te l'envoie comment pour la part employeur ?\(share(facts)) Merci !"
        case .advance: return "Est-ce que je pourrais avoir un acompte sur ma paie \(ofMonth(now, calendar: calendar)) ?\(done(facts)) Merci !"
        case .internship: return "Vu la durée de mon stage, la gratification est obligatoire\(minimum(facts)). Tu sais quand elle est versée ? Merci !"
        case .minimum: return "Mon taux est à \(euros(facts.rateCents)) brut de l'heure, alors que le SMIC est à \(euros(facts.smicCents)). Tu peux regarder ?\(catchUp(facts)) Merci !"
        case .raiseHours: return "\(regular(facts)) Mon contrat devrait passer à cette durée. Tu peux préparer l'avenant ? Merci !"
        case .accident: return "J'ai eu un accident au taf\(moment(facts, now: now, calendar: calendar)). Tu peux le déclarer à la Sécu ? C'est à faire sous 48 h. Je t'envoie le certificat du médecin dès que je l'ai."
        }
    }

    private static func vous(_ kind: WorkMessageKind, facts: WorkMessageFacts, delay: Int, day: Date, now: Date, calendar: Calendar) -> String {
        switch kind {
        case .late: return "Je vais avoir environ \(delay) min de retard\(QuoDelayRules.because(facts.cause))\(arrival(facts, delay: delay, now: now, calendar: calendar, formal: true)). Veuillez m'excuser."
        case .sick: return "Je suis malade et je ne pourrai pas venir\(slot(facts, now: now, calendar: calendar)). Je vous envoie le justificatif dès que je l'ai."
        case .dayOff: return "Serait-il possible de ne pas travailler \(theDay(day, calendar: calendar)) ? Je peux échanger ou rattraper un autre jour. Merci d'avance."
        case .leave: return "Je souhaiterais prendre mes congés payés\(off(facts, calendar: calendar)). Pourriez-vous me confirmer que c'est possible ? Merci d'avance."
        case .schedule: return "Pourriez-vous m'envoyer le planning\(week(facts, calendar: calendar)) ? Merci d'avance."
        case .pay: return "Je n'ai pas encore reçu ma paie \(ofMonth(facts, calendar: calendar)). Pourriez-vous vérifier ? Merci d'avance."
        case .payslip: return "Je n'ai pas reçu ma fiche de paie \(ofMonth(facts, calendar: calendar)). Pourriez-vous me l'envoyer ? Merci d'avance."
        case .missingHours: return "Je pense qu'il manque des heures sur ma paie \(ofMonth(facts, calendar: calendar)).\(noted(facts)) Pourrions-nous vérifier ensemble ?"
        case .moreHours: return "Je suis disponible pour faire plus d'heures en ce moment, si vous avez besoin. Bonne journée."
        case .certificate: return "J'aurais besoin d'une attestation de travail. Pourriez-vous me l'envoyer ? Merci d'avance."
        case .transport: return "J'ai un abonnement de transport\(price(facts)) pour venir travailler. Comment vous l'envoyer pour la prise en charge par l'employeur ?\(share(facts)) Merci d'avance."
        case .advance: return "Serait-il possible d'avoir un acompte sur ma paie \(ofMonth(now, calendar: calendar)) ?\(done(facts)) Merci d'avance."
        case .internship: return "Vu la durée de mon stage, la gratification est obligatoire\(minimum(facts)). Pourriez-vous me dire quand elle est versée ? Merci d'avance."
        case .minimum: return "Mon taux est à \(euros(facts.rateCents)) brut de l'heure, alors que le SMIC est à \(euros(facts.smicCents)). Pourriez-vous le corriger ?\(catchUp(facts)) Merci d'avance."
        case .raiseHours: return "\(regular(facts)) D'après l'article L3123-13 du Code du travail, mon contrat devrait passer à cette durée. Pourriez-vous préparer l'avenant ? Merci d'avance."
        case .accident: return "J'ai eu un accident au travail\(moment(facts, now: now, calendar: calendar)). Pourriez-vous le déclarer à la Sécurité sociale sous 48 h ? Je vous envoie le certificat médical dès que je l'ai."
        }
    }

    private static func off(_ facts: WorkMessageFacts, calendar: Calendar) -> String {
        guard let first = facts.leaveFirst else { return "" }
        let last: Date = max(first, facts.leaveLast ?? first)
        return (calendar.isDate(first, inSameDayAs: last) ? " le " : " ") + DonneesText.span(first, last, calendar: calendar)
    }

    private static func minimum(_ facts: WorkMessageFacts) -> String {
        if facts.internCents <= 0 { return "" }
        return ", au moins \(euros(facts.internCents)) de l'heure"
    }

    private static func regular(_ facts: WorkMessageFacts) -> String {
        if facts.averageMinutes == 0 { return "Je fais régulièrement plus d'heures que mon contrat." }
        return "Sur les douze dernières semaines, j'ai fait \(Formatting.duration(minutes: facts.averageMinutes)) par semaine en moyenne, pour un contrat de \(Formatting.duration(minutes: facts.contractMinutes))."
    }

    private static func moment(_ facts: WorkMessageFacts, now: Date, calendar: Calendar) -> String {
        guard let last = facts.lastWork else { return "" }
        if facts.isWorking { return " aujourd'hui vers \(Formatting.clock(now, calendar: calendar))" }
        return calendar.isDate(last, inSameDayAs: now) ? " aujourd'hui" : " hier"
    }

    private static func catchUp(_ facts: WorkMessageFacts) -> String {
        return facts.gapCents > 0 ? " D'après mes heures, il manque \(euros(facts.gapCents)) brut." : ""
    }

    static func euros(_ cents: Int) -> String {
        return "\(cents / 100),\(String(format: "%02d", cents % 100))\u{00A0}€"
    }

    /// Déjà en retard : l'arrivée part de maintenant. Sinon : de l'heure du créneau.
    private static func arrival(_ facts: WorkMessageFacts, delay: Int, now: Date, calendar: Calendar, formal: Bool) -> String {
        guard let shift = facts.shift, shift.start.timeIntervalSince(now) < 12 * 3_600 else { return "" }
        let time: String = Formatting.clock(QuoDelayRules.arrival(start: shift.start, delay: delay, now: now), calendar: calendar)
        return formal ? " et j'arriverai vers \(time)" : ", j'arrive vers \(time)"
    }

    private static func slot(_ facts: WorkMessageFacts, now: Date, calendar: Calendar) -> String {
        guard let shift = facts.shift else { return "" }
        let hours: String = "de \(Formatting.clock(shift.start, calendar: calendar)) à \(Formatting.clock(shift.end, calendar: calendar))"
        if calendar.isDate(shift.start, inSameDayAs: now) { return " aujourd'hui \(hours)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(shift.start, inSameDayAs: tomorrow) { return " demain \(hours)" }
        return " \(DonneesText.dayTitle(shift.start, calendar: calendar)) \(hours)"
    }

    private static func theDay(_ day: Date, calendar: Calendar) -> String {
        return "le \(DonneesText.dayTitle(day, calendar: calendar))"
    }

    private static func week(_ facts: WorkMessageFacts, calendar: Calendar) -> String {
        guard let monday = facts.emptyWeek else { return "" }
        let c: DateComponents = calendar.dateComponents([.day, .month], from: monday)
        return " de la semaine du \(c.day == 1 ? "1er" : "\(c.day ?? 0)") \(DonneesText.months[max(0, (c.month ?? 1) - 1)])"
    }

    private static func price(_ facts: WorkMessageFacts) -> String {
        return facts.passCents > 0 ? " à \(ArgentParse.text(cents: facts.passCents))\u{00A0}€ par mois" : ""
    }

    private static func share(_ facts: WorkMessageFacts) -> String {
        return facts.refundCents > 0 ? " D'après mon calcul, ça fait \(ArgentParse.text(cents: facts.refundCents))\u{00A0}€ par mois." : ""
    }

    /// « de novembre », « d'octobre ».
    private static func ofMonth(_ facts: WorkMessageFacts, calendar: Calendar) -> String {
        return ofMonth(facts.month, calendar: calendar)
    }

    /// Un acompte paie des heures déjà faites : elles sont dans le message.
    private static func done(_ facts: WorkMessageFacts) -> String {
        return facts.doneMinutes > 0 ? " J'ai déjà fait \(Formatting.duration(minutes: facts.doneMinutes)) ce mois-ci." : ""
    }

    private static func ofMonth(_ date: Date, calendar: Calendar) -> String {
        let name: String = DonneesText.months[max(0, calendar.component(.month, from: date) - 1)]
        return "aeiouéâ".contains(name.first ?? "x") ? "d'\(name)" : "de \(name)"
    }

    private static func noted(_ facts: WorkMessageFacts) -> String {
        return facts.monthMinutes > 0 ? " J'ai noté \(Formatting.duration(minutes: facts.monthMinutes))." : ""
    }
}

/// Le sujet demandé depuis Siri, lu une seule fois par l'écran.
enum WorkMessageAsk {
    static let key: String = "plt.work_messages.asked"

    static func save(_ kind: String, defaults: UserDefaults = UserDefaults.standard) {
        defaults.set(kind, forKey: key)
    }

    static func take(defaults: UserDefaults = UserDefaults.standard) -> WorkMessageKind? {
        let asked: WorkMessageKind? = defaults.string(forKey: key).flatMap { WorkMessageKind(rawValue: $0) }
        defaults.removeObject(forKey: key)
        return asked
    }
}
