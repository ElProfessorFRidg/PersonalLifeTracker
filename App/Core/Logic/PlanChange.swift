import Foundation

/// « Annule mon taf de samedi », « décale le dentiste à 16h », « je finis à 15h jeudi » : un créneau déjà posé qui change. Pur : rien n'est écrit ici.
struct PlanChange: Equatable {
    /// Le créneau visé. Plusieurs seulement pour une annulation : une journée coupée en deux s'enlève entière.
    let shifts: [ShiftFact]
    /// Nil : on l'enlève.
    let moved: DateInterval?

    // MARK: Lire

    private static let cancels: [String] = [" annule ", " annulee ", " annuler ", " supprime ", " enleve ", " retire ", " bosse pas ", " bosse plus ", " pas bosser ", " plus bosser ", " pas de taf ", " pas de taff ", " pas de boulot ", " suis libere ", " suis liberee ", " y vais pas ", " y vais plus ", " y vas pas ", " travaille pas ", " travaille plus ", " tombe a l eau ", " c est mort ", " est mort ", " plus mon creneau ", " plus mon taf ", " saute ", " me remplace ", " me remplacent ", " prend mon creneau ", " prend mon shift ", " prend mon service ", " suis remplace ", " suis remplacee ", " pas besoin de toi ", " pas besoin de venir ", " as pas a venir "]
    private static let slides: [String] = [" decale ", " decalee ", " deplace ", " deplacee ", " repousse ", " repoussee ", " avance ", " avancee ", " recule ", " reculee ", " passe ", " change "]
    private static let earlier: [String] = [" avance ", " avancee ", " plus tot "]
    /// Une demande, une condition ou un autre sujet : rien à changer.
    private static let excluded: Set<String> = ["si", "peux", "peut", "veux", "veut", "voudrais", "faudrait", "faut", "demande", "demander", "pourrais", "conge", "conges", "vacances", "vacance", "session", "pause", "hier",
                                                "matinee", "rappelle", "heures", "euros", "alarme", "reveil", "rappel"]
    private static let day: String = "(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain|apres demain|\\d{1,2}(?: [a-z]{3,9})?)"

    /// « Annule le concert du 5 mars » : rien à noter, même si le créneau n'est pas trouvé.
    static func isCancel(_ line: String) -> Bool {
        let text: String = " " + DonneesText.words(line).joined(separator: " ") + " "
        return cancels.contains { text.contains($0) } || isTaken(text)
    }

    /// « Karim prend mon samedi », « Léa fait mon mardi soir » : quelqu'un d'autre y va.
    private static func isTaken(_ text: String) -> Bool {
        return !text.hasPrefix(" je ") && !DonneesText.matches(" (?:prend|prends|fait|recupere|reprend) mon (?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche) ", in: text).isEmpty
    }

    static func read(_ line: String, facts: AppFacts, now: Date, calendar: Calendar) -> PlanChange? {
        if line.contains("?") || line.contains("€") || line.contains("=") || line.contains("\n") || line.count > 120 || AskReading.asks(line) { return nil }
        // « 9h15 », « 9:15 » et « 9 h 15 » deviennent « 9h15 » ; le reste perd sa ponctuation.
        let clock: String = ModuleCatalog.normalize(line)
            .replacingOccurrences(of: "(\\d{1,2}) ?(?:heures?|h|:) ?([0-5]\\d)\\b", with: "$1h$2", options: .regularExpression)
            .replacingOccurrences(of: "(\\d{1,2}) ?(?:heures?|h)\\b", with: "$1h", options: .regularExpression)
        let words: [String] = clock.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
        guard words.count >= 2, excluded.isDisjoint(with: words) else { return nil }
        let said: String = " " + words.joined(separator: " ") + " "
        // « Samedi 14h 18h au lieu de 13h 17h » : ce qui suit est l'ancien horaire.
        // « Je vais pas bosser demain, je suis malade » : un arrêt, le créneau reste noté.
        if let sick = LeaveWish.read(line, now: now, calendar: calendar), sick.kind == .sick { return nil }
        // « J'échange samedi contre dimanche », « je fais dimanche à la place de samedi » : mêmes heures, autre jour.
        let known: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now }
        if let move = PlanningDayMove.find(line, known: known.map { DateInterval(start: $0.start, end: $0.end) }, now: now, calendar: calendar), let from = move.from.first, let to = move.to.first,
           let one = known.first(where: { calendar.isDate($0.start, inSameDayAs: from) }), let start = calendar.date(byAdding: .minute, value: to.range.startMinutes, to: to.day) {
            return PlanChange(shifts: [one], moved: DateInterval(start: start, end: start.addingTimeInterval(one.end.timeIntervalSince(one.start))))
        }
        // « Ce week-end je bosse pas » : samedi et dimanche.
        if cancels.contains(where: { said.contains($0) }), !DonneesText.matches(" (?:ce |le |tout le |du |mon )?(?:week end|weekend|we) ", in: said).isEmpty,
           !DonneesText.weekdays.contains(where: { said.contains(" \($0) ") }), DonneesText.matches(" (?:sauf|mais|prochain|deux|tous|chaque|jamais|demain|chez|avec) |\\d", in: said).isEmpty,
           let start = (0..<7).compactMap({ calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }).first(where: { [1, 7].contains(calendar.component(.weekday, from: $0)) }),
           let end = calendar.date(byAdding: .day, value: calendar.component(.weekday, from: start) == 7 ? 2 : 1, to: start) {
            let gone: [ShiftFact] = known.filter { $0.start >= start && $0.start < end }.sorted { $0.start < $1.start }
            if !gone.isEmpty { return PlanChange(shifts: gone, moved: nil) }
        }
        if let off = daysOff(line, said: said, facts: facts, now: now, calendar: calendar) { return off }
        // « Sauf samedi », « mais je bosse mardi » : le jour nommé est justement celui qui reste.
        if cancels.contains(where: { said.contains($0) }), [" sauf ", " mais ", " excepte ", " a part ", " hormis "].contains(where: { said.contains($0) }) { return nil }
        let old: [String]? = DonneesText.matches(" au lieu de (?:de )?(\\d{1,2})h(\\d{2})?(?: (?:a |et )?(\\d{1,2})h(\\d{2})?)? ", in: said).first
        let text: String = old.map { said.replacingOccurrences(of: $0[0], with: " ") } ?? said

        if cancels.contains(where: { text.contains($0) }) || isTaken(text) {
            // « Annule tous les foots » : toute la série.
            if text.contains(" tous les ") || text.contains(" toutes les "), AskContext.nextDay(words, now: now, calendar: calendar) == nil {
                let all: [ShiftFact] = series(words, facts: facts, now: now)
                if !all.isEmpty { return PlanChange(shifts: all, moved: nil) }
            }
            let found: [ShiftFact] = inPart(text, targets(text, facts: facts, now: now, calendar: calendar), calendar: calendar)
            return found.isEmpty ? nil : PlanChange(shifts: found, moved: nil)
        }
        // « J'arrête le foot », « plus de guitare » : ce qui revient s'arrête.
        if text.hasPrefix(" j arrete ") || text.hasPrefix(" j ai arrete ") || text.hasPrefix(" plus de "), words.count <= 6 {
            let all: [ShiftFact] = series(words, facts: facts, now: now)
            if all.count > 1 { return PlanChange(shifts: all, moved: nil) }
        }
        let isSlide: Bool = slides.contains { text.contains($0) }
        var setsStart: Bool = DonneesText.hasStem(words, ["commenc", "debut", "embauch"])
        // « J'arrête à 18h », « je me casse à 18h ».
        let isLeaving: Bool = !DonneesText.matches(" (?:j arrete|je me casse|je sors du taf|je pars du taf|je reste jusqu) (?:a |vers )?\\d", in: text).isEmpty
            || !DonneesText.matches(" on ferme (?:plus (?:tot|tard) |exceptionnellement )?(?:\(day) |ce soir )?(?:plus (?:tot|tard) )?a \\d{1,2}h", in: text).isEmpty
        var setsEnd: Bool = isLeaving || DonneesText.hasStem(words, ["fini", "termin", "debauch"])
        let isNews: Bool = words.contains("finalement") || text.contains(" en fait ") || text.contains(" plutot ") || old != nil
        guard isSlide || setsStart || setsEnd || isNews else { return nil }

        // Le jour d'arrivée s'enlève d'abord : « décale samedi à dimanche » parle du créneau de samedi.
        var rest: String = text
        var newDay: Date? = nil
        if isSlide, let found = DonneesText.matches(" (?:a|au|pour|vers) (?:le )?(\(day)) ", in: text).first, found.count > 1 {
            let name: [String] = found[1].split(separator: " ").map { String($0) }
            newDay = AskContext.nextDay((Int(name[0]) != nil ? ["le"] : []) + name, now: now, calendar: calendar)
            rest = text.replacingOccurrences(of: found[0], with: " ")
        }
        let pool: [ShiftFact] = targets(rest, facts: facts, now: now, calendar: calendar)
        // « Samedi 11h au lieu de 10h » : l'ancienne heure dit laquelle bouge.
        if let old = old, old.count > 3, old[3].isEmpty, !setsStart, !setsEnd, let hour = Int(old[1]) {
            let before: Int = hour * 60 + (Int(old[2]) ?? 0)
            func minutes(_ date: Date) -> Int { return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }
            setsStart = pool.contains { minutes($0.start) == before }
            setsEnd = !setsStart && pool.contains { minutes($0.end) == before }
            if !setsStart && !setsEnd { return nil }
        }
        guard let one = setsEnd && !setsStart ? pool.last : pool.first else { return nil }
        guard let new = interval(one, text: rest, newDay: newDay, isSlide: isSlide, setsStart: setsStart, setsEnd: setsEnd, calendar: calendar) else { return nil }
        if new == DateInterval(start: one.start, end: one.end) || new.end <= now { return nil }
        return PlanChange(shifts: [one], moved: new)
    }

    /// « Je bosse pas la semaine prochaine », « le resto est fermé demain » : lu comme un message du chef, tous les créneaux de ces jours.
    private static func daysOff(_ line: String, said: String, facts: AppFacts, now: Date, calendar: Calendar) -> PlanChange? {
        let but: [String] = DonneesText.matches(" (?:sauf|mais je bosse|mais je travaille|excepte|a part|hormis) (?:le )?(.+) $", in: said).first ?? []
        let days: [String] = DonneesText.weekdays.filter { said.contains(" \($0) ") }
        let isWeek: Bool = said.contains(" semaine prochaine ") && !DonneesText.matches("^ (?:je suis |on est |je serai )?(?:en )?(?:repos|off) | (?:bosse|travaille|taffe) pas |^ pas de (?:taf|boulot|travail) |(?:repos|off) $", in: said).isEmpty
        // « Ma banque est fermée », « j'ai fermé samedi » : pas ton taf, ou pas une fermeture.
        let place: String = "(?:resto|restaurant|magasin|boutique|bar|cafe|boulangerie|taf|taff|boulot|entreprise|boite|on)"
        let isClosed: Bool = !DonneesText.matches(" \(place) (?:est|sera|reste) fermee? | \(place) (?:n )?ouvre pas | fermeture exceptionnelle ", in: said).isEmpty
        // « Je travaille pas demain ni samedi » : les deux jours.
        let isList: Bool = cancels.contains { said.contains($0) } && days.count + (said.contains(" demain ") ? 1 : 0) > 1
        // « Supprime mon planning de la semaine prochaine ».
        let isWipe: Bool = !DonneesText.matches("^ (?:supprime|annule|enleve|efface|vire) (?:tout |tous )?(?:mon |mes |le |les )?(?:planning|taf|taff|boulot|creneaux|shifts|services|horaires) (?:de )?la semaine prochaine $", in: said).isEmpty
        guard isWeek || isClosed || isList || isWipe else { return nil }
        if (isWeek && !but.isEmpty) || isWipe {
            let kept: [String] = (but.last ?? "").split(separator: " ").map { String($0) }.filter { DonneesText.weekdays.contains($0) }
            let week: DateInterval = FactPeriods.week(calendar.date(byAdding: .day, value: 7, to: now) ?? now, calendar: calendar)
            guard isWipe || !kept.isEmpty, days.allSatisfy({ kept.contains($0) }) else { return nil }
            let gone: [ShiftFact] = facts.shifts.filter { (one: ShiftFact) -> Bool in
                one.activity == .work && one.start >= week.start && one.start < week.end && !kept.contains(DonneesText.weekdays[calendar.component(.weekday, from: one.start) - 1])
            }.sorted { $0.start < $1.start }
            return gone.isEmpty ? nil : PlanChange(shifts: gone, moved: nil)
        }
        guard but.isEmpty else { return nil }
        let read: PlanningMessageParser.Result = PlanningMessageParser.read(line, week: now, calendar: calendar, now: now, guessesWeek: true)
        guard read.entries.isEmpty, !read.cancelled.isEmpty else { return nil }
        let off: Set<Date> = Set(read.cancelled.map { calendar.startOfDay(for: $0) })
        let found: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now && off.contains(calendar.startOfDay(for: $0.start)) }.sorted { $0.start < $1.start }
        return found.isEmpty ? nil : PlanChange(shifts: found, moved: nil)
    }

    /// « Je bosse pas samedi matin » : un créneau de l'après-midi n'est pas concerné.
    private static func inPart(_ text: String, _ list: [ShiftFact], calendar: Calendar) -> [ShiftFact] {
        func hour(_ date: Date) -> Int { return calendar.component(.hour, from: date) }
        if text.contains(" matin ") { return list.filter { hour($0.start) < 12 } }
        if text.contains(" apres midi ") || text.contains(" aprem ") { return list.filter { hour($0.start) >= 11 && hour($0.start) < 18 } }
        // « Annule samedi midi » : le service du midi. « À midi » est une heure.
        if !DonneesText.matches("(?<! a| de| vers) midi ", in: text).isEmpty { return list.filter { hour($0.start) < 13 && hour($0.end) >= 12 } }
        if text.contains(" soir ") { return list.filter { hour($0.start) >= 15 || hour($0.end) >= 19 || hour($0.end) < 6 } }
        return list
    }

    private static func series(_ words: [String], facts: AppFacts, now: Date) -> [ShiftFact] {
        let named: ShiftFact? = Appointments.upcoming(facts.shifts, now: now).first { (one: ShiftFact) -> Bool in
            DonneesText.words(one.note).contains { (part: String) -> Bool in part.count >= 3 && (words.contains(part) || words.contains(part + "s")) }
        }
        return named.map { Appointments.series(of: $0, in: facts.shifts, now: now) } ?? []
    }

    /// Le créneau que la phrase nomme : par son nom (« le dentiste »), sinon par son jour. Rien de nommé : rien à changer.
    private static func targets(_ text: String, facts: AppFacts, now: Date, calendar: Calendar) -> [ShiftFact] {
        let words: [String] = text.split(separator: " ").map { String($0) }
        let ahead: [ShiftFact] = facts.shifts.filter { $0.end > now }.sorted { $0.start < $1.start }
        let day: Date? = AskContext.nextDay(words, now: now, calendar: calendar)
        func on(_ list: [ShiftFact]) -> [ShiftFact] { return day.map { (d: Date) in list.filter { calendar.isDate($0.start, inSameDayAs: d) } } ?? list }
        let named: [ShiftFact] = ahead.filter { (s: ShiftFact) -> Bool in
            s.activity == .personal && DonneesText.words(s.note).contains { $0.count >= 3 && words.contains($0) }
        }
        if !named.isEmpty { return Array((on(named).isEmpty ? named : on(named)).prefix(1)) }
        let isStudy: Bool = words.contains("cours") || words.contains("fac")
        let isWork: Bool = DonneesText.hasStem(words, ["taf", "taff", "boulot", "boss", "travail", "shift", "creneau", "service", "job"])
        let list: [ShiftFact] = ahead.filter { $0.activity == (isStudy ? .education : .work) }
        // « Annule maths jeudi » : une matière que le créneau ne nomme pas, on ne touche à rien.
        if !isWork, let subject = words.lazy.compactMap({ (word: String) -> String? in word.count >= 4 || word == "svt" || word == "ses" || word == "eps" ? Homeworks.subject(word, among: QuickWish.usualSubjects) : nil }).first {
            return on(list).filter { (one: ShiftFact) -> Bool in DonneesText.words(one.note).contains { Homeworks.subject($0, among: [subject]) != nil } }
        }
        if let day = day {
            // « Je finis à 8h aujourd'hui », en pleine nuit commencée hier.
            if on(list).isEmpty, calendar.isDate(day, inSameDayAs: now), DonneesText.hasStem(words, ["fini", "termin"]), let running = list.first(where: { $0.start <= now }) { return [running] }
            return on(list)
        }
        // « Je finis à 15h » : celui d'aujourd'hui. « Annule mon prochain taf » : le suivant.
        if text.contains(" prochain ") && (isWork || isStudy) { return Array(list.prefix(1)) }
        let saysMe: Bool = text.contains(" je commence ") || text.contains(" je finis ") || text.contains(" je termine ") || text.contains(" j embauche ") || text.contains(" je debauche ") || text.contains(" j arrete ") || text.contains(" je me casse ")
        // « Je termine à 6h », dit à 3 h : la nuit en cours, commencée hier.
        let stays: Bool = text.contains(" je reste jusqu ")
        if saysMe && !text.contains(" je commence ") && !text.contains(" j embauche ") || stays, let running = list.first(where: { $0.start <= now }) { return [running] }
        return saysMe || stays ? list.filter { calendar.isDate($0.start, inSameDayAs: now) } : []
    }

    private static func interval(_ one: ShiftFact, text: String, newDay: Date?, isSlide: Bool, setsStart: Bool, setsEnd: Bool, calendar: Calendar) -> DateInterval? {
        let length: TimeInterval = one.end.timeIntervalSince(one.start)
        func at(_ minutes: Int, _ day: Date) -> Date? { return calendar.date(bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: day) }
        func checked(_ start: Date, _ end: Date) -> DateInterval? {
            let hours: Double = end.timeIntervalSince(start) / 3600
            return hours >= 0.25 && hours <= 16 ? DateInterval(start: start, end: end) : nil
        }
        // « D'une heure », « de 30 min », « 1h plus tôt ».
        if let minutes = offset(text) {
            let isEarlier: Bool = earlier.contains { text.contains($0) }
            let step: TimeInterval = Double(isEarlier ? -minutes : minutes) * 60
            if setsStart != setsEnd { return checked(setsStart ? one.start.addingTimeInterval(step) : one.start, setsEnd ? one.end.addingTimeInterval(step) : one.end) }
            return checked(one.start.addingTimeInterval(step), one.end.addingTimeInterval(step))
        }
        let times: [Int] = DonneesText.matches(" (\\d{1,2})h(\\d{2})?(?= )", in: text).compactMap { (m: [String]) -> Int? in
            guard m.count > 2, let hour = Int(m[1]), hour < 24 else { return nil }
            return hour * 60 + (Int(m[2]) ?? 0)
        } + (text.contains(" midi ") ? [12 * 60] : []) + (text.contains(" minuit ") ? [0] : [])
        let target: Date = newDay ?? one.start
        if times.count == 2, let start = at(times[0], target), let sameDay = at(times[1], target) {
            return checked(start, sameDay > start ? sameDay : calendar.date(byAdding: .day, value: 1, to: sameDay) ?? sameDay)
        }
        if times.isEmpty {
            guard let day = newDay else { return nil }
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: one.start)
            return at((c.hour ?? 0) * 60 + (c.minute ?? 0), day).flatMap { checked($0, $0.addingTimeInterval(length)) }
        }
        guard times.count == 1, let time = at(times[0], target) else { return nil }
        if setsStart && !setsEnd { return checked(time, one.end) }
        if setsEnd && !setsStart { return checked(one.start, time > one.start ? time : calendar.date(byAdding: .day, value: 1, to: time) ?? time) }
        return checked(time, time.addingTimeInterval(length))
    }

    private static func offset(_ text: String) -> Int? {
        let isSide: Bool = text.contains(" plus tot ") || text.contains(" plus tard ")
        let isShifted: Bool = isSide || slides.contains { text.contains($0) }
        guard isShifted else { return nil }
        let lead: String = isSide ? " (?:de |d )?" : " (?:de |d )"
        if !DonneesText.matches("\(lead)(?:une )?demi heure ", in: text).isEmpty { return 30 }
        if !DonneesText.matches("\(lead)(?:un )?quart d heure ", in: text).isEmpty { return 15 }
        if !DonneesText.matches("\(lead)une heure ", in: text).isEmpty { return 60 }
        if let m = DonneesText.matches("\(lead)(\\d{1,3}) ?(?:min|mn|minutes?) ", in: text).first, let minutes = Int(m[1]) { return minutes }
        // « 1h plus tard » est une durée, « à 15h plus tôt » reste une heure.
        if let m = DonneesText.matches("(?<! a)\(lead)(\\d{1,2})h(\\d{2})? \(isSide ? "plus (?:tot|tard) " : "")", in: text).first, let hours = Int(m[1]), hours <= 6 { return hours * 60 + (Int(m[2]) ?? 0) }
        return nil
    }

    // MARK: Dire

    private var one: ShiftFact { return shifts[0] }

    /// « Taf », « Cours », « Dentiste ».
    var name: String { return DonneesText.capitalized(AskContext.name(one)) }

    func symbol() -> String {
        if moved == nil { return "calendar.badge.minus" }
        return one.activity == .personal ? PersonalMoment.symbol(one.note) : "calendar.badge.clock"
    }

    private func hours(_ start: Date, _ end: Date, calendar: Calendar) -> String { return Appointments.hours(start, end, calendar: calendar) }

    func title(calendar: Calendar) -> String {
        if let last = shifts.last, !calendar.isDate(last.start, inSameDayAs: one.start) { return "\(name), \(shifts.count) fois, jusqu'au \(DonneesText.day(last.start, calendar: calendar))" }
        let start: Date = moved?.start ?? one.start
        let times: String = moved.map { hours($0.start, $0.end, calendar: calendar) } ?? shifts.map { hours($0.start, $0.end, calendar: calendar) }.joined(separator: ", ")
        return "\(name), \(DonneesText.day(start, calendar: calendar)), \(times)"
    }

    func detail(calendar: Calendar) -> String {
        guard let new = moved else { return "Enlever du planning" }
        let before: String = hours(one.start, one.end, calendar: calendar)
        return calendar.isDate(new.start, inSameDayAs: one.start) ? "Au lieu de \(before)" : "Au lieu de \(DonneesText.day(one.start, calendar: calendar)), \(before)"
    }

    /// Relu par Siri avant d'écrire.
    func question(calendar: Calendar) -> String {
        return moved == nil ? "J'enlève : \(title(calendar: calendar)) ?" : "\(title(calendar: calendar)), \(detail(calendar: calendar).lowercased()). Je change ?"
    }
}
