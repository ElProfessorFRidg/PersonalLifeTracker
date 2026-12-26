import Foundation

/// Ce qu'on demande sur une chose que l'app n'a pas : dire laquelle, plutôt que « j'ai pas compris ». Pur.
enum AskMiss {
    static func answer(_ words: [String], question: String, now: Date, calendar: Calendar) -> AskAnswer? {
        let text: String = " " + words.joined(separator: " ") + " "
        func reply(_ text: String, _ moduleID: String) -> AskAnswer { return AskAnswer(text: text, basis: nil, understood: true, moduleID: moduleID) }
        if DonneesText.hasStem(words, ["echang"]), !AskReading.asks(question) { return reply("Choisis le créneau et la personne, le message est prêt.", "shift_swaps") }
        let isClassOff: Bool = DonneesText.hasStem(words, ["prof"]) && DonneesText.hasStem(words, ["absent"]) || text.contains(" pas de ") || text.contains(" pas d ") || PlanChange.isCancel(question)
        if isClassOff, !AskReading.asks(question), words.contains(where: { $0.count >= 4 && Homeworks.subject($0, among: QuickWish.usualSubjects) != nil }) {
            return reply("Ce cours n'est pas dans ton emploi du temps.", "school_timetable")
        }
        if PlanChange.isCancel(question), let day = QuickTyping.day(words, now: now, calendar: calendar) {
            return reply("Rien à enlever \(DonneesText.day(day, calendar: calendar)).", "")
        }
        if text.contains(" m a rendu ") || text.contains(" m a rembourse ") || text.contains(" j ai rembourse ") { return reply("Rien de noté à ce nom.", Debts.moduleID) }
        if text.contains(" j arrete ") || DonneesText.hasStem(words, ["resili"]), !DonneesText.hasStem(words, ["taf", "boulot", "job", "travail", "cours"]) { return reply("Pas trouvé dans tes abonnements.", Subscriptions.moduleID) }
        return nil
    }
}
