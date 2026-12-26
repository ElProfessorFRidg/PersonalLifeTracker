import Foundation

/// Ce qu'on demande sur une chose que l'app n'a pas : dire laquelle, plutôt que « j'ai pas compris ». Pur.
enum AskMiss {
    /// « J'ai changé de taf », « mon chef s'appelle Karim » : une nouvelle, pas une question. L'endroit où la noter.
    static func telling(_ words: [String], question: String) -> AskAnswer? {
        let asking: Set<String> = ["combien", "quand", "quel", "quelle", "pourquoi", "comment", "si", "faire"]
        if question.contains("?") || !asking.isDisjoint(with: words) { return nil }
        let text: String = " " + words.joined(separator: " ") + " "
        func says(_ parts: String...) -> Bool { return parts.contains { text.contains(" \($0) ") } }
        func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
        func reply(_ text: String, _ moduleID: String = "", page: AppPage? = nil) -> AskAnswer { return AskAnswer(text: text, basis: nil, understood: true, moduleID: moduleID, page: page) }
        if says("j ai change de taf", "j ai change de job", "j ai change de boulot", "j ai change de travail", "j ai un nouvel employeur", "j ai change d employeur") {
            return reply("Une photo du nouveau contrat le remplit.", page: .employment)
        }
        if has("chef", "patron", "manager", "responsable", "gerant"), says("s appelle") || has("numero") { return reply("Garde son nom et son numéro ici.", "work_contacts") }
        if has("salaire", "taux"), says("a augmente", "a change", "a monte", "a ete augmente") { return reply("Dis-moi le nouveau, « je gagne 12,80 de l'heure ».", page: .employment) }
        let isDated: Bool = words.contains { (word: String) -> Bool in Int(word) != nil || DonneesText.months.contains { DonneesText.fold($0) == word } }
        if words.contains("contrat"), isDated, has("termine", "fini", "arrete", "prolong", "renouvel") { return reply("Mets la date dans ton contrat.", page: .employment) }
        if words.first == "objectif", words.contains(where: { Int($0) != nil }) { return reply("Pose-le dans Épargne, je te donne la date.", "savings") }
        if has("badg"), has("rappel") { return reply("Allume la Badgeuse, elle sonne à l'heure.", "badge_reminder") }
        if says("plus tard", "plus tot"), says("j ai fini", "j ai commence", "je suis parti", "je suis arrive") {
            return reply("Dis-moi l'heure, « j'ai \(says("j ai commence", "je suis arrive") ? "commencé à 9h" : "fini à 19h") hier ».")
        }
        // « J'ai bossé 6h lundi » : il manque de quelle heure à quelle heure.
        if says("j ai bosse", "j ai fait", "j ai travaille"), let day = words.first(where: { DonneesText.weekdays.contains($0) || $0 == "hier" }), DonneesText.matches("(?i)\\b\\d{1,2} ?h", in: question).count == 1 {
            return reply("De quelle heure à quelle heure ? Dis « \(day) 14h 20h ».")
        }
        return nil
    }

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
        if has("exam", "epreuve", "partiel"), words.contains("quand") { return reply("Pas noté. Écris « exam de philo le 17 juin ».", "homework") }
        if !DonneesText.matches(" (?:j arrete|je me casse|je finis|je termine) (?:a|vers) \\d", in: text).isEmpty { return reply("Aucun créneau de taf aujourd'hui.", "") }
        // Déplacer un truc que le planning n'a pas.
        if let verb = words.first, ["decale", "deplace", "repousse", "avance"].contains(verb), words.count > 2 { return reply("Pas trouvé au planning.", "") }
        if PlanChange.isCancel(question), let day = QuickTyping.day(words, now: now, calendar: calendar) {
            return reply("Rien à enlever \(DonneesText.day(day, calendar: calendar)).", "")
        }
        if text.contains(" m a rendu ") || text.contains(" m a rembourse ") || text.contains(" j ai rembourse ") { return reply("Rien de noté à ce nom.", Debts.moduleID) }
        if text.contains(" j arrete ") || DonneesText.hasStem(words, ["resili"]), !DonneesText.hasStem(words, ["taf", "boulot", "job", "travail", "cours"]) { return reply("Pas trouvé dans tes abonnements.", Subscriptions.moduleID) }
        return nil
    }
}
