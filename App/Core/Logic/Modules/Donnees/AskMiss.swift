import Foundation

/// Ce qu'on demande sur une chose que l'app n'a pas : dire laquelle, plutôt que « j'ai pas compris ». Pur.
enum AskMiss {
    private static func isDatedDay(_ words: [String]) -> Bool {
        return words.contains { (word: String) -> Bool in Int(word) != nil || word == "1er" }
    }

    /// « J'ai changé de taf », « mon chef s'appelle Karim » : une nouvelle, pas une question. L'endroit où la noter.
    static func telling(_ words: [String], question: String) -> AskAnswer? {
        let asking: Set<String> = ["combien", "quand", "quel", "quelle", "pourquoi", "comment", "si", "faire"]
        if question.contains("?") || !asking.isDisjoint(with: words) { return nil }
        let text: String = " " + words.joined(separator: " ") + " "
        func says(_ parts: String...) -> Bool { return parts.contains { text.contains(" \($0) ") } }
        func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
        func reply(_ text: String, _ moduleID: String = "", page: AppPage? = nil) -> AskAnswer { return AskAnswer(text: text, basis: nil, understood: true, moduleID: moduleID, page: page) }
        if ["j ai recu mon salaire", "j ai touche mon salaire", "mon salaire est tombe", "ma paie est tombee", "ma paye est tombee", "j ai recu ma paye", "la paie est tombee", "la paye est tombee", "ma paie est arrivee", "ma paye est arrivee", "mon salaire est arrive", "j ai ete paye", "j ai ete payee"].contains(words.joined(separator: " ")) {
            return AskAnswer(text: "Combien ?", basis: nil, understood: true, moduleID: "pay_reconciliation", example: "paie 480 €")
        }
        // « Mamie m'a donné 50 € » : ça change ton solde, et lui seul.
        if question.contains(where: { $0.isNumber }), says("j ai recu", "m a donne", "m ont donne", "j ai vendu", "j ai retire", "j ai trouve"), has("euro", "balle") || question.contains("€") {
            return AskAnswer(text: "Redonne-moi ton solde et j'en tiens compte.", basis: nil, understood: true, moduleID: "until_payday", example: "il me reste 120 € sur mon compte")
        }
        if [" annule ", " supprime ", " efface ", " enleve "].contains(where: { text.hasPrefix($0) }), has("depense", "frais") { return reply("Dans Frais, touche les trois points de la ligne, puis Supprimer.", "expenses") }
        // « J'ai pris deux pauses » : il manque leur durée.
        if says("pauses"), says("j ai pris", "j ai fait"), !words.contains("combien"), !has("droit", "paye") { return reply("De combien ? Dis « pause de 20 min », une par une.", "breaks") }
        // Rien ne tourne : le bouton Arrêter ou Pause n'existe pas.
        if [" arrete la session ", " stoppe la session ", " stop la session ", " arrete ma session ", " termine la session ", " arrete le chrono "].contains(text) || (words.first == "lance" || words.first == "mets") && has("pause") && !says("en pause") && !has("creneau", "samedi", "dimanche") {
            return reply("Aucune session en cours.", "breaks")
        }
        // « J'ai dit non pour samedi » : rien ne part tout seul.
        if says("j ai dit non", "j ai refuse", "j ai decline"), words.count <= 8, words.contains(where: { DonneesText.weekdays.contains($0) || $0 == "demain" || $0 == "ce" }), !has("conge", "contrat", "augment") {
            return reply("Rien n'est ajouté à ton planning. S'il y est déjà, dis « annule samedi ».", "last_minute_offer")
        }
        // « J'ai acheté du pain » quand il n'est pas sur la liste.
        if text.hasPrefix(" j ai achete "), words.count >= 5, words.count <= 8, !words.contains(where: { $0.first?.isNumber ?? false }), Groceries.aisle(words.dropFirst(4).joined(separator: " ")) != .other {
            return reply("Il n'est pas dans ta liste.", "shopping_list")
        }
        // « J'ai fini mon dm » : du travail d'école, pas la fin du taf.
        let isDone: Bool = text.hasPrefix(" j ai ") && ["fini", "rendu", "termine"].contains(words.dropFirst(2).first ?? "") || text.hasPrefix(" mon ") && (text.hasSuffix(" est fini ") || text.hasSuffix(" est rendu ") || text.hasSuffix(" est termine "))
        if isDone, has("devoir", "expose", "exercice", "redaction", "rapport") || !Set(words).isDisjoint(with: ["dm", "exo", "exos", "dissert", "dissertation"]) {
            return reply("Pas trouvé dans tes devoirs.", "homework")
        }
        if says("j ai change de taf", "j ai change de job", "j ai change de boulot", "j ai change de travail", "j ai un nouvel employeur", "je commence un nouveau taf", "je commence un nouveau job", "je commence un nouveau boulot", "j ai un nouveau taf", "j ai un nouveau job", "j ai trouve un taf", "j ai trouve un job", "j ai change d employeur") {
            return reply("Une photo du nouveau contrat le remplit.", page: .employment)
        }
        if has("chef", "patron", "manager", "responsable", "gerant"), says("s appelle") || has("numero") { return reply("Garde son nom et son numéro ici.", "work_contacts") }
        if says("j ai eu une reponse de", "j ai recu une reponse de", "ils m ont repondu", "ils m ont rappele", "j ai decroche un entretien", "j ai eu un refus") { return reply("Mets ta candidature à jour.", "job_hunt") }
        if words.count <= 6, says("refus de", "refus chez", "refuse chez", "refuse par") { return reply("Mets ta candidature à jour.", "job_hunt") }
        if words.count <= 6, has("pause"), !has("rappel", "notif", "alerte"), !Set(words).isDisjoint(with: ["enleve", "supprime", "retire", "efface"]) { return reply("Aucune pause trouvée ce jour-là. Elles sont ici.", "breaks") }
        if ["bonne journee", "bonne soiree", "bon week end", "bon weekend", "a plus", "a demain", "bisous"].contains(words.joined(separator: " ")) { return reply("À toi aussi.") }
        if words.count <= 6, has("client", "collegue"), has("relou", "chiant", "insupportable", "agressi", "penible", "mechant", "horrible") { return reply("Aïe. Note ta journée, ça sert si ça recommence.", "rough_day") }
        if words.count <= 6, says("nouveau taf chez", "nouveau taff chez", "nouveau job chez", "nouveau boulot chez", "nouveau travail chez", "embauche chez", "prise chez", "pris chez") {
            return reply("Bien joué ! Une photo du contrat remplit tout.", page: .employment)
        }
        if says("j ai deux", "j ai 2"), has("employeur", "patron", "boulot", "taf", "job", "contrat"), words.count <= 6 { return reply("Un contrat par taf, tes heures et ta paie se séparent.", page: .employment) }
        if says("le taf me doit", "mon taf me doit", "mon patron me doit", "mon chef me doit", "ils me doivent"), DonneesText.matches("\\d ?h", in: question).count == 1 { return reply("Compare les heures faites et payées ici.", "pay_reconciliation") }
        if says("mon dernier jour c est le", "mon dernier jour est le", "mon dernier jour sera le", "mon dernier jour le"), isDatedDay(words) { return reply("Ta lettre et ta dernière paie se préparent ici.", "leaving_job") }
        if words.count <= 6, says("besoin d economiser", "faut que j economise", "je veux economiser", "je voudrais economiser") { return reply("Dis ton but, « objectif 500 € pour le permis ».", "savings") }
        if text == " mode avion " || says("j ai pas de reseau", "pas de reseau au taf") { return reply("Sans réseau, vérifie tes heures après.", "reliability_center") }
        if [" reprends ", " reprendre ", " on reprend ", " je reprends "].contains(text) { return reply("Aucune pause en cours.", "breaks") }
        if says("je suis dans le bus jusqu", "je suis dans le train jusqu") { return reply("Bonne route.", "going_home") }
        if [" j ai postule ", " j ai candidate ", " j ai envoye mon cv ", " j ai depose mon cv "].contains(text) { return reply("Où ça ? Dis « j'ai postulé chez Fnac ».", "job_hunt") }
        if says("j ai change de numero") { return reply("Préviens ton taf, pour qu'ils puissent te joindre.", "work_messages") }
        if has("rembours"), says("les frais", "par le taf", "par mon taf", "par le boulot", "par mon patron", "par mon chef", "mes frais", "par l employeur") { return reply("Coche-le dans tes frais.", "expenses") }
        if words.first == "alarme", words.count <= 4, words.contains(where: { $0.first?.isNumber == true }) { return reply("Ton réveil se règle ici.", "wake_alarm") }
        if has("coute"), words.contains(where: { QuickWish.category(naming: $0) == "Transport" }) || has("trajet") { return reply("Note ton trajet et son prix, je compte.", "travel_cost") }
        if says("j ai rate mon", "j ai foire mon", "j ai loupe mon", "j ai plante mon", "je me suis plante"), has("controle", "interro", "ds", "bac", "exam", "partiel", "oral") {
            return reply("Ça se rattrape. Écris ta note, « 8 en maths », je te dis combien viser au prochain.", Grades.moduleID)
        }
        if [" je suis en vacances ", " en vacances ", " enfin en vacances ", " je suis en conge "].contains(text) || words.count <= 9 && !words.contains(where: { $0.first?.isNumber ?? false }) && !AskReading.asks(question) && says("je suis en vacances chez", "je suis en vacances a", "je suis en vacances au", "je suis en vacances en", "je suis en vacances avec") { return reply("Profite. Écris « en congé jusqu'au 28 », je le note.", "leave") }
        if [" vacances finies ", " fin des vacances ", " les vacances sont finies ", " retour de vacances ", " je rentre de vacances "].contains(text) { return reply("Bon retour. Ce qui t'attend est là.", "return_recap") }
        if words.first == "je", says("dans le bus", "dans le train", "dans le metro", "dans le tram", "en route"), words.count <= 6, !has("bloqu", "coinc") { return reply("Bonne route.", "going_home") }
        if says("batterie faible", "plus de batterie", "presque plus de batterie", "telephone va s eteindre") { return reply("Si ton iPhone s'éteint, je retrouve ton heure ensuite.", "battery_recovery") }
        if has("salaire", "taux"), says("a augmente", "a change", "a monte", "a ete augmente") { return reply("Dis-moi le nouveau, « je gagne 12,80 de l'heure ».", page: .employment) }
        let isDated: Bool = words.contains { (word: String) -> Bool in Int(word) != nil || DonneesText.months.contains { DonneesText.fold($0) == word } }
        // Un contrat à terme se met à jour d'un toucher (`JobSaying.contractEnd`). Ici, c'est un CDI, ou une date incomplète.
        let isJob: Bool = words.contains("contrat") || words.contains("cdd") || words.contains("stage") || words.contains("interim") || says("j ai ete prolonge", "j ai ete prolongee", "j ai ete renouvele", "j ai ete renouvelee", "je suis prolonge", "je suis prolongee")
        if isJob, isDated, has("termine", "fini", "arrete", "prolong", "renouvel") { return reply("Mets la date dans ton contrat.", page: .employment) }
        if says("j arrive dans", "je serai la dans", "je suis la dans"), isDated { return AskAnswer(text: "Préviens-les, le message est prêt.", basis: nil, understood: true, moduleID: "work_messages", message: .late) }
        if says("je pars dans", "je decolle dans", "je bouge dans", "depart dans") && isDated || says("il faut que je parte a", "je dois partir a") { return reply("Ton heure de départ est ici.", "travel_departure") }
        if words.contains("ferme") || words.contains("fermee"), words.contains("est") || words.contains("sera"), has("magasin", "resto", "restaurant", "boutique", "bar"), words.contains("demain") || words.contains(where: { DonneesText.weekdays.contains($0) }) { return reply("Rien de prévu ce jour-là, donc rien à enlever.") }
        if has("releve"), !has("bancaire", "note"), words.contains("heures") || words.contains("mois") || words.contains(where: { word in DonneesText.months.contains { DonneesText.fold($0) == word } }) { return reply("Tes heures, jour par jour, prêtes à partir.", "share_summary") }
        if says("pas pris de pause", "pas eu de pause", "pas fait de pause", "sans pause") { return reply("Tes pauses se corrigent ici.", "breaks") }
        if says("j ai rendu", "j ai rembourse"), words.contains(where: { Int($0) != nil }) { return reply("Je n'ai aucune dette notée avec cette personne.", Debts.moduleID) }
        if words.first == "objectif", words.contains(where: { Int($0) != nil }) { return reply("Pose-le dans Épargne, je te donne la date.", "savings") }
        if says("qui est mon chef", "qui est ma cheffe", "qui est mon manager", "qui est ma manager", "qui est mon responsable", "qui est ma responsable", "qui est mon patron") { return reply("Dis « mon chef s'appelle Karim », je m'en souviens.", "work_contacts") }
        if words.count <= 5, says("numero de", "numero du", "tel de"), !has("secu", "fiscal", "siret", "serie", "compte", "caisse", "casier", "urgence") { return reply("Pas encore noté. Dis « Karim 06 12 34 56 78 ».", "work_contacts") }
        let isBoss: Bool = has("chef", "patron", "manager", "responsable", "gerant")
        if isBoss, words.first == "appelle" || words.first == "appeler" || words.first == "telephone" { return reply("Son numéro est ici.", "work_contacts") }
        if isBoss || says("au taf", "au boulot"), says("un message", "un sms", "un mail", "ecris"), has("envoi", "envoy", "ecri", "prepar") { return reply("Choisis ce que tu veux dire, il est déjà écrit.", "work_messages") }
        if says("dans les transports", "dans les bouchons", "dans les embouteillages", "dans le metro", "dans le bus", "dans le train", "dans le rer"), has("bloqu", "coinc") {
            return AskAnswer(text: "Préviens-les, le message est prêt.", basis: nil, understood: true, moduleID: "work_messages", message: .late)
        }
        if says("efface tout", "tout effacer", "supprime tout", "tout supprimer", "supprime mes donnees", "efface mes donnees") { return reply("C'est tout en bas des Réglages.", page: .settings) }
        // « Message pour un congé », « un sms pour dire que je suis malade » : lequel est écrit d'avance.
        if ["message", "texto", "sms", "mail"].contains(words.first ?? "") || says("un message", "un sms", "un texto", "un mail") || says("previens mon chef", "previens mon patron", "previens mon manager", "previens mon taf", "previens les"), !has("envoi", "envoy") {
            let kind: WorkMessageKind? = has("retard") ? .late : (has("malad") ? .sick : (has("conge", "vacance") ? .leave : (has("paie", "paye", "salaire") ? .pay : (has("acompte") ? .advance : (has("planning", "horaire") ? .schedule : nil)))))
            if let kind = kind { return AskAnswer(text: "Le message est prêt.", basis: nil, understood: true, moduleID: "work_messages", message: kind) }
        }
        if says("j ai oublie d arreter", "j ai oublie de stopper", "j ai pas arrete la session") { return reply("Dis l'heure, « j'ai fini à 17h ».", "voice_corrections") }
        if words.first == "prime", words.contains(where: { Int($0) != nil }), !words.contains("combien") { return reply("Tes primes se notent dans Paie.", "pay") }
        // « Annule le foot » : rien de ce nom n'est posé.
        if let found = DonneesText.matches("^(?:annule|supprime|enleve) (?:le |la |mon |ma |l )([a-z]{3,20})$", in: words.joined(separator: " ")).first, found.count > 1, !["session", "pause", "planning", "rappel", "contrat", "lieu", "note", "taf", "conge", "app"].contains(found[1]) { return reply("Je trouve pas « \(found[1]) » dans ce qui arrive.", "") }
        if says("j ai fait mes devoirs", "j ai fini mes devoirs", "mes devoirs sont faits") { return reply("Bien joué. Coche-les ici.", "homework") }
        if says("je suis en zone", "ma zone c est", "j habite en zone"), words.count <= 6 { return reply("Ta zone se choisit dans le calendrier scolaire.", "school_calendar") }
        if says("j ai revise", "j ai etudie"), !words.contains(where: { $0.hasSuffix("h") && $0.count > 1 && words.filter { $0.hasSuffix("h") }.count > 1 }) { return reply("De quelle heure à quelle heure ? Dis « j'ai révisé de 14h à 16h ».", "voice_corrections") }
        if says("compare ma fiche", "verifie ma fiche", "analyse ma fiche", "scanne ma fiche", "lis ma fiche") { return reply("Prends-la en photo, je la compare à tes heures.", "payslip_check") }
        if says("previens mon chef", "previens mon patron", "previens mon manager", "previens mon taf", "previens mon boss", "previens les") { return reply("Dis ce que t'as à leur dire, le message est déjà écrit.", "work_messages") }
        if says("pas pris ma pause", "pas pris de pause", "pas eu ma pause", "pas eu de pause", "saute ma pause") { return reply("Enlève-la de ta session : ce temps-là compte.", "breaks") }
        // « C'est pas chez moi », « je suis juste passé » : la croix, et l'endroit est oublié.
        let isNothing: Bool = says("je suis juste passe", "je suis juste passee", "je passais juste", "c est pas chez moi", "c etait pas chez moi", "c est pas mon domicile", "j habite pas la", "c etait rien", "je suis pas chez moi", "je connais pas cet endroit", "c est pas mon taf", "oublie cet endroit", "oublie ce lieu")
        let isEnough: Bool = says("arrete de me demander", "arrete de demander", "me demande plus", "me redemande pas", "me demande toujours", "me demande tout le temps")
        if (isNothing || isEnough) && !words.contains(where: { $0.first?.isNumber ?? false }) { return reply("Touche la croix sur la question, je redemande plus.", page: .places) }
        if words.contains("double"), has("session") { return reply("Ouvre Sessions et glisse la ligne en trop vers la gauche.", "") }
        if words.contains("lieu") || words.contains("lieux"), has("supprim", "enlev", "effac") { return reply("Ouvre-le dans Lieux, c'est tout en bas.", page: .places) }
        if ["nouveautes", "les nouveautes", "quoi de neuf", "c est quoi les nouveautes", "nouveaute", "il y a quoi de nouveau", "quoi de nouveau"].contains(text.trimmingCharacters(in: .whitespaces)) { return reply("Tout est dans « Quoi de neuf », en bas des Réglages.", page: .settings) }
        if says("mode vacances") { return reply("Il coupe tout le suivi, le temps qu'il faut.", "vacation_mode") }
        if words.contains("contrat"), has("chang", "modif", "nouveau", "ajout"), words.count <= 5 { return reply("Il se note dans Emploi, avec sa date.", page: .employment) }
        if says("moins d heures"), has("veux", "voudrais", "aimerais") { return reply("Ça se demande par écrit, et ça change ton contrat.", "work_messages") }
        if words.first == "je", says("je pose", "je prends", "je veux poser"), says("une semaine", "deux semaines", "quelques jours", "des conges") { return reply("Quels jours ? Dis « congé du 8 au 14 février ».", "leave") }
        if says("je passe a", "je suis passe a", "je suis passee a"), says("par semaine", "la semaine"), isDated || DonneesText.matches("\\d{1,2} ?h", in: question).count == 1 { return reply("Dis « mon contrat passe à 20h à partir de lundi ».", page: .employment) }
        if says("j ai demenage", "je demenage") { return reply("Ta nouvelle adresse se met dans Lieux.", page: .places) }
        if has("adresse", "demenag"), has("change", "nouvel", "demenag") { return reply("Déplace-le dans Lieux.", page: .places) }
        if says("je suis ou") { return reply("Regarde dans Lieux.", page: .places) }
        if words.first == "silence" || says("mode silencieux", "chut") { return reply("Choisis tes heures de silence.", "smart_notifications") }
        if says("mets en pause", "met en pause", "mets l app en pause", "arrete le suivi", "coupe le suivi") { return reply("Le mode vacances coupe tout le suivi.", "vacation_mode") }
        if ["j ai fini", "fini", "fin", "arrete", "je pars", "je m en vais", "j ai termine", "je debauche", "termine", "je termine", "je viens de finir", "je viens de terminer", "je sors du taf", "je pars du taf", "arrete le taf", "stop le taf", "je me casse", "je me tire", "je me barre", "je file", "je decolle", "je bouge", "je quitte le taf"].contains(text.trimmingCharacters(in: .whitespaces)) { return reply("Aucune session en cours.") }
        if says("mes pourboires", "mes tips"), !words.contains("combien") { return reply("Ils sont tous là, mois par mois.", "tips") }
        if has("pourboire", "tips"), words.contains("hier") || words.contains(where: { DonneesText.weekdays.contains($0) }) { return reply("Le jour se choisit dans Pourboires.", "tips") }
        if says("mot de passe", "code wifi", "code du wifi"), has("wifi", "wi") { return reply("Note-le, « wifi du taf : azerty12 ».", "place_memos") }
        if says("j ai perdu mes heures", "j ai perdu mes donnees", "mes heures ont disparu", "mes donnees ont disparu", "tout a disparu") { return reply("Une copie les remet, si t'en as une.", page: .backup) }
        if says("en anglais", "en espagnol", "en arabe"), has("mets", "passe", "parle", "change") { return reply("Je parle que français.") }
        // « Rappelle-moi de pointer » : à chaque prise de poste, tout seul.
        if words.first == "rappelle", says("rappelle moi de pointer", "rappelle moi de badger", "rappelle moi le badge"), !words.contains(where: { Int($0.prefix(1)) != nil }), !words.contains("demain") { return reply("Allume la Badgeuse, elle sonne à l'heure.", "badge_reminder") }
        if words.first == "rappelle", words.count <= 6, says("rappelle moi"), !has("badg") { return reply("De quoi ? Dis « rappelle-moi d'appeler Léa demain 14h ».", Todos.moduleID) }
        if says("je gagne", "je suis paye", "je suis payee"), says("par mois"), isDated { return reply("Mets-le dans Paie, à la ligne Salaire.", "pay") }
        if has("couleur", "theme"), has("change", "mets", "modifi") { return reply("Clair ou sombre, dans les Réglages.", page: .settings) }
        if says("rembourse moi", "rends moi", "rend moi") { return reply("Dis « Léa me doit 10 € », je m'en souviens.", Debts.moduleID) }
        if has("revise", "revisons", "interroge"), says("avec moi", "moi") { return reply("Tes fiches t'attendent.", "flashcards") }
        if says("oublie mon badge", "oublie ma tenue", "oublie mon uniforme", "oublie mes cles") { return reply("Préviens en arrivant. Tes heures, l'app les note quand même.") }
        if words.contains("cdd"), words.contains("cdi"), has("differ", "mieux", "choisir") || words.count <= 3 { return reply("Un CDD a une date de fin, un CDI n'en a pas. En CDI tu pars quand tu veux, avec un préavis.") }
        if says("j ai perdu") {
            if words.contains("carte"), !has("identite", "etudiant", "fidelite", "cantine", "vitale") { return reply("Ta carte bancaire ? Bloque-la tout de suite dans l'app de ta banque.") }
            if has("etudiant") { return reply("Ta scolarité t'en refait une.") }
            if has("badge", "cles", "clef", "clefs", "tenue", "uniforme") { return reply("Préviens ton responsable, même le soir.", "work_messages") }
        }
        if has("badg"), has("rappel") { return reply("Allume la Badgeuse, elle sonne à l'heure.", "badge_reminder") }
        if says("plus tard", "plus tot"), says("j ai fini", "j ai commence", "je suis parti", "je suis arrive") {
            return reply("Dis-moi l'heure, « j'ai \(says("j ai commence", "je suis arrive") ? "commencé à 9h" : "fini à 19h") hier ».")
        }
        // « J'ai bossé 6h lundi » : il manque de quelle heure à quelle heure.
        if says("j ai bosse", "j ai fait", "j ai travaille"), let day = words.first(where: { DonneesText.weekdays.contains($0) || $0 == "hier" }), DonneesText.matches("(?i)\\b\\d{1,2} ?h", in: question).count == 1 {
            return reply("De quelle heure à quelle heure ? Dis « \(day) 14h 20h ».")
        }
        // « Baby-sitting vendredi soir », « je suis de garde dimanche » : un taf annoncé sans ses heures.
        if words.count <= 7, says("baby sitting", "babysitting", "un extra", "extra", "astreinte", "de garde", "inventaire", "une mission"), !has("combien", "quand", "paye", "droit", "heure") {
            let day: String = words.first { DonneesText.weekdays.contains($0) || $0 == "demain" || $0 == "hier" } ?? "samedi"
            return reply("De quelle heure à quelle heure ? Dis « \(day) 19h 23h ».")
        }
        return nil
    }

    static func answer(_ words: [String], question: String, now: Date, calendar: Calendar) -> AskAnswer? {
        let text: String = " " + words.joined(separator: " ") + " "
        func reply(_ text: String, _ moduleID: String) -> AskAnswer { return AskAnswer(text: text, basis: nil, understood: true, moduleID: moduleID) }
        if let found = DonneesText.matches("^(?:a quelle heure j ai|quand est ce que j ai|j ai|c est quand|il est quand|quand j ai) (?:mon |ma |le |la )?([a-z]{3,20})(?: (?:a quelle heure|c est quand|quand))?$", in: words.joined(separator: " ")).first, found.count > 1, words.contains("quand") || words.contains("quelle"), !["taf", "paie", "pause", "vacances", "conge", "conges", "cours", "ferie", "fin", "repos"].contains(found[1]) { return reply("Pas noté. Dis « \(found[1]) mardi 19h » et c'est posé.", "appointments") }
        if DonneesText.hasStem(words, ["echang"]), !AskReading.asks(question) { return reply("Choisis le créneau et la personne, le message est prêt.", "shift_swaps") }
        func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
        func says(_ parts: String...) -> Bool { return parts.contains { text.contains(" \($0) ") } }
        if says("prochaine pause", "prochaine coupure") { return reply("Elles s'écrivent dans Pauses.", "breaks") }
        if says("j ai marche"), words.contains("combien") { return reply("Tes pas, je les ai pas. Regarde dans Santé.", "") }
        if has("tuteur", "stage", "stagiaire"), has("menage", "cafe", "photocopi"), !has("fini", "bon") { return reply("C'est pas l'idée d'un stage. Parles-en à l'école, elle appelle ton tuteur.", "internship_log") }
        if words.contains("convention"), has("stage"), says("pas signe", "pas de convention", "sans convention", "pas eu de convention", "pas ma convention") { return reply("Sans convention signée, le stage peut pas commencer. Vois ça avec l'école.", "internship_log") }
        if says("code du travail") { return reply("Le livre des règles du taf, pour tout le monde. Ta convention peut faire mieux.", "") }
        if has("numero"), says("secu", "securite sociale") { return reply("Il est sur ta carte Vitale et ta fiche de paie.", "") }
        if words.first == "j", says("j ai chaud", "j ai trop chaud") { return reply("De l'eau, et une pause à l'ombre.", "") }
        if says("bonjour toi", "salut toi", "coucou toi") { return reply("Salut toi.", "") }
        if says("je peux prendre un cafe") { return reply("Sur ta pause, oui.", "breaks") }
        // Ce qui se compte se note d'abord : la phrase à écrire est dans la réponse.
        if words.contains("combien") || words.contains("quand") {
            if has("pourboire") || words.contains("tips") { return reply("Aucun pourboire noté. Dis « pourboire 12 ».", "tips") }
            if has("devoir") { return reply("Aucun devoir noté.", "homework") }
            if text.contains(" pour avoir ") || has("moyenne"), words.contains(where: { $0.count >= 4 && Homeworks.subject($0, among: QuickWish.usualSubjects) != nil }) {
                return reply("Dis-moi tes notes, « 14 en maths », et je compte.", Grades.moduleID)
            }
            if text.contains(" de cote ") || has("epargn", "economi") || has("mettre", "mette") && text.contains(" par mois ") { return reply("Aucun objectif noté. Dis « mets 50 de côté ».", "savings") }
            if has("coute", "cout"), words.contains(where: { QuickWish.category(naming: $0) == "Transport" }) { return reply("Note ton trajet et son prix, je compte.", "travel_cost") }
            if has("depens") { return reply("Aucun frais noté. Dis « repas 8,50 ».", "expenses") }
            if words.contains("quand"), !has("dispo", "libre"), words.contains("voir") || has("revoi", "revoir") || words.contains("vois"), !has("medecin", "docteur", "dentiste") { return reply("Échangez vos plannings, je trouve le trou commun.", "meet_up") }
        }
        if words.contains("voit") || words.contains("voir"), words.contains("quand"), words.contains("avec") { return reply("Échangez vos plannings, je trouve le trou commun.", "meet_up") }
        if has("devoir"), words.contains("quels") || words.contains("quel") || words.contains("ai") || words.contains("mes"), !has("fini", "rendu") { return reply("Aucun devoir noté. Écris « maths ex 12 pour lundi ».", "homework") }
        if has("objectif"), !has("contrat", "heure") { return reply("Ton objectif et sa date sont là.", "savings") }
        if has("anniversaire", "anniv") { return reply("Aucun de noté. Écris « anniv de Léa le 14 mars ».", "big_day") }
        if has("epreuve"), !words.contains("quand") { return reply("Tes épreuves et leurs dates sont là.", "exam_mode") }
        if has("loyer", "forfait", "abonnement", "preleve", "prelevement"), words.contains("quand") { return reply("Pas noté. Dis « forfait 12 par mois ».", Subscriptions.moduleID) }
        if text.hasPrefix(" ma note en ") || text.hasPrefix(" mes notes en ") || text == " mes notes " || text == " mes notes en cours " { return reply("Dis-moi « 14 en maths », je compte la suite.", Grades.moduleID) }
        if has("stage"), !words.contains("rapport"), words.contains(where: { $0.contains(where: { $0.isNumber }) }) || DonneesText.months.contains(where: { words.contains(DonneesText.fold($0)) }) { return reply("Tes dates de stage vont dans son carnet.", "internship_log") }
        if [" je suis en pause ", " je pars en pause ", " je prends ma pause ", " fin de pause ", " j ai fini ma pause "].contains(text) || !DonneesText.matches("^ \\d{1,2} ?(?:min|mn|minutes?) de pause $", in: text).isEmpty { return reply("Aucune session en cours.", "breaks") }
        // Il manque la matière : la phrase à finir, pas « j'ai pas compris ».
        if !AskReading.asks(question), !words.contains(where: { $0.count >= 4 && Homeworks.subject($0, among: QuickWish.usualSubjects) != nil }) {
            if has("interro", "controle", "partiel"), words.contains("ai") || words.count <= 2, !has("identite", "technique") { return reply("De quoi ? Dis « interro de maths demain ».", "homework") }
            if DonneesText.hasStem(words, ["prof"]), DonneesText.hasStem(words, ["absent"]) { return reply("Lequel ? Dis « prof de maths absent ».", "school_timetable") }
        }
        let isClassOff: Bool = DonneesText.hasStem(words, ["prof"]) && DonneesText.hasStem(words, ["absent"]) || text.contains(" pas de ") || text.contains(" pas d ") || PlanChange.isCancel(question)
        if isClassOff, !AskReading.asks(question), words.contains(where: { $0.count >= 4 && Homeworks.subject($0, among: QuickWish.usualSubjects) != nil }) {
            return reply("Ce cours n'est pas dans ton emploi du temps.", "school_timetable")
        }
        if words.contains("quand"), text.contains(" grand oral ") { return reply("Sur ta convocation. Écris « grand oral le 23 juin », je te le rappelle.", "exam_mode") }
        if words.contains("quand"), words.contains("bulletin") || words.contains("bulletins"), !has("paie", "paye", "salaire") { return reply("Après le conseil de classe. Écris « conseil de classe mardi 17h ».", "big_day") }
        if has("exam", "epreuve", "partiel"), words.contains("quand") { return reply("Pas noté. Écris « exam de philo le 17 juin ».", "homework") }
        if !DonneesText.matches(" (?:j arrete|je me casse|je finis|je termine) (?:a|vers) \\d", in: text).isEmpty { return reply("Aucun créneau de taf aujourd'hui.", "") }
        // Déplacer un truc que le planning n'a pas.
        if let verb = words.first, ["decale", "deplace", "repousse", "avance"].contains(verb), words.count > 2 { return reply("Pas trouvé au planning.", "") }
        if PlanChange.isCancel(question), let day = QuickTyping.day(words, now: now, calendar: calendar) {
            return reply("Rien à enlever \(DonneesText.day(day, calendar: calendar)).", "")
        }
        if text.contains(" m a rendu ") || text.contains(" m a rembourse ") || text.contains(" j ai rembourse ") { return reply("Rien de noté à ce nom.", Debts.moduleID) }
        if let name = words.last, words.count == 2, ["annule", "resilie", "supprime"].contains(words[0]), ["netflix", "spotify", "deezer", "disney", "youtube", "prime", "canal", "basicfit", "icloud", "forfait"].contains(name) { return reply("Pas trouvé dans tes abonnements.", Subscriptions.moduleID) }
        if text.contains(" j arrete ") || DonneesText.hasStem(words, ["resili"]), !DonneesText.hasStem(words, ["taf", "boulot", "job", "travail", "cours"]) { return reply("Pas trouvé dans tes abonnements.", Subscriptions.moduleID) }
        if !AskReading.asks(question), let example = PersonalMoment.missingHour(question, now: now, calendar: calendar) {
            return AskAnswer(text: "À quelle heure ?", basis: nil, understood: true, moduleID: "", example: example)
        }
        if text.hasPrefix(" j ai un entretien ") || text.hasPrefix(" j ai une convocation ") || text.hasPrefix(" j ai une reunion ") || text.hasPrefix(" j ai rendez vous "), !AskReading.asks(question) {
            let name: String = text.contains("entretien") ? "entretien" : (text.contains("reunion") ? "réunion" : "rendez-vous")
            return AskAnswer(text: "C'est quand ?", basis: nil, understood: true, moduleID: "", example: "\(name) jeudi 14h")
        }
        // « Où est mon téléphone », « ouvre la porte » : pas dans l'app.
        if ["telephone", "portable", "porte", "fenetre", "chaussures", "veste"].contains(words.last ?? "") { return nil }
        // « Mémos de lieu » : le nom d'un écran.
        if words.count <= 3, !AskReading.asks(question), !question.contains(where: { $0.isNumber }), let screen = ModuleCatalog.ranked(query: words.drop(while: { ["mes", "mon", "ma", "les", "le", "la", "ouvre", "montre", "voir"].contains($0) }).joined(separator: " ")).first(where: { $0.isAvailable }) {
            return reply("\(screen.title), c'est ici.", screen.id)
        }
        // « Où je note mes pourboires ? », « montre-moi mon récap » : l'écran cherché.
        let opening: Set<String> = ["ou", "c", "est", "sont", "je", "j", "on", "se", "trouve", "trouver", "trouvent", "voir", "vois", "peux", "note", "mets", "met", "change", "regle", "ajoute", "retrouve", "retrouver",
                                    "ouvre", "montre", "affiche", "va", "aller", "dans", "sur", "moi", "veux", "mes", "mon", "ma", "les", "le", "la", "l", "un", "une", "des", "de", "du", "d", "ce", "cette"]
        if words.count <= 9, ["ou", "montre", "ouvre", "affiche", "va"].contains(words[0]) || text.hasPrefix(" c est ou ") {
            if DonneesText.hasStem(words, ["adresse", "domicile", "maison"]) || words.contains("carte") || words.contains("lieux") { return AskAnswer(text: "Dans Lieux.", basis: nil, understood: true, moduleID: "", page: .places) }
            if DonneesText.hasStem(words, ["contrat", "employeur"]) { return AskAnswer(text: "Il est dans Emploi.", basis: nil, understood: true, moduleID: "", page: .employment) }
            if DonneesText.hasStem(words, ["stat", "recap", "wrapped"]) { return reply("Récaps, c'est ici.", "recaps") }
            let wanted: String = words.filter { !opening.contains($0) }.joined(separator: " ")
            if wanted.count >= 3, let screen = ModuleCatalog.ranked(query: wanted).first(where: { $0.isAvailable }) { return reply("\(screen.title), c'est ici.", screen.id) }
        }
        return nil
    }
}
