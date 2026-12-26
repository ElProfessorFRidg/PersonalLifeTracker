import Foundation

/// « On est en semaine A ou B ? », « semaine paire ? » : la lettre des cours, celle du taf, et le numéro de la semaine. Pur.
struct WeekLetters {
    /// Lettre de l'emploi du temps le jour demandé. Nil sans cycle réglé.
    var classes: (Date) -> String? = { _ in nil }
    /// Lettre de la rotation du taf.
    var work: (Date) -> String? = { _ in nil }

    static func asks(_ words: [String]) -> Bool {
        guard let index = words.lastIndex(where: { $0 == "semaine" || $0 == "semaines" }) else { return false }
        if words.contains("paire") || words.contains("impaire") { return true }
        let text: String = " " + words.joined(separator: " ") + " "
        if text.contains(" a ou b ") || text.contains(" b ou a ") || text.contains(" numero de semaine ") || text.contains(" numero de la semaine ") { return true }
        // « C'est la semaine B ? » : la lettre finit la phrase. « La semaine a été longue » n'en est pas une.
        if index == words.count - 2, ["a", "b", "c", "d"].contains(words[index + 1]) { return true }
        if text == " quelle semaine " || text.contains(" la semaine combien ") { return true }
        return ["on est quelle semaine", "on est en quelle semaine", "c est quelle semaine", "quelle semaine on est"].contains { text.contains(" \($0) ") }
    }

    func answer(_ words: [String], now: Date, calendar: Calendar) -> AskAnswer? {
        guard WeekLetters.asks(words) else { return nil }
        let isNext: Bool = DonneesText.hasStem(words, ["prochain"])
        let day: Date = isNext ? PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: 1, calendar: calendar) : now
        var iso: Calendar = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        let number: Int = iso.component(.weekOfYear, from: day)
        let count: String = "Semaine \(number), \(number % 2 == 0 ? "paire" : "impaire")"
        let school: String? = classes(day)
        let job: String? = work(day)
        let module: String = school != nil || job == nil ? "school_timetable" : "schedule_rotation"
        if words.contains("paire") || words.contains("impaire") || school == nil && job == nil {
            let wantsLetter: Bool = !words.contains("paire") && !words.contains("impaire") && words.contains("b")
            return AskAnswer(text: count + ".", basis: wantsLetter ? "A et B se règlent dans l'emploi du temps." : nil, understood: true, moduleID: wantsLetter || school != nil || job != nil ? module : nil)
        }
        let text: String
        if let school = school, let job = job, school != job { text = "Semaine \(school) en cours, semaine \(job) au taf." } else { text = "Semaine \(school ?? job ?? "")." }
        return AskAnswer(text: text, basis: count, understood: true, moduleID: module)
    }
}
