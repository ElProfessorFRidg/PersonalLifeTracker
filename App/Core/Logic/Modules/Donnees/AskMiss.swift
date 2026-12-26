import Foundation

/// Ce qu'on demande sur une chose que l'app n'a pas : dire laquelle, plutôt que « j'ai pas compris ». Pur.
enum AskMiss {
    static func answer(_ words: [String], question: String, now: Date, calendar: Calendar) -> AskAnswer? {
        let text: String = " " + words.joined(separator: " ") + " "
        func reply(_ text: String, _ moduleID: String) -> AskAnswer { return AskAnswer(text: text, basis: nil, understood: true, moduleID: moduleID) }
        if DonneesText.hasStem(words, ["echang"]), !AskReading.asks(question) { return reply("Choisis le créneau et la personne, le message est prêt.", "shift_swaps") }
        func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
        // Ce qui se compte se note d'abord : la phrase à écrire est dans la réponse.
        if words.contains("combien") || words.contains("quand") {
            if has("devoir") { return reply("Aucun devoir noté.", "homework") }
            if text.contains(" pour avoir ") || has("moyenne"), words.contains(where: { $0.count >= 4 && Homeworks.subject($0, among: QuickWish.usualSubjects) != nil }) {
                return reply("Dis-moi tes notes, « 14 en maths », et je compte.", Grades.moduleID)
            }
            if text.contains(" de cote ") || has("epargn", "economi") || has("mettre", "mette") && text.contains(" par mois ") { return reply("Aucun objectif noté. Dis « mets 50 de côté ».", "savings") }
            if has("coute", "cout"), words.contains(where: { QuickWish.category(naming: $0) == "Transport" }) { return reply("Note ton trajet et son prix, je compte.", "travel_cost") }
            if has("depens") { return reply("Aucun frais noté. Dis « repas 8,50 ».", "expenses") }
            if words.contains("quand"), words.contains("voir"), !has("medecin", "docteur", "dentiste") { return reply("Échangez vos plannings, je trouve le trou commun.", "meet_up") }
        }
        if text == " mes notes " || text == " mes notes en cours " { return reply("Dis-moi « 14 en maths », je compte la suite.", Grades.moduleID) }
        if has("stage"), words.contains(where: { $0.contains(where: { $0.isNumber }) }) || DonneesText.months.contains(where: { words.contains(DonneesText.fold($0)) }) { return reply("Tes dates de stage vont dans son carnet.", "internship_log") }
        if [" je suis en pause ", " je pars en pause ", " je prends ma pause ", " fin de pause ", " j ai fini ma pause "].contains(text) { return reply("Aucune session en cours.", "breaks") }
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
