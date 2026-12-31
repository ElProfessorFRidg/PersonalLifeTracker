import Foundation

/// Une phrase qui annonce sans donner les heures : « je suis du matin lundi », « ils ont changé mon samedi », « je suis en 3x8 ». La réponse dit quoi écrire. Pur.
struct AskStated {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let isQuestion: Bool
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "") -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID)
    }

    private var named: String? { return words.first { DonneesText.weekdays.contains($0) || $0 == "demain" } }
    private func isPlanned(_ day: String) -> Bool { return planned(day) != nil }
    private func planned(_ day: String) -> ShiftFact? {
        guard let date = AskContext.nextDay([day], now: now, calendar: calendar) else { return nil }
        return facts.shifts.first { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: date) }
    }

    func answer() -> AskAnswer? {
        for one in [rotation, resumed, onShift, part, needed, uncounted, habit, changed, swap, amendment] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Je suis en 2x8 », « une semaine sur deux je bosse le samedi ».
    private func rotation() -> AskAnswer? {
        let isShiftWork: Bool = !Set(words).isDisjoint(with: ["2x8", "3x8", "4x8", "5x8", "2x12"])
        let isEveryOther: Bool = !isQuestion && says("semaine sur deux", "samedi sur deux", "dimanche sur deux", "week end sur deux", "weekend sur deux") && has("boss", "travail", "taff")
        guard isShiftWork || isEveryOther, !words.contains("combien"), !has("pay", "prime"), !words.contains(where: { DonneesText.weekdays.contains($0) && says("\($0) sur deux \($0)") }) else { return nil }
        return reply("Pose tes semaines types une fois, l'app remplit la suite.", nil, "schedule_rotation")
    }

    /// « Je fais l'ouverture jeudi », sans habitude qui donne l'heure.
    private func part() -> AskAnswer? {
        guard !isQuestion, words.first == "je", words.count <= 7, !words.contains("pas"), let day = named else { return nil }
        let hours: String
        if says("du matin", "d ouverture", "l ouverture", "de matin") { hours = "7h 14h" }
        else if says("de fermeture", "la fermeture", "du soir", "de soir", "d apres midi") { hours = "15h 21h" }
        else if says("de nuit") { hours = "21h 7h" }
        else { return nil }
        guard let shift = planned(day) else { return reply("À quelle heure ? Écris « \(day) \(hours) ».") }
        return reply("\(DonneesText.capitalized(day)) : de \(Formatting.clock(shift.start, calendar: calendar)) à \(Formatting.clock(shift.end, calendar: calendar)).", "Si ça a changé, écris « \(day) \(hours) finalement ».")
    }

    /// « Je suis arrivé en avance », « c'est pas le bon lieu », pendant une session.
    private func onShift() -> AskAnswer? {
        if says("je suis arrive en avance", "je suis arrivee en avance", "j ai commence plus tot", "je suis arrive plus tot"), !words.contains(where: { $0.first?.isNumber ?? false }) { return reply("À quelle heure ? Écris « j'ai commencé à 16h50 ».") }
        if facts.running != nil, says("pas le bon lieu", "pas le bon endroit", "mauvais lieu", "mauvais endroit") { return reply("Touche ta session dans Sessions, le lieu se change là.") }
        if says("je rentre a la maison", "je rentre chez moi"), !isQuestion, words.count <= 7 { return reply("Bonne route.", nil, "going_home") }
        return nil
    }

    /// « Pause finie », quand aucune ne tourne.
    private func resumed() -> AskAnswer? {
        guard ["pause finie", "fin de pause", "fin de la pause", "j ai fini ma pause", "ma pause est finie"].contains(folded) else { return nil }
        return reply("Aucune pause en cours.", nil, "breaks")
    }

    /// « J'ai fait du sport », « ma série de sport », sans résolution notée : comment la suivre.
    private func habit() -> AskAnswer? {
        let isDone: Bool = says("j ai fait du sport", "j ai fait mon sport", "j ai couru", "j ai fait ma seance", "j ai medite", "j ai fait de la muscu")
        let isStreak: Bool = says("ma serie de", "mes series de")
        guard isDone || isStreak, !has("cours", "eps", "taf", "netflix", "episode") else { return nil }
        let name: String = says("j ai couru") ? "course" : (words.contains("muscu") ? "muscu" : (says("j ai medite") ? "méditer" : "sport"))
        return reply("Pour le suivre, écris « \(name) 2 fois par semaine ».", nil, "resolutions")
    }

    /// « On a besoin de toi dimanche » : il manque les heures.
    private func needed() -> AskAnswer? {
        guard says("besoin de toi", "besoin de moi"), !words.contains("pas"), !words.contains("plus"), let day = named else { return nil }
        if let shift = planned(day) { return reply("Tu bosses déjà \(day), de \(Formatting.clock(shift.start, calendar: calendar)) à \(Formatting.clock(shift.end, calendar: calendar)).", "D'après ton planning dans l'app.") }
        return reply("À quelle heure ? Écris « \(day) 10h 18h ».")
    }

    /// Ce qui n'a pas été compté : la phrase qui le note.
    private func uncounted() -> AskAnswer? {
        let isForgotten: Bool = JobSaying.isForgotten(folded) && !words.contains(where: { $0.first?.isNumber ?? false })
        guard isForgotten || says("pas compte", "pas enregistre", "pas detecte", "pas note"), let day = words.first(where: { DonneesText.weekdays.contains($0) || $0 == "hier" }) else { return nil }
        let date: Date? = (1...7).lazy.compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }.first { (one: Date) -> Bool in
            day == "hier" || DonneesText.weekdays[(calendar.component(.weekday, from: one) + 6) % 7] == day
        }
        guard let past = date else { return nil }
        if let found = facts.sessions.first(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: past) }), let end = found.end {
            return reply("Si : \(day), de \(Formatting.clock(found.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)).")
        }
        let shift: ShiftFact? = facts.shifts.first { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: past) }
        let hours: String = shift.map { Formatting.clock($0.start, calendar: calendar) + " à " + Formatting.clock($0.end, calendar: calendar) }?.replacingOccurrences(of: ":00", with: "h").replacingOccurrences(of: ":", with: "h") ?? "9h à 17h"
        return reply("\(isForgotten ? "C'est rattrapable" : "J'ai rien vu ce jour-là"). Écris « j'ai bossé \(day) de \(hours) ».")
    }

    /// « Ils ont changé mon samedi ».
    private func changed() -> AskAnswer? {
        guard !isQuestion, has("chang", "modifi"), let day = named, says("mon \(day)", "mes horaires de \(day)", "mes heures de \(day)", "mon planning de \(day)"), !words.contains(where: { $0.first?.isNumber ?? false }), !says("sans prevenir", "sans me prevenir", "sans me le dire") else { return nil }
        return reply("C'est quoi les nouvelles heures ? Écris « \(day) 10h 19h\(isPlanned(day) ? " finalement" : "") ».")
    }

    /// « Je peux changer de jour ? », « changer de créneau avec Léa ».
    private func swap() -> AskAnswer? {
        guard says("changer de jour", "changer de creneau", "changer de shift", "changer de service", "changer mon jour", "changer mon creneau"), !has("paie", "paye", "repos") else { return nil }
        return reply("Choisis le créneau et la personne, le message est prêt.", nil, "shift_swaps")
    }

    /// « Mon avenant se termine quand ? » : la date n'est notée nulle part, le retour à l'ancien contrat si.
    private func amendment() -> AskAnswer? {
        guard words.contains("avenant"), words.contains("quand") || has("fini", "termin", "fin", "jusqu") else { return nil }
        let hours: Double = facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0
        let back: String = hours >= 1 ? HoursChange.text(hours).replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: " h", with: "h") : "24h"
        return reply("La date est sur ton avenant. Pour la noter, écris « mon contrat repasse à \(back) le 1er mars ».")
    }
}
