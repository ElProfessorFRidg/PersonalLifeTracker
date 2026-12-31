import Foundation

/// Tes jours : deux libres d'affilée, la grasse mat, l'ouverture ou la fermeture, les jours bossés. Pur.
struct AskDays {
    let words: [String]
    let folded: String
    let facts: AppFacts
    var classes: [ClassSlot] = []
    /// Les prochaines vacances scolaires, calculées par l'écran.
    var school: SchoolBreak? = nil
    /// Faux tant que les devoirs ne sont pas suivis dans l'app.
    var knowsHomework: Bool = true
    let now: Date
    let calendar: Calendar

    private static let basis: String = "D'après ton planning dans l'app."

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "") -> AskAnswer { return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID) }
    private func day(_ date: Date) -> String { return DonneesText.day(date, calendar: calendar) }
    private var today: Date { return calendar.startOfDay(for: now) }
    private func plus(_ days: Int, _ date: Date) -> Date { return calendar.date(byAdding: .day, value: days, to: date) ?? date }

    func answer() -> AskAnswer? {
        for one in [freeRun, lazyMorning, morningsOrEvenings, workedWeekdays, openingOrClosing, workedDays, breaksTaken, holesThatDay, daysOffThisMonth, freeWeekday, bothSameDay, weekendsBeforeBreak, lastShiftBeforeBreak, freeWeekends, schoolBreak, exam, studyTime] {
            if let found = one() { return found }
        }
        return nil
    }

    /// Ce qui prend du temps ce jour-là, cours compris.
    private func busy(_ date: Date, in given: AppFacts? = nil) -> [(start: Date, end: Date, isClass: Bool)] {
        let end: Date = plus(1, date)
        let shifts: [(start: Date, end: Date, isClass: Bool)] = (given ?? facts).shifts.filter { $0.activity != .personal && $0.start < end && $0.end > date }.map { (start: $0.start, end: $0.end, isClass: $0.activity == .education) }
        let lessons: [(start: Date, end: Date, isClass: Bool)] = classes.filter { $0.start < end && $0.end > date }.map { (start: $0.start, end: $0.end, isClass: true) }
        return (shifts + lessons).sorted { $0.start < $1.start }
    }

    // MARK: Réviser

    /// « Je peux réviser quand ? » : le premier vrai trou, taf, cours et rendez-vous retirés.
    private func studyTime() -> AskAnswer? {
        guard has("revis", "bosser mes cours") || says("mes devoirs", "etudier"), words.contains("quand") || says("quel moment", "a quelle heure", "un creneau", "un trou", "du temps", "le temps"), !has("prochain", "rendre") else { return nil }
        let work: [ShiftFact] = facts.shifts + LivedShifts.likely(facts, from: now, days: StudySlotConfig().horizonDays, now: now, calendar: calendar)
        let taken: [StudyBusy] = work.map { StudyBusy(start: $0.start, end: $0.end) } + classes.map { StudyBusy(start: $0.start, end: $0.end) }
        let slots: [StudySlot] = StudySlotsRules.slots(now: now, busy: taken, exams: [], config: StudySlotConfig(), calendar: calendar)
        // « Demain » ou « samedi » : ce jour-là, pas le premier trou venu.
        let asked: Date? = AskContext.nextDay(words, now: now, calendar: calendar)
        if let asked = asked, !slots.isEmpty, !slots.contains(where: { calendar.isDate($0.start, inSameDayAs: asked) }) { return reply("Aucun trou assez long \(day(asked)).", AskDays.basis, "study_slots") }
        guard let slot = slots.first(where: { (one: StudySlot) -> Bool in asked.map { calendar.isDate(one.start, inSameDayAs: $0) } ?? true }) else { return reply("Aucun trou assez long cette semaine.", AskDays.basis, "study_slots") }
        return reply("\(DonneesText.capitalized(StudySlotsRules.dayLabel(slot.start, now: now, calendar: calendar))), de \(Formatting.clock(slot.start, calendar: calendar)) à \(Formatting.clock(slot.end, calendar: calendar)).", AskDays.basis, "study_slots")
    }

    // MARK: Les libres

    /// « Mon prochain samedi libre », « combien de samedis libres ce mois ? » : ceux dont le planning est connu.
    private func freeWeekday() -> AskAnswer? {
        guard has("libre", "repos", "off"), let index = DonneesText.weekdays.firstIndex(where: { words.contains($0) || words.contains($0 + "s") }) else { return nil }
        let name: String = DonneesText.weekdays[index]
        let counts: Bool = words.contains("combien")
        guard counts || says("prochain \(name)", "un \(name) libre", "un \(name) de libre", "un \(name) off", "un \(name) de repos") || words.contains("quand") else { return nil }
        guard let known = facts.shifts.filter({ $0.activity != .personal && $0.start > now }).map({ calendar.startOfDay(for: $0.start) }).max() else { return reply("Rien de prévu, donc tout est libre pour l'instant.", AskDays.basis, "rest_alert") }
        let end: Date = counts ? FactPeriods.month(now, calendar: calendar).end : plus(1, known)
        var free: [Date] = []
        var cursor: Date = today
        while cursor < end {
            if calendar.component(.weekday, from: cursor) == index + 1, busy(cursor).isEmpty { free.append(cursor) }
            cursor = plus(1, cursor)
        }
        if counts {
            let list: String = DonneesText.joined(free.map { (one: Date) -> String in
                let number: Int = calendar.component(.day, from: one)
                return number == 1 ? "1er" : "\(number)"
            })
            return reply(free.isEmpty ? "Plus aucun \(name) libre ce mois-ci." : "\(DonneesText.plural(free.count, "\(name) libre", "\(name)s libres")) d'ici la fin du mois.", free.isEmpty ? AskDays.basis : "Le \(list)." + (free.contains { $0 > known } ? " Planning connu jusqu'au \(day(known))." : ""), "rest_alert")
        }
        guard let first = free.first else { return reply("Aucun \(name) libre dans ton planning.", "Connu jusqu'au \(day(known)).", "rest_alert") }
        return reply("\(DonneesText.capitalized(day(first))).", AskDays.basis, "rest_alert")
    }

    /// « J'ai cours et taf le même jour ? »
    private func bothSameDay() -> AskAnswer? {
        guard says("meme jour", "meme journee", "memes jours", "j ai cours et taf", "j ai taf et cours", "cours et boulot"), has("cours", "lycee", "fac"), has("taf", "boss", "travail", "boulot") else { return nil }
        let days: [Date] = (0..<28).map { plus($0, today) }.filter { (one: Date) -> Bool in
            let all: [(start: Date, end: Date, isClass: Bool)] = busy(one)
            return all.contains { $0.isClass } && all.contains { !$0.isClass }
        }
        guard let first = days.first else { return reply("Non, pas dans les quatre semaines qui viennent.", AskDays.basis, "class_work_tradeoff") }
        return reply(days.count == 1 ? "Un seul jour : \(day(first))." : "\(days.count) jours sur quatre semaines. Le premier : \(day(first)).", AskDays.basis, "class_work_tradeoff")
    }

    private static let numbers: [String: Int] = ["deux": 2, "2": 2, "trois": 3, "3": 3, "quatre": 4, "4": 4, "cinq": 5, "5": 5]

    /// « Quand est-ce que j'ai deux jours de repos d'affilée ? »
    private func freeRun() -> AskAnswer? {
        guard has("affile") || says("de suite", "a la suite", "consecutifs"), has("repos", "libre", "off") else { return nil }
        let wanted: Int = words.compactMap { AskDays.numbers[$0] }.first ?? 2
        // Au-delà du dernier créneau connu, un jour vide peut juste être un planning pas encore arrivé.
        guard let ahead = LivedShifts.ahead(facts, now: now, calendar: calendar) else { return reply("Rien de prévu, donc tout est libre pour l'instant.", AskDays.basis, "rest_alert") }
        let last: Date = calendar.startOfDay(for: ahead.last)
        let basis: String = ahead.isUsual ? "D'après ton planning et tes jours d'habitude." : AskDays.basis
        var start: Date? = nil
        var cursor: Date = plus(1, today)
        while cursor <= last {
            if busy(cursor, in: ahead.facts).isEmpty {
                let first: Date = start ?? cursor
                start = first
                if (calendar.dateComponents([.day], from: first, to: cursor).day ?? 0) + 1 >= wanted {
                    var end: Date = cursor
                    while plus(1, end) <= last, busy(plus(1, end), in: ahead.facts).isEmpty { end = plus(1, end) }
                    let count: Int = (calendar.dateComponents([.day], from: first, to: end).day ?? 0) + 1
                    return reply("Du \(day(first)) au \(day(end)), \(count) jours libres.", basis, "rest_alert")
                }
            } else { start = nil }
            cursor = plus(1, cursor)
        }
        return reply("Pas \(wanted) jours libres d'affilée d'ici \(day(last)).", basis, "rest_alert")
    }

    /// « Je peux faire la grasse mat demain ? » : la première heure du jour répond.
    private func lazyMorning() -> AskAnswer? {
        guard says("grasse mat", "grasse matinee", "dormir tard", "me lever tard", "dormir demain matin", "faire dodo tard") else { return nil }
        let asked: Date? = AskContext.nextDay(words, now: now, calendar: calendar)
        if asked == nil, words.contains("quand") || has("prochain") {
            guard let next = (1...14).map({ plus($0, today) }).first(where: { isLazy($0) }) else { return reply("Pas avant deux semaines.", AskDays.basis) }
            return reply("\(DonneesText.capitalized(day(next))).", morning(next), "wake_alarm")
        }
        let date: Date = asked ?? plus(1, today)
        guard let first = busy(date).first else { return reply("Oui, rien de prévu \(day(date)).", AskDays.basis, "wake_alarm") }
        let what: String = "\(first.isClass ? "Cours" : "Taf") à \(Formatting.clock(first.start, calendar: calendar))."
        return reply(isLazy(date) ? "Oui. \(what)" : "Non. \(what)", AskDays.basis, "wake_alarm")
    }

    /// Avant 11 h, faut se lever.
    private func isLazy(_ date: Date) -> Bool { return busy(date).first.map { $0.start >= date && calendar.component(.hour, from: $0.start) >= 11 } ?? true }
    private func morning(_ date: Date) -> String {
        return busy(date).first.map { "Première chose à \(Formatting.clock($0.start, calendar: calendar))." } ?? "Rien de prévu ce jour-là."
    }

    // MARK: Le taf

    /// « Combien de matins ce mois ? », « combien de soirs cette semaine ? » : tes créneaux du matin, ou ceux qui finissent tard.
    private func morningsOrEvenings() -> AskAnswer? {
        let isMorning: Bool = words.contains("matins") || words.contains("matinees")
        let isEvening: Bool = words.contains("soirs") || words.contains("soirees")
        guard words.contains("combien"), isMorning != isEvening, !has("libre", "repos", "gagn", "paye") else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        let days: Set<Date> = Set(facts.shifts.filter { (one: ShiftFact) -> Bool in
            guard one.activity == .work, one.start >= period.interval.start, one.start < period.interval.end else { return false }
            let ends: Bool = calendar.component(.hour, from: one.end) >= 20 || !calendar.isDate(one.start, inSameDayAs: one.end)
            return isMorning ? calendar.component(.hour, from: one.start) < 12 : ends
        }.map { calendar.startOfDay(for: $0.start) })
        let word: String = isMorning ? "matin" : "soir"
        return reply(days.isEmpty ? "Aucun \(word) au taf \(period.label)." : "\(DonneesText.plural(days.count, "\(word) au taf", "\(word)s au taf")) \(period.label).", isMorning ? "Créneaux qui commencent avant midi." : "Créneaux qui finissent à 20 h ou après.")
    }

    /// « Mes dimanches travaillés », « mes samedis bossés ».
    private func workedWeekdays() -> AskAnswer? {
        guard words.contains("mes"), has("travaille", "bosse"), !words.contains("combien"), let index = DonneesText.weekdays.firstIndex(where: { words.contains($0 + "s") }) else { return nil }
        let name: String = DonneesText.weekdays[index]
        let period: AskPeriod = AskRules.period(words.filter { $0 != name + "s" }, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.year(now, calendar: calendar), label: "cette année")
        let days: Set<Date> = Set(facts.sessions.filter { $0.activity == .work && $0.start >= period.interval.start && $0.start < period.interval.end && calendar.component(.weekday, from: $0.start) == index + 1 }.map { calendar.startOfDay(for: $0.start) })
        return reply(days.isEmpty ? "Aucun \(name) travaillé \(period.label)." : "\(DonneesText.plural(days.count, "\(name) travaillé", "\(name)s travaillés")) \(period.label).", days.max().map { "Le dernier : \(day($0))." }, "recaps")
    }

    /// « C'est quand ma prochaine fermeture ? », « je fais l'ouverture demain ? » : tes heures les plus tôt et les plus tard.
    private func openingOrClosing() -> AskAnswer? {
        let isOpening: Bool = words.contains("ouverture") || words.contains("ouvertures") || says("j ouvre", "je fais l ouverture", "j ai ouvert combien", "combien de fois j ai ouvert", "fois ou j ai ouvert")
        let isClosing: Bool = words.contains("fermeture") || words.contains("fermetures") || says("je ferme", "je fais la fermeture", "j ai ferme combien", "combien de fois j ai ferme", "fois ou j ai ferme")
        guard isOpening != isClosing, !has("magasin", "boutique", "horaire", "paye", "major") else { return nil }
        let from: Date = plus(-60, today)
        let shifts: [ShiftFact] = LivedShifts.habits(facts, now: now, calendar: calendar).filter { $0.activity == .work && $0.start >= from }
        func start(_ s: ShiftFact) -> Int { return calendar.component(.hour, from: s.start) * 60 + calendar.component(.minute, from: s.start) }
        func end(_ s: ShiftFact) -> Int { return start(s) + Int(s.end.timeIntervalSince(s.start) / 60) }
        guard let edge = isOpening ? shifts.map({ start($0) }).min() : shifts.map({ end($0) }).max() else { return reply("Ajoute ton planning, et je te dis.", nil) }
        func fits(_ s: ShiftFact) -> Bool { return isOpening ? start(s) <= edge + 30 : end(s) >= edge - 30 }
        let word: String = isOpening ? "ouverture" : "fermeture"
        // « Combien de fermetures ce mois-ci ? »
        if words.contains("combien") {
            let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
            let count: Int = LivedShifts.real(facts, calendar: calendar).filter { $0.start >= period.interval.start && $0.start < period.interval.end && fits($0) }.count
            return reply(count == 0 ? "Aucune \(word) \(period.label)." : "\(DonneesText.plural(count, word, word + "s")) \(period.label).", AskDays.basis)
        }
        if let date = AskContext.nextDay(words, now: now, calendar: calendar) {
            let list: [ShiftFact] = shifts.filter { calendar.isDate($0.start, inSameDayAs: date) }
            guard let one = list.first(where: { fits($0) }) ?? list.first else { return reply("Rien de prévu en taf \(day(date))\(AskRules.farYear(date, now: now, calendar: calendar)).", AskDays.basis) }
            return reply("\(fits(one) ? "Oui" : "Non"), \(day(date)) c'est \(AskRules.span(one, calendar: calendar)).", AskDays.basis)
        }
        guard words.contains("quand") || has("prochain") else { return nil }
        guard let next = shifts.filter({ $0.start > now && fits($0) }).min(by: { $0.start < $1.start }) else { return reply("Aucune \(word) prévue.", AskDays.basis) }
        return reply("\(DonneesText.capitalized(day(next.start))), \(AskRules.span(next, calendar: calendar)).", isOpening ? "Ton début le plus tôt." : "Ta fin la plus tardive.")
    }

    /// « J'ai bossé quels jours la semaine dernière ? » : leurs noms, pas le total.
    private func workedDays() -> AskAnswer? {
        guard says("quels jours", "quel jours", "quelles journees", "ai bosse quand", "ai travaille quand", "quand est ce que j ai bosse"), has("boss", "travail", "taf"), !says("le plus") else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")
        let done: [Date] = facts.sessions.filter { $0.activity == .work && $0.start >= period.interval.start && $0.start < period.interval.end }.map { calendar.startOfDay(for: $0.start) }
        let planned: [Date] = facts.shifts.filter { $0.activity == .work && $0.start > now && $0.start < period.interval.end && $0.start >= period.interval.start }.map { calendar.startOfDay(for: $0.start) }
        let days: [Date] = Array(Set(done + planned)).sorted()
        if days.isEmpty { return reply("Aucun jour de taf \(period.label).", nil, "day_replay") }
        let isWeek: Bool = period.interval.duration < 8 * 86_400
        if !isWeek && days.count > 10 { return reply("\(days.count) jours \(period.label).", nil, "day_replay") }
        let names: [String] = days.map { isWeek ? DonneesText.weekdays[calendar.component(.weekday, from: $0) - 1] : day($0) }
        return reply("\(DonneesText.capitalized(names.joined(separator: ", "))).", planned.isEmpty ? "D'après tes heures notées." : "Tes heures notées, puis ton planning.", "day_replay")
    }

    private func breaksTaken() -> AskAnswer? {
        let asksWhen: Bool = says("quelle heure") || words.contains("quand")
        guard words.contains("pause") || words.contains("pauses"), words.contains("combien") || asksWhen, words.contains("ai") || has("pris", "prise"), !has("droit", "paye", "major") else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        let found: [BreakInterval] = facts.sessions.filter { $0.activity == .work && $0.start >= period.interval.start && $0.start < period.interval.end }.flatMap { $0.unpaid }
        if found.isEmpty { return reply("Aucune pause notée \(period.label).", nil, "breaks") }
        if asksWhen, let last = found.max(by: { $0.start < $1.start }) {
            let hours: String = last.end.map { "de \(Formatting.clock(last.start, calendar: calendar)) à \(Formatting.clock($0, calendar: calendar))" } ?? "depuis \(Formatting.clock(last.start, calendar: calendar))"
            return reply("\(DonneesText.capitalized(DonneesText.nearDay(last.start, now: now, calendar: calendar))), \(hours).", nil, "breaks")
        }
        let minutes: Int = Int(found.reduce(0) { $0 + ($1.end ?? now).timeIntervalSince($1.start) } / 60)
        return reply("\(DonneesText.plural(found.count, "pause", "pauses")) \(period.label), \(Formatting.duration(minutes: minutes)) en tout.", "Les pauses non payées.", "breaks")
    }

    // MARK: L'école

    private func exam() -> AskAnswer? {
        guard !knowsHomework, has("controle", "interro", "devoir", "partiel") || words.contains("ds") || words.contains("dm"), words.contains("quand") || has("prochain") || has("devoir") && words.contains("quoi") || words.contains("combien") && !has("note", "coef", "moyenne", "gagn", "jour", "devoir") else { return nil }
        if !words.contains("quand"), !has("prochain"), !words.contains("combien") { return reply("Écris « maths ex 12 pour lundi », et je les garde.", nil, "homework") }
        return reply("Écris-le ici, « contrôle de maths le 25 », et je te le rappelle.", nil, "homework")
    }

    /// « J'ai un trou demain ? » : entre le premier et le dernier créneau du jour, taf et cours.
    private func holesThatDay() -> AskAnswer? {
        guard says("un trou", "des trous", "de trou", "mes trous"), !words.contains("combien"), let date = AskContext.nextDay(words, now: now, calendar: calendar) else { return nil }
        let list: [(start: Date, end: Date, isClass: Bool)] = busy(date)
        guard let first = list.first else { return reply("Rien de prévu \(day(date)).", AskDays.basis) }
        var end: Date = first.end
        var holes: [String] = []
        for one in list.dropFirst() {
            let minutes: Int = Int((one.start.timeIntervalSince(end) / 60).rounded())
            if minutes >= 20 { holes.append("de \(Formatting.clock(end, calendar: calendar)) à \(Formatting.clock(one.start, calendar: calendar)), \(Formatting.duration(minutes: minutes))") }
            end = max(end, one.end)
        }
        let name: String = day(date)
        return holes.isEmpty ? reply("Aucun trou \(name).", AskDays.basis) : reply("\(DonneesText.capitalized(name)) : \(holes.joined(separator: ", puis ")).", AskDays.basis, "study_slots")
    }

    /// « J'ai combien de jours off en janvier ? » : compté jusqu'au dernier jour connu du planning.
    private func daysOffThisMonth() -> AskAnswer? {
        guard says("jours off", "jours libres", "jours de repos"), !has("prochain", "affile", "change", "echang") || says("mois prochain"), words.contains("combien"),
              let period = AskRules.period(words, now: now, calendar: calendar), period.interval.duration > 8 * 86_400, period.interval.duration < 32 * 86_400 else { return nil }
        let known: Date = max(plus(1, today), facts.shifts.filter { $0.activity != .personal }.map { plus(1, calendar.startOfDay(for: $0.start)) }.max() ?? today)
        let end: Date = min(period.interval.end, known)
        guard end > period.interval.start else { return reply("Ton planning va pas jusque-là.", AskDays.basis) }
        let worked: Set<Date> = Set(facts.sessions.filter { $0.activity != .personal }.map { calendar.startOfDay(for: $0.start) })
        // Avant ta première heure notée, un jour vide ne dit rien.
        let first: Date = max(calendar.startOfDay(for: period.interval.start), worked.min() ?? today)
        guard first < end else { return reply("Rien de noté \(period.label).") }
        var free: Int = 0
        var date: Date = first
        while date < end {
            if !worked.contains(date) && busy(date).isEmpty { free += 1 }
            date = plus(1, date)
        }
        let text: String = "\(DonneesText.plural(free, "jour libre", "jours libres")) \(period.label)"
        return reply(end < period.interval.end ? "\(text), jusqu'au \(day(plus(-1, end)))." : "\(text).", "D'après tes heures et ton planning.", "rest_alert")
    }

    /// « Combien de week-ends avant les vacances ? »
    private func weekendsBeforeBreak() -> AskAnswer? {
        guard words.contains("combien"), words.contains("avant"), has("vacance"), says("week end", "week ends", "weekend", "weekends") else { return nil }
        guard let school = school, let start = SchoolCalendarRules.parseDay(school.startDay, calendar: calendar), start > today else { return reply("Les dates de ta zone sont dans le calendrier scolaire.", nil, "school_calendar") }
        // Celui où elles commencent est déjà en vacances.
        let count: Int = stride(from: 0, to: calendar.dateComponents([.day], from: today, to: start).day ?? 0, by: 1).filter { calendar.component(.weekday, from: plus($0, today)) == 7 }.count
        return reply(count == 0 ? "Aucun : c'est \(day(start))." : "\(DonneesText.plural(count, "week-end", "week-ends")).", "\(school.name), le \(day(start)).", "school_calendar")
    }

    /// « Mon dernier jour de taf avant les vacances ? »
    private func lastShiftBeforeBreak() -> AskAnswer? {
        guard words.contains("avant"), has("vacance"), words.contains("dernier"), says("dernier jour", "dernier shift", "dernier service", "dernier creneau") else { return nil }
        guard let school = school, let start = SchoolCalendarRules.parseDay(school.startDay, calendar: calendar), start > today else { return reply("Les dates de ta zone sont dans le calendrier scolaire.", nil, "school_calendar") }
        guard let last = facts.shifts.filter({ $0.activity == .work && $0.end > now && $0.start < start }).max(by: { $0.start < $1.start }) else { return reply("Rien de prévu en taf d'ici là.", "\(school.name), le \(day(start)).", "school_calendar") }
        return reply("\(DonneesText.capitalized(day(last.start))), jusqu'à \(Formatting.clock(last.end, calendar: calendar)).", "\(school.name), le \(day(start)).", "school_calendar")
    }

    /// « J'ai combien de week-ends libres ce mois-ci ? » : samedi et dimanche sans taf ni cours.
    private func freeWeekends() -> AskAnswer? {
        guard words.contains("combien"), says("week ends", "weekends", "week end", "weekend"), has("libre", "off") || says("de repos"), !words.contains("avant") else { return nil }
        let rest: [String] = words.filter { !["week", "end", "ends", "weekend", "weekends"].contains($0) }
        let period: AskPeriod = AskRules.period(rest, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        let worked: Set<Date> = Set(facts.sessions.filter { $0.activity != .personal }.map { calendar.startOfDay(for: $0.start) })
        var all: Int = 0
        var free: Int = 0
        var date: Date = calendar.startOfDay(for: period.interval.start)
        while date < period.interval.end {
            if calendar.component(.weekday, from: date) == 7 {
                all += 1
                if [date, plus(1, date)].allSatisfy({ !worked.contains($0) && busy($0).isEmpty }) { free += 1 }
            }
            date = plus(1, date)
        }
        if all == 0 { return nil }
        return reply("\(free == 0 ? "Aucun" : "\(free)") sur \(all) \(period.label).", "D'après tes heures et ton planning.", "weekend_preview")
    }

    /// « C'est quand les vacances ? » : celles que t'as notées d'abord, sinon les scolaires.
    private func schoolBreak() -> AskAnswer? {
        // « C'est quand la rentrée ? » : le lendemain du dernier jour sans cours.
        if words.contains("rentree"), words.contains("quand") || words.contains("date") || words.contains("avant") || words.count <= 3 {
            guard let school = school, let end = SchoolCalendarRules.parseDay(school.endDay, calendar: calendar), let back = calendar.date(byAdding: .day, value: 1, to: end) else {
                return reply("Les dates de ta zone sont dans le calendrier scolaire.", nil, "school_calendar")
            }
            let wait: Int = calendar.dateComponents([.day], from: today, to: back).day ?? 0
            if words.contains("combien"), wait > 0 { return reply("\(DonneesText.plural(wait, "jour", "jours")). C'est \(day(back)).", "Après : \(school.name.prefix(1).lowercased() + school.name.dropFirst()).", "school_calendar") }
            return reply("\(DonneesText.capitalized(day(back))).", "Après : \(school.name.prefix(1).lowercased() + school.name.dropFirst()).", "school_calendar")
        }
        guard has("vacance"), words.contains("quand") || has("prochain"), !has("pose", "poser", "boss", "travail", "taf"), !says("mes conges") else { return nil }
        guard let school = school else {
            let isStudent: Bool = !classes.isEmpty || facts.sessions.contains { $0.activity == .education } || facts.shifts.contains { $0.activity == .education }
            // Celles de février ou de Pâques sont les scolaires, même sans cours notés.
            let isNamed: Bool = has("scolaire") || !Set(["fevrier", "hiver", "printemps", "paques", "toussaint"]).isDisjoint(with: words)
            return (isStudent || isNamed) && !facts.leaves.contains { $0.endDay >= today } ? reply("Les dates de ta zone sont dans le calendrier scolaire.", nil, "school_calendar") : nil
        }
        if facts.leaves.contains(where: { $0.isVacation && $0.endDay >= today }) && !has("scolaire") { return nil }
        guard let start = SchoolCalendarRules.parseDay(school.startDay, calendar: calendar), let end = SchoolCalendarRules.parseDay(school.endDay, calendar: calendar) else { return nil }
        if start <= today { return reply("T'es dedans, jusqu'au \(day(end)).", school.name, "school_calendar") }
        let left: Int = calendar.dateComponents([.day], from: today, to: start).day ?? 0
        return reply("\(DonneesText.capitalized(day(start))), \(left == 1 ? "demain" : "dans \(left) jours").", "\(school.name), jusqu'au \(day(end)).", "school_calendar")
    }
}
