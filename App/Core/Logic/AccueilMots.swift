import Foundation

// Le bonjour de l'Accueil et la phrase dessous. Elle part toujours de ce qui se passe vraiment (planning, session, congé) et change
// chaque jour. Pur. Règles d'écriture : tutoiement, aucun accord au masculin ou au féminin, pas de reproche, pas de montant.

/// Ce que la phrase a besoin de savoir.
struct MotsInput {
    var now: Date
    var calendar: Calendar
    var running: SessionFact? = nil
    var isPaused: Bool = false
    /// Fin prévue de la session en cours, nil sans créneau.
    var plannedEnd: Date? = nil
    var idle: AccueilIdle = .nothing
    /// Prochain créneau, taf ou cours.
    var next: AccueilSlot? = nil
    /// Ton prochain créneau d'habitude, quand rien n'est au planning avant lui.
    var usual: ShiftFact? = nil
    /// Taf et cours confirmés aujourd'hui.
    var doneMinutes: Int = 0
    /// Un premier service déjà fait aujourd'hui. Une matinée de cours n'en est pas un.
    var isBetweenServices: Bool = false
    /// Le dernier cours du jour est passé.
    var isAfterClasses: Bool = false
    var weekGap: HoursGap? = nil
    /// Congé en cours aujourd'hui.
    var leave: LeaveFact? = nil
    /// Les prochains congés payés.
    var nextLeave: LeaveFact? = nil
    var contract: ContractFact? = nil
    var isRough: Bool = false
    var isFirstDay: Bool = false
    /// Une nuit de taf vient de finir.
    var isAfterNight: Bool = false
    /// Contrat fini depuis peu, sans suite.
    var finished: FinishedContract? = nil
    /// Le dernier service du contrat, aujourd'hui.
    var lastService: ShiftFact? = nil
    /// La veille, le jour ou le soir du premier créneau d'un nouveau taf.
    var debut: NewJobDay? = nil
    /// La reprise après un arrêt ou des congés.
    var comeback: LeaveReturn? = nil
    /// Phrases tirées de tes habitudes, celles qui tombent bien d'abord.
    var lexique: [String] = []
}

enum MotsMoment: Equatable {
    case firstDay
    case rough
    case paused
    /// Session lancée il y a moins d'un quart d'heure.
    case started
    case running(since: String)
    case remaining(minutes: Int, end: String, isPastHalf: Bool)
    case overdue
    case errand(since: String)
    case missed(from: String)
    case fete(String, hasShift: Bool)
    case anniversary(years: Int, employer: String?)
    case sick
    case leave(daysLeft: Int)
    /// Plus rien à faire avant les congés : `from`, « demain » ou « lundi ».
    case leaveAhead(days: Int, from: String)
    /// Congé sans solde ou autre : la raison peut être difficile, aucun « profite ».
    case away
    case soon(minutes: Int)
    case later(minutes: Int, at: String, activity: ActivityType)
    /// Entre deux services du même jour.
    case split(minutes: Int, at: String)
    case earlyTomorrow(at: String)
    case done(minutes: Int, gap: HoursGap?)
    /// Le matin, après une nuit de taf.
    case nightDone
    /// Entre minuit et 5 h, avec du taf ou des cours dans la journée.
    case deepNight(at: String)
    /// Au taf la nuit du 31 décembre, passé minuit.
    case newYearShift(year: Int, end: String?)
    /// `isEarly` : dernier service fait, le contrat finit demain ou après.
    case contractOver(minutes: Int, isEarly: Bool)
    /// Le dernier service du contrat, avant ou pendant.
    case lastService(at: String, isRunning: Bool)
    /// En cours, sans rien à démarrer.
    case inClass(until: String)
    case debut(NewJobDay)
    case comeback(LeaveReturn)
    /// Cours du jour finis, que l'app les compte ou non.
    case classesOver(isLastOfWeek: Bool)
    case holiday
    /// Férié demain : `at`, l'heure du taf ou des cours s'il y en a quand même.
    case holidayTomorrow(at: String?)
    /// Rien au planning, mais c'est ton jour : `day` est « demain » ou « samedi », nil aujourd'hui.
    case usual(at: String, day: String?)
    case tomorrow(at: String, activity: ActivityType)
    case free(days: Int, until: String)
    case nothing
}

enum AccueilMots {
    static let startedMinutes: Int = 15
    static let lastStretchMinutes: Int = 30
    static let soonMinutes: Int = 60

    // MARK: Bonjour

    /// « Bonjour Léa », « Salut Léa » un jour sur trois, « Bonsoir Léa » de 18 h à 5 h.
    static func hello(name: String?, now: Date, calendar: Calendar) -> String {
        let hour: Int = calendar.component(.hour, from: now)
        let word: String = hour >= 18 || hour < 5 ? "Bonsoir" : dayNumber(now, calendar: calendar) % 3 == 2 ? "Salut" : "Bonjour"
        return name.map { "\(word) \($0)" } ?? word
    }

    /// Une nuit de trois heures au moins, commencée la veille au soir ou avant 3 h, finie entre 4 h et 11 h il y a moins de cinq heures.
    static func isAfterNight(_ sessions: [SessionFact], now: Date, calendar: Calendar) -> Bool {
        guard let last = sessions.last(where: { $0.activity == .work && $0.end != nil }), let end = last.end, end <= now, now.timeIntervalSince(end) < 5 * 3600,
              end.timeIntervalSince(last.start) >= 3 * 3600, calendar.isDate(end, inSameDayAs: now), (4..<11).contains(calendar.component(.hour, from: end)) else { return false }
        return !calendar.isDate(last.start, inSameDayAs: end) || calendar.component(.hour, from: last.start) < 3
    }

    // MARK: Phrase

    /// `turn` : combien de fois la phrase a été touchée. Chaque toucher donne la suivante.
    static func phrase(_ input: MotsInput, turn: Int = 0) -> String {
        let now: MotsMoment = moment(input)
        if turn == 0, let text = surprise(now, at: input.now, calendar: input.calendar) { return text }
        let list: [String] = lines(now, input)
        return list[turn % list.count]
    }

    /// Combien de phrases existent en ce moment : après la dernière, on a tout vu.
    static func count(_ input: MotsInput) -> Int { return lines(moment(input), input).count }

    /// Les phrases du moment et celles de tes habitudes, une sur deux. Deux jours sur trois, l'habitude ouvre, si rien ne presse.
    static func lines(_ now: MotsMoment, _ input: MotsInput) -> [String] {
        let own: [String] = variants(now, now: input.now, calendar: input.calendar)
        // Une phrase par jour et par moment : elle ne bouge pas d'un passage à l'autre, et ne revient qu'après toutes les autres.
        let day: Int = dayNumber(input.now, calendar: input.calendar)
        let turned: [String] = own.indices.map { own[($0 + day + rank(now)) % own.count] }
        let habits: [String] = accepts(now) ? input.lexique : []
        if habits.isEmpty { return tonight(turned, now, input) }
        let isFirst: Bool = isCalm(now) && day % 3 != 0
        let pair: (first: [String], second: [String]) = isFirst ? (habits, turned) : (turned, habits)
        var result: [String] = []
        for i in 0..<max(habits.count, turned.count) {
            if i < pair.first.count { result.append(pair.first[i]) }
            if i < pair.second.count { result.append(pair.second[i]) }
        }
        return tonight(result, now, input)
    }

    /// Un jour calme, la phrase du soir n'est plus celle du matin.
    private static func tonight(_ list: [String], _ now: MotsMoment, _ input: MotsInput) -> [String] {
        guard isCalm(now), list.count >= 4, input.calendar.component(.hour, from: input.now) >= 18 else { return list }
        return Array(list[2...] + list[..<2])
    }

    /// Un arrêt, une journée difficile ou une arrivée à confirmer : pas de clin d'œil sur le rythme. En congé, on ne parle pas du taf.
    static func accepts(_ moment: MotsMoment) -> Bool {
        switch moment {
        case .rough, .sick, .away, .firstDay, .missed, .leave, .leaveAhead, .nightDone, .deepNight, .newYearShift, .debut, .comeback: return false
        default: return true
        }
    }

    /// Rien ne presse : l'habitude peut passer devant.
    private static func isCalm(_ moment: MotsMoment) -> Bool {
        switch moment {
        case .nothing, .free, .tomorrow, .holiday, .done, .leave, .leaveAhead: return true
        case .later(let minutes, _, _): return minutes >= 120
        default: return false
        }
    }

    /// Clins d'œil, seulement quand la phrase n'a rien de pressé à dire.
    static func surprise(_ moment: MotsMoment, at now: Date, calendar: Calendar) -> String? {
        switch moment {
        case .nothing, .free, .tomorrow, .holiday, .done, .running: break
        default: return nil
        }
        let c: DateComponents = calendar.dateComponents([.month, .day, .weekday, .hour, .minute], from: now)
        if let h = c.hour, h == c.minute, h == 11 || h == 22 { return "\(h):\(h). Fais un vœu." }
        if c.hour == 12, c.minute == 34 { return "12:34. Joli timing." }
        if c.month == 4, c.day == 1 { return "Vérifie ton dos, on est le 1er avril." }
        if c.day == 13, c.weekday == 6 { return "Vendredi 13. Moi, je croise les doigts." }
        if c.month == 2, c.day == 29 { return "29 février. Rendez-vous dans quatre ans." }
        return nil
    }

    /// Le dessin du jour. Rien quand la journée est dure, ou pendant un arrêt ou un congé pour un proche.
    static func feast(_ i: MotsInput) -> FeastKind? {
        if i.isRough { return nil }
        if let leave = i.leave, LeaveKindChoice(rawValue: leave.kind)?.isDelicate == true { return nil }
        return FeastKind.today(i.now, calendar: i.calendar)
    }

    static func moment(_ i: MotsInput) -> MotsMoment {
        if let session = i.running { return runningMoment(session, input: i) }
        if i.isRough { return .rough }
        if i.isFirstDay { return .firstDay }
        let today: Date = i.calendar.startOfDay(for: i.now)
        if let leave = i.leave, !leave.isPaid { return leave.isIllness ? .sick : .away }
        if i.leave?.kind == LeaveKindChoice.family.rawValue { return .away }
        if i.leave == nil, case .inClass(let slot) = i.idle { return .inClass(until: clock(slot.end, i)) }
        if i.leave == nil, case .missed(_, let from) = i.idle { return .missed(from: clock(from, i)) }

        let days: Int? = i.next.flatMap { i.calendar.dateComponents([.day], from: today, to: i.calendar.startOfDay(for: $0.start)).day }
        let tomorrow: Date = i.calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let isHolidayTomorrow: Bool = SchoolCalendarRules.isPublicHoliday(tomorrow, calendar: i.calendar)
        if i.leave == nil, let debut = i.debut { return .debut(debut) }
        if i.leave == nil, let back = i.comeback { return .comeback(back) }
        if let fete = fete(i.now, calendar: i.calendar) {
            let hasShift: Bool = days == 0 && i.leave == nil
            return .fete(isHolidayTomorrow && !hasShift && days != 1 ? "\(fete) Demain, c'est férié." : fete, hasShift: hasShift)
        }
        if i.isAfterNight { return .nightDone }
        if let contract = i.contract, let years = years(contract, i) { return .anniversary(years: years, employer: contract.employerName) }
        if i.leave?.kind == LeaveKindChoice.holiday.rawValue { return .holiday }
        if let leave = i.leave {
            let left: Int = i.calendar.dateComponents([.day], from: today, to: i.calendar.startOfDay(for: leave.endDay)).day ?? 0
            return .leave(daysLeft: left + 1)
        }
        if let slot = i.next, days == 0 {
            let wait: Int = max(1, Int(slot.start.timeIntervalSince(i.now)) / 60)
            if let last = i.lastService, last.start == slot.start { return .lastService(at: clock(last.start, i), isRunning: false) }
            if wait > 2 * soonMinutes, i.calendar.component(.hour, from: i.now) < 5 { return .deepNight(at: clock(slot.start, i)) }
            if wait > soonMinutes, slot.activity == .work, i.isBetweenServices { return .split(minutes: rounded(wait), at: clock(slot.start, i)) }
            return wait <= soonMinutes ? .soon(minutes: wait) : .later(minutes: rounded(wait), at: clock(slot.start, i), activity: slot.activity)
        }
        if let ahead = leaveAhead(i, today: today) { return ahead }
        if let slot = i.next, days == 1, i.calendar.component(.hour, from: i.now) >= 20, i.calendar.component(.hour, from: slot.start) < 9 {
            return .earlyTomorrow(at: clock(slot.start, i))
        }
        if isHolidayTomorrow { return .holidayTomorrow(at: days == 1 ? i.next.map { clock($0.start, i) } : nil) }
        if let finished = i.finished, finished.isAfterLastService { return .contractOver(minutes: finished.minutes, isEarly: true) }
        if i.doneMinutes > 0 { return .done(minutes: i.doneMinutes, gap: i.weekGap) }
        if i.isAfterClasses { return .classesOver(isLastOfWeek: i.calendar.component(.weekday, from: i.now) == 6 && days != 1) }
        if SchoolCalendarRules.isPublicHoliday(i.now, calendar: i.calendar) { return .holiday }
        if let finished = i.finished, finished.days <= FinishedContract.farewellDays { return .contractOver(minutes: finished.minutes, isEarly: false) }
        if let usual = i.usual {
            let wait: Int = i.calendar.dateComponents([.day], from: today, to: i.calendar.startOfDay(for: usual.start)).day ?? 0
            return .usual(at: clock(usual.start, i), day: wait <= 0 ? nil : wait == 1 ? "demain" : dayWord(usual.start, days: wait, calendar: i.calendar))
        }
        guard let slot = i.next, let wait = days else { return .nothing }
        if wait == 1 { return .tomorrow(at: clock(slot.start, i), activity: slot.activity) }
        return .free(days: wait, until: dayWord(slot.start, days: wait, calendar: i.calendar))
    }

    /// Le dernier taf est fini et les congés commencent dans trois jours au plus, week-end compris.
    private static func leaveAhead(_ i: MotsInput, today: Date) -> MotsMoment? {
        guard let leave = i.nextLeave else { return nil }
        let first: Date = i.calendar.startOfDay(for: leave.startDay)
        guard let wait = i.calendar.dateComponents([.day], from: today, to: first).day, (1...3).contains(wait),
              let length = i.calendar.dateComponents([.day], from: first, to: i.calendar.startOfDay(for: leave.endDay)).day, length >= 0 else { return nil }
        if let next = i.next, next.start < first { return nil }
        return .leaveAhead(days: length + 1, from: wait == 1 ? "demain" : DonneesText.weekdays[i.calendar.component(.weekday, from: first) - 1])
    }

    private static func runningMoment(_ session: SessionFact, input i: MotsInput) -> MotsMoment {
        if i.isPaused { return .paused }
        let c: DateComponents = i.calendar.dateComponents([.year, .month, .day, .hour], from: i.now)
        if session.activity == .work, c.month == 1, c.day == 1, let year = c.year, (c.hour ?? 0) < 6, i.plannedEnd.map({ $0 > i.now }) ?? true {
            return .newYearShift(year: year, end: i.plannedEnd.map { clock($0, i) })
        }
        let since: String = clock(session.start, i)
        guard session.activity == .work || session.activity == .education else { return .errand(since: since) }
        let elapsed: Int = max(0, Int(i.now.timeIntervalSince(session.start)) / 60)
        if let end = i.plannedEnd {
            if end <= i.now { return .overdue }
            let left: Int = max(1, Int(end.timeIntervalSince(i.now)) / 60)
            if let last = i.lastService, end == last.end { return .lastService(at: clock(end, i), isRunning: true) }
            if elapsed < startedMinutes && left > lastStretchMinutes { return .started }
            return .remaining(minutes: left > soonMinutes ? rounded(left) : left, end: clock(end, i), isPastHalf: elapsed > left)
        }
        return elapsed < startedMinutes ? .started : .running(since: since)
    }

    // MARK: Textes

    static func variants(_ moment: MotsMoment, now: Date, calendar: Calendar) -> [String] {
        // À 21 h, la journée n'est plus « à toi » : la soirée, oui.
        let isEvening: Bool = calendar.component(.hour, from: now) >= 18
        switch moment {
        case .firstDay:
            return ["Bienvenue. On s'y met quand tu veux.", "Deux ou trois réglages et c'est parti.", "Prends ton temps, rien ne presse."]
        case .rough:
            return ["Vas-y à ton rythme aujourd'hui.", "Une chose à la fois, ça suffit.", "Fais au plus simple, ça ira.",
                    "Le minimum, aujourd'hui, c'est déjà bien."]
        case .paused:
            return ["Souffle un coup, je garde le compte.", "Profite de ta pause, rien ne se perd.", "C'est ta pause, prends-la vraiment.",
                    "Un verre d'eau et ça repart."]
        case .started:
            return ["C'est parti, je compte les heures.", "Bon courage pour aujourd'hui.", "Allez, on y va.",
                    "Je note tout, occupe-toi du reste.", "C'est lancé. Que ça passe vite."]
        case .running(let since):
            return ["Je compte, occupe-toi du reste.", "C'est noté depuis \(since).", "Tout est compté, pas de souci.",
                    "Ça tourne. Reviens quand t'as fini.", "Bon courage, je garde l'heure."]
        case .errand(let since):
            return ["Je note, prends ton temps.", "C'est noté depuis \(since).", "Pas de stress, je garde l'heure."]
        case .overdue:
            return ["T'as fini ? Pense à arrêter.", "Toujours là ? Je continue de compter.", "Ça déborde, mais je compte tout."]
        case .remaining(let minutes, let end, let isPastHalf):
            let left: String = hours(minutes)
            if minutes <= lastStretchMinutes {
                return ["Dernière ligne droite, encore \(left).", "Plus que \(left) et c'est fini.", "Ça sent la fin, \(left).",
                        "Encore \(left) et c'est dans la poche."]
            }
            if isPastHalf {
                return ["Le plus gros est fait, encore \(left).", "Plus que \(left), t'as passé la moitié.", "Ça descend, encore \(left).",
                        "Tu vois le bout, fin à \(end).", "T'assures, plus que \(left)."]
            }
            return ["Encore \(left), ça va le faire.", "Il reste \(left), chaque chose en son temps.", "Fin prévue à \(end), tiens bon.",
                    "Encore \(left), courage.", "Une heure après l'autre, fin à \(end)."]
        case .deepNight(let at):
            return ["Il est tard. Rien avant \(at), va dormir.", "Ton lit t'attend, ça reprend à \(at)."]
        case .newYearShift(let year, let end):
            guard let end else { return ["Bonne année \(year) ! Au taf à minuit, respect."] }
            return ["Bonne année \(year) ! Fin à \(end), courage.", "Au taf la nuit du 31, respect. Fin à \(end)."]
        case .missed(let from):
            return ["T'y es ? Lance le compteur.", "Si t'y es, un toucher et c'est parti.", "Dis-moi si t'y es, je compte depuis \(from).",
                    "T'as commencé ? Je rattrape l'heure."]
        case .inClass(let until):
            return ["Fin du cours à \(until), courage.", "Range ton tel, ça finit à \(until).", "Encore un peu, ça sonne à \(until).", "En cours jusqu'à \(until). Prends des notes."]
        case .fete(let text, let hasShift):
            return [hasShift ? "\(text) Et courage pour tout à l'heure." : text]
        case .anniversary(let years, let employer):
            let place: String = employer.flatMap { $0.isEmpty ? nil : "chez \($0)" } ?? "dans ton taf"
            return ["\(DonneesText.plural(years, "an", "ans")) \(place) aujourd'hui, bravo !"]
        case .sick:
            return ["Soigne-toi bien, le reste attendra.", "Repose-toi, c'est tout ce qui compte.", "Prends soin de toi."]
        case .away:
            return ["Prends le temps qu'il te faut.", "Rien ne presse, tout est gardé ici."]
        case .leave(let daysLeft):
            if daysLeft <= 1 && isEvening { return ["Dernière soirée de congé, savoure.", "Encore une soirée rien qu'à toi."] }
            if daysLeft <= 1 { return ["Dernier jour de congé, savoure.", "Encore une journée rien qu'à toi."] }
            return ["Encore \(daysLeft) jours de congé, profite.", "Congé en cours. Le taf attendra.", "\(daysLeft) jours rien que pour toi.",
                    "Pense à autre chose, c'est tes congés."]
        case .leaveAhead(let days, let from):
            if days < 3 { return ["Congé \(from), ça se savoure.", "Rien \(from), c'est congé.", "Congé \(from). Le réveil peut dormir."] }
            return ["Congé dès \(from) : \(days) jours rien qu'à toi.", "Le taf est derrière toi, place aux congés.", "\(days) jours de congé, ça commence \(from).",
                    "Range le badge, c'est les congés."]
        case .soon(let minutes):
            let left: String = hours(minutes)
            return ["C'est dans \(left), t'as tes affaires ?", "Plus que \(left) avant d'y aller.", "Ça approche, encore \(left).",
                    "\(left) devant toi, bon courage.", "Bientôt l'heure, encore \(left)."]
        case .later(let minutes, let at, let activity):
            let left: String = hours(minutes)
            var list: [String] = ["\(left) devant toi avant \(noun(activity)).", "Rien avant \(at), profites-en.",
                                  "T'as encore \(left), fais un truc pour toi.", "T'es large, c'est à \(at).",
                                  "Pas de stress, il te reste \(left)."]
            if calendar.component(.weekday, from: now) == 2 { list[3] = "Nouvelle semaine, et rien avant \(at)." }
            return list
        case .split(let minutes, let at):
            let left: String = hours(minutes)
            var list: [String] = ["\(left) de coupure. Mange un truc, pose-toi.", "Premier service plié. Le suivant à \(at).", "Coupure jusqu'à \(at). Tes pieds disent merci.",
                                  "Mi-temps. Retour sur le terrain à \(at)."]
            if minutes >= 120 { list.append("\(left) avant le service de \(at). Une sieste, ça passe.") }
            return list
        case .earlyTomorrow(let at):
            return ["Ça commence à \(at) demain, bonne nuit.", "Demain \(at), pense au réveil.", "C'est tôt demain, \(at). Repose-toi."]
        case .done(let minutes, let gap):
            return doneVariants(minutes, gap: gap, hour: calendar.component(.hour, from: now))
        case .nightDone:
            return ["Nuit finie. Volets fermés, téléphone loin.", "T'as fait ta nuit, va dormir tranquille.", "Les autres se lèvent, toi tu vas te coucher.",
                    "Bonne nuit, même s'il fait jour."]
        case .debut(let day): return day.lines
        case .comeback(let day): return day.lines
        case .lastService(let at, let isRunning):
            if isRunning { return ["Dernier service. À \(at), c'est plié.", "La dernière ligne droite, jusqu'à \(at).", "Le tout dernier. Fin à \(at), et bravo."] }
            return ["Dernier service du contrat, à \(at).", "Le tout dernier service, à \(at). Savoure.", "Encore un, à \(at), et c'est fini."]
        case .contractOver(let minutes, let isEarly):
            var list: [String] = [isEarly ? "Dernier service fait. Range le badge, bien joué." : "C'est fini, bien joué.", "Un taf de plus au compteur. Souffle un peu."]
            if minutes >= 10 * 60 { list.append("\(ContractHoursText.hours(minutes / 60 * 60)) en tout. Ça se raconte sur un CV.") }
            return list
        case .classesOver(let isLastOfWeek):
            var list: [String] = ["Cours finis. Ton cerveau a droit à une pause.", "Plus de cours aujourd'hui. Pose ton sac.", "Journée de cours pliée, le reste est à toi.",
                                  "C'est sorti. Mange un truc avant les devoirs."]
            if isLastOfWeek { list[0] = "Cours finis, place au week-end." }
            if isEvening { list[3] = "Cours finis. Le sac de demain, et t'es tranquille." }
            return list
        case .holiday:
            return ["C'est férié aujourd'hui, profite.", "Jour férié, rien ne presse.", "Férié et rien de prévu, la belle vie."]
        case .holidayTomorrow(let at):
            if let at = at { return ["Férié demain, mais t'es au planning à \(at).", "Demain, c'est férié et ça commence à \(at). Courage."] }
            return ["Demain, c'est férié, profites-en.", "Férié demain, rien ne presse ce soir.", "Rien demain, c'est férié."]
        case .usual(let at, let day):
            guard let day = day else { return ["D'habitude, tu commences à \(at).", "Un jour comme ça, c'est \(at) en général.", "Rien au planning, mais d'habitude c'est \(at)."] }
            return ["D'habitude, tu bosses \(day) à \(at).", "Rien au planning, mais \(day) c'est \(at) en général.", "Le prochain, d'habitude : \(day) à \(at)."]
        case .tomorrow(let at, let activity):
            return ["Rien \(isEvening ? "ce soir" : "aujourd'hui"), ça reprend demain à \(at).", "\(isEvening ? "Soirée" : "Journée") à toi, la suite demain à \(at).",
                    "Souffle un peu, demain c'est \(at).", "Rien au planning avant \(noun(activity)) de demain."]
        case .free(let days, let until):
            var list: [String] = ["\(days) jours sans rien de prévu.", "Rien au planning avant \(until).", "Ça reprend \(until), d'ici là profite.",
                                  "T'as \(days) jours devant toi.", "Rien ne presse, ça reprend \(until)."]
            if isWeekend(now, calendar: calendar) { list[0] = "Bon week-end, rien avant \(until)." }
            return list
        case .nothing:
            var list: [String] = ["Rien de prévu, la \(isEvening ? "soirée" : "journée") est à toi.", "Rien au planning, souffle un peu.", "Rien au programme, profite.",
                                  "\(isEvening ? "Soirée" : "Journée") tranquille en vue.", "Rien n'est prévu, fais-toi plaisir."]
            if isWeekend(now, calendar: calendar) { list[3] = "Bon week-end, il est rien qu'à toi." }
            return list
        }
    }

    private static func doneVariants(_ minutes: Int, gap: HoursGap?, hour: Int) -> [String] {
        let rest: String = hour >= 17 ? "de ta soirée" : "du reste de ta journée"
        let today: String = hours(minutes)
        var list: [String] = ["\(today) aujourd'hui, bien joué.", "C'est fait. Profite \(rest).", "Journée pliée, repose-toi bien.",
                              "\(today) de plus au compteur.", "Voilà une bonne chose de faite.", "T'as assuré aujourd'hui."]
        // Fini après minuit : on parle de la nuit, pas de la journée qui commence.
        if hour < 5 { list = ["\(today) cette nuit, bien joué.", "C'est fait. Au lit.", "Service plié, dors bien.", "\(today) de plus au compteur.", "Voilà une bonne chose de faite.", "T'as assuré ce soir."] }
        switch gap {
        case .even?: list[4] = "Pile ton contrat cette semaine, joli."
        case .more(let extra)?: list[4] = "Déjà \(hours(extra)) en plus cette semaine."
        case .left(let left)?: list[4] = "Plus que \(hours(left)) pour ta semaine."
        case .less?, nil: break
        }
        return list
    }

    // MARK: Petits calculs

    /// Jours depuis le 1er janvier 2001, dans le calendrier donné.
    static func dayNumber(_ date: Date, calendar: Calendar) -> Int {
        var first: DateComponents = DateComponents()
        first.year = 2001
        first.month = 1
        first.day = 1
        guard let origin = calendar.date(from: first) else { return 0 }
        return abs(calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: date)).day ?? 0)
    }

    /// Décale les moments entre eux : le même jour, deux moments ne prennent pas la même place dans leur liste.
    private static func rank(_ moment: MotsMoment) -> Int {
        switch moment {
        case .started: return 1
        case .remaining: return 2
        case .soon: return 3
        case .done: return 4
        case .free: return 1
        case .nothing: return 2
        default: return 0
        }
    }

    /// Fêtes que tout le monde se souhaite.
    private static func fete(_ now: Date, calendar: Calendar) -> String? {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        switch (c.month ?? 0, c.day ?? 0) {
        case (12, 24): return (c.hour ?? 0) < 16 ? "Bon réveillon ce soir !" : "Bon réveillon !"
        case (12, 25): return "Joyeux Noël !"
        case (12, 31): return c.hour == 23 ? "\((c.year ?? 0) + 1) dans \(60 - (c.minute ?? 0)) min." : "Bonne fin d'année !"
        case (1, 1): return "Bonne année \(c.year ?? 0) !"
        case (2, 14): return "Bonne Saint-Valentin !"
        case (5, 1): return "Bon 1er mai ! Même le taf a sa fête."
        case (7, 14): return (c.hour ?? 0) < 21 ? "Bon 14 juillet ! Feu d'artifice ce soir." : "Bon 14 juillet !"
        case (10, 31): return "Joyeux Halloween !"
        default: break
        }
        guard let year = c.year else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        if today == FeastKind.easter(year, calendar: calendar) { return "Joyeuses Pâques !" }
        if today == FeastKind.mothersDay(year, calendar: calendar) { return "Aujourd'hui, c'est la fête des mères." }
        return today == FeastKind.fathersDay(year, calendar: calendar) ? "Aujourd'hui, c'est la fête des pères." : nil
    }

    /// Années pleines dans le contrat, seulement le jour anniversaire.
    private static func years(_ contract: ContractFact, _ i: MotsInput) -> Int? {
        let start: DateComponents = i.calendar.dateComponents([.year, .month, .day], from: contract.start)
        let today: DateComponents = i.calendar.dateComponents([.year, .month, .day], from: i.now)
        guard start.month == today.month, start.day == today.day else { return nil }
        let years: Int = (today.year ?? 0) - (start.year ?? 0)
        return years >= 1 ? years : nil
    }

    /// Du vendredi 17 h au dimanche 15 h : après, on ne souhaite plus un bon week-end.
    private static func isWeekend(_ now: Date, calendar: Calendar) -> Bool {
        let weekday: Int = calendar.component(.weekday, from: now)
        let hour: Int = calendar.component(.hour, from: now)
        return weekday == 7 || (weekday == 1 && hour < 15) || (weekday == 6 && hour >= 17)
    }

    /// « samedi » dans la semaine qui vient, sinon « le 3 janvier ».
    static func dayWord(_ date: Date, days: Int, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.weekday, .day, .month], from: date)
        if days < 7 { return DonneesText.weekdays[max(0, min(6, (c.weekday ?? 1) - 1))] }
        return "le " + DonneesText.ordinal("\(c.day ?? 0) \(DonneesText.months[max(0, min(11, (c.month ?? 1) - 1))])")
    }

    private static func noun(_ activity: ActivityType) -> String {
        switch activity {
        case .work: return "le taf"
        case .education: return "les cours"
        default: return "la suite"
        }
    }

    /// Une longue attente se dit aux cinq minutes près, sans jamais en promettre plus.
    private static func rounded(_ minutes: Int) -> Int { return minutes / 5 * 5 }

    private static func hours(_ minutes: Int) -> String { return DonneesText.glued(ContractHoursText.hours(minutes)) }

    private static func clock(_ date: Date, _ i: MotsInput) -> String { return Formatting.clock(date, calendar: i.calendar) }
}
